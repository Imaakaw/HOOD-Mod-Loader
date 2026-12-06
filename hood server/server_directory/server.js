"use strict";

const crypto = require("node:crypto");
const http = require("node:http");
const { handler: sharedModsHandler } = require("./shared_mods");

const HOST = process.env.HOST || "127.0.0.1";
const PORT = Number.parseInt(process.env.PORT || "8790", 10);
const TOKEN = process.env.DIRECTORY_TOKEN || "";
const TRUST_PROXY = process.env.TRUST_PROXY === "1";
const LOCAL_SHARED_MODS_DIR = process.env.HOOD_LOCAL_SHARED_MODS_DIR || "";
if (LOCAL_SHARED_MODS_DIR && (HOST !== "127.0.0.1" || TRUST_PROXY)) {
	throw new Error("Local shared mods require HOST=127.0.0.1 and no proxy");
}
const MAX_AGE_MS = 90_000;
const MAX_BODY_BYTES = 16 * 1024;
const GAME_ID = "hood";
const MODES = new Set(["RP", "PVP", "SURVIVAL", "PVE", "SANDBOX", "CUSTOM"]);
const servers = new Map();

function send(res, code, value) {
	const body = JSON.stringify(value);
	res.writeHead(code, {
		"Content-Type": "application/json; charset=utf-8",
		"Content-Length": Buffer.byteLength(body),
		"Cache-Control": "no-store",
		"X-Content-Type-Options": "nosniff",
	});
	res.end(body);
}

function clean(value, maxLength) {
	return String(value || "").replace(/[\u0000-\u001f\u007f]/g, "").trim().slice(0, maxLength);
}

// Advertised metadata is advisory; do not sanitize by truncating an identity or hash.
function modRequirements(value) {
	if (!value || value.protocol !== 1 || !value.mods || typeof value.mods !== "object" || Array.isArray(value.mods)) return null;
	const entries = Object.entries(value.mods);
	if (entries.length > 64) return null;
	const mods = Object.create(null);
	for (const [id, row] of entries) {
		if (!id || id.length > 64 || /[\u0000-\u001f\u007f]/.test(id) ||
			!row || typeof row !== "object" || Array.isArray(row) ||
			typeof row.version !== "string" || row.version.length > 32 ||
			typeof row.hash !== "string" || (row.hash !== "" && !/^[a-f0-9]{16}$/.test(row.hash)) ||
			typeof row.mp !== "string" || row.mp.length > 16 || /[\u0000-\u001f\u007f]/.test(row.mp)) return null;
		mods[id] = { version: row.version, hash: row.hash, mp: row.mp };
	}
	return { protocol: 1, mods };
}

function clientAddress(req) {
	let address = req.socket.remoteAddress || "";
	if (TRUST_PROXY && typeof req.headers["x-forwarded-for"] === "string") {
		address = req.headers["x-forwarded-for"].split(",")[0].trim();
	}
	return address.replace(/^::ffff:/i, "");
}

function authorized(req) {
	const header = req.headers.authorization || "";
	const supplied = header.startsWith("Bearer ") ? Buffer.from(header.slice(7)) : Buffer.alloc(0);
	const expected = Buffer.from(TOKEN);
	return TOKEN.length > 0 && supplied.length === expected.length && crypto.timingSafeEqual(supplied, expected);
}

function readBody(req) {
	return new Promise((resolve, reject) => {
		let size = 0;
		const chunks = [];
		req.on("data", (chunk) => {
			size += chunk.length;
			if (size > MAX_BODY_BYTES) {
				reject(new Error("body too large"));
				req.destroy();
				return;
			}
			chunks.push(chunk);
		});
		req.on("end", () => {
			try {
				resolve(JSON.parse(Buffer.concat(chunks).toString("utf8")));
			} catch (_error) {
				reject(new Error("invalid JSON"));
			}
		});
		req.on("error", reject);
	});
}

function publicRows() {
	const now = Date.now();
	for (const [id, row] of servers) {
		if (now - row.last_seen > MAX_AGE_MS) servers.delete(id);
	}
	return Array.from(servers.values())
		.map(({ last_seen: _lastSeen, ...row }) => row)
		.sort((a, b) => a.name.localeCompare(b.name));
}

const serveSharedMods = sharedModsHandler(process.env.SHARED_MODS_ROOT, send, (id) => {
	const row = servers.get(id);
	return row?.shared_mods === true && Date.now() - row.last_seen <= MAX_AGE_MS;
}, LOCAL_SHARED_MODS_DIR);

const server = http.createServer(async (req, res) => {
	const url = new URL(req.url || "/", "http://directory.local");
	if (req.method === "GET" && url.pathname === "/health") {
		return send(res, 200, { ok: true });
	}
	if (req.method === "GET" && url.pathname === "/api/servers") {
		return send(res, 200, { servers: publicRows() });
	}
	if (req.method === "GET" && await serveSharedMods(url.pathname, res)) return;
	if (req.method !== "POST" || url.pathname !== "/api/heartbeat") {
		return send(res, 404, { error: "not found" });
	}
	if (!authorized(req)) return send(res, 401, { error: "unauthorized" });

	let body;
	try {
		body = await readBody(req);
	} catch (error) {
		return send(res, 400, { error: error.message });
	}
	if (!body || typeof body !== "object" || Array.isArray(body)) return send(res, 400, { error: "invalid heartbeat" });
	// Existing HOOD servers do not send game_id.
	if (Object.hasOwn(body, "game_id") && body.game_id !== GAME_ID) {
		return send(res, 400, { error: "unsupported game" });
	}
	const id = clean(body.id, 64);
	const port = Number(body.port);
	const maxPlayers = Number(body.max_players);
	if (!/^[A-Za-z0-9_-]{1,64}$/.test(id) || !Number.isInteger(port) || port < 1 || port > 65535
		|| !Number.isInteger(maxPlayers) || maxPlayers < 2 || maxPlayers > 64) {
		return send(res, 400, { error: "invalid server id, port, or player limit" });
	}
	const players = Math.max(0, Math.min(maxPlayers, Number(body.players) || 0));
	const requirements = modRequirements(body.mod_requirements);
	const mode = typeof body.mode === "string" ? body.mode.trim().toUpperCase() : "";
	const row = {
		id,
		game_id: GAME_ID,
		name: clean(body.name, 64) || "HOOD Dedicated Server",
		motd: clean(body.motd, 160),
		address: clientAddress(req),
		port,
		players,
		max_players: maxPlayers,
		game_version: clean(body.game_version, 32),
		loader_version: clean(body.loader_version, 32),
		fingerprint: clean(body.fingerprint, 64),
		...(MODES.has(mode) ? { mode } : {}),
		...(body.shared_mods === true ? { shared_mods: true } : {}),
		...(requirements ? { mod_requirements: requirements } : {}),
	};
	if (!row.address) return send(res, 400, { error: "could not determine server address" });
	servers.set(id, { ...row, last_seen: Date.now() });
	return send(res, 200, { ok: true, expires_in: MAX_AGE_MS / 1000 });
});

server.listen(PORT, HOST, () => {
	console.log(`HOOD server directory listening on http://${HOST}:${PORT}`);
	if (!TOKEN) console.warn("DIRECTORY_TOKEN is empty; heartbeat registration is disabled until it is set.");
});
