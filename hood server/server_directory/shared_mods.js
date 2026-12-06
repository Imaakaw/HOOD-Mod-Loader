"use strict";

const crypto = require("node:crypto");
const { opendir, lstat, readFile } = require("node:fs/promises");
const path = require("node:path");

const MAX_ARCHIVES = 16;
const MAX_ARCHIVE_BYTES = 16 * 1024 * 1024;
const MAX_TOTAL_BYTES = 64 * 1024 * 1024;
const ARCHIVE_NAME = /^[A-Za-z0-9][A-Za-z0-9._-]{0,90}\.zip$/i;
const HASH = /^[a-f0-9]{64}$/;
const SERVER_ID = /^[A-Za-z0-9_-]{1,64}$/;

class ModListError extends Error {
	constructor(code, detail) {
		super(detail);
		this.code = code;
	}
}

async function index(root, id, localFolder) {
	if (!SERVER_ID.test(id)) return null;
	let folder;
	if (localFolder) {
		folder = localFolder;
		if (!(await lstat(folder)).isDirectory()) return null;
	} else {
		if (!root) return null;
		folder = root;
		for (const segment of [id, "mods", "shared"]) {
			folder = path.join(folder, segment);
			if (!(await lstat(folder)).isDirectory()) return null;
		}
	}
	const archives = [];
	let total = 0;
	const dir = await opendir(folder);
	for await (const entry of dir) {
		if (!entry.isFile() || !/\.zip$/i.test(entry.name)) continue;
		if (!ARCHIVE_NAME.test(entry.name)) {
			throw new ModListError("INVALID_NAME", "Invalid ZIP filename: " + JSON.stringify(entry.name));
		}
		const file = path.join(folder, entry.name);
		const stat = await lstat(file);
		if (!stat.isFile() || stat.size < 1) throw new ModListError("INVALID_ZIP", "Empty or invalid ZIP: " + entry.name);
		if (stat.size > MAX_ARCHIVE_BYTES) throw new ModListError("ARCHIVE_TOO_LARGE", "ZIP exceeds 16 MiB: " + entry.name);
		total += stat.size;
		if (archives.length >= MAX_ARCHIVES) throw new ModListError("TOO_MANY_ARCHIVES", "More than 16 ZIP files");
		if (total > MAX_TOTAL_BYTES) throw new ModListError("TOTAL_TOO_LARGE", "ZIP files exceed 64 MiB total");
		archives.push({ name: entry.name, size: stat.size, file });
	}
	archives.sort((a, b) => a.name.localeCompare(b.name));
	return archives;
}

async function checkedBytes(row) {
	const data = await readFile(row.file);
	if (data.length !== row.size) throw new Error("archive changed");
	// ZIP magic; content stays opaque and is never extracted by this service.
	if (data.length < 4 || !["504b0304", "504b0506"].includes(data.subarray(0, 4).toString("hex"))) {
		throw new ModListError("INVALID_ZIP", "Invalid ZIP: " + row.name);
	}
	return data;
}

function sha256(data) {
	return crypto.createHash("sha256").update(data).digest("hex");
}

function handler(root, send, isPublished, localFolder = "") {
	let active = 0;
	const indexes = new Map();
	return async (pathname, res) => {
		const match = /^\/api\/servers\/([A-Za-z0-9_-]{1,64})\/mods(?:\/([a-f0-9]{64}))?$/.exec(pathname);
		if (!match) return false;
		const [, id, hash] = match;
		for (const server of indexes.keys()) {
			if (!isPublished(server)) indexes.delete(server);
		}
		if (!isPublished(id)) {
			send(res, 404, { error: "no mod downloads for this server" });
			return true;
		}
		if (active >= 4) {
			send(res, 503, { error: "download service busy" });
			return true;
		}
		active++;
		try {
			if (!hash) {
				const rows = await index(root, id, localFolder);
				if (!rows) throw new Error("invalid shared mod directory");
				const published = new Map();
				const packages = [];
				for (const row of rows) {
					const digest = sha256(await checkedBytes(row));
					if (published.has(digest)) continue;
					published.set(digest, row);
					packages.push({ name: row.name, size: row.size, sha256: digest });
				}
				indexes.set(id, published);
				send(res, 200, { schema_version: 1, packages });
				return true;
			}
			const row = HASH.test(hash) && indexes.get(id)?.get(hash);
			if (!row) {
				send(res, 404, { error: "refresh the mod manifest" });
				return true;
			}
			// Recheck the allowed path and the exact bytes before serving.
			const rows = await index(root, id, localFolder);
			const current = rows?.find((item) => item.file === row.file && item.size === row.size);
			if (!current) throw new Error("archive changed");
			const data = await checkedBytes(current);
			if (sha256(data) !== hash) throw new Error("archive changed");
			if (res.destroyed) return true;
			await new Promise((resolve) => {
				res.once("close", resolve);
				res.writeHead(200, {
					"Content-Type": "application/zip",
					"Content-Length": data.length,
					"Cache-Control": "no-store",
					"X-Content-Type-Options": "nosniff",
				});
				res.end(data, resolve);
			});
		} catch (error) {
			if (!res.headersSent) {
				const code = error instanceof ModListError ? error.code : "UNAVAILABLE";
				console.error("[Directory] Shared mods unavailable for server " + id + ": " +
					(error instanceof ModListError ? error.message : "check the shared folder and permissions"));
				send(res, 503, { error: "shared mods unavailable; refresh the manifest", code });
			}
		} finally {
			active--;
		}
		return true;
	};
}

module.exports = { handler };
