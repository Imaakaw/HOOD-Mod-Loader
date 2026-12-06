"use strict";

const crypto = require("node:crypto");
const fs = require("node:fs");
const http = require("node:http");
const net = require("node:net");
const path = require("node:path");
const { spawn, spawnSync } = require("node:child_process");

const ROOT = __dirname;
const HOST = "127.0.0.1";
const PORT = Number.parseInt(process.env.HOOD_CONTROL_PORT || "8788", 10);
const PAGE = path.join(ROOT, "HOOD_Server_Panel.html");
const ADMIN_PAGE = path.join(ROOT, "HOOD_Server_Admin.html");
const LIVE = path.join(ROOT, "hood_admin.live.json");
const REQUEST = path.join(ROOT, "hood_admin.request.json");
const RESULT = path.join(ROOT, "hood_admin.result.json");
let adminBusy = false;
const TOKEN_FILE = path.join(ROOT, "hood_server_control.token");
const STOP_FILE = path.join(ROOT, "hood_server.stop");
const SERVER_BATCH = path.join(ROOT, "HOOD_Server.bat");
const CONFIG = path.join(ROOT, "hood_server.cfg");
const STOP_WAIT_MS = 20_000;

function loadOrCreateToken() {
	try {
		const existing = fs.readFileSync(TOKEN_FILE, "utf8").trim();
		if (/^[a-f0-9]{64}$/i.test(existing)) return existing;
		throw new Error("Move the old hood_server_control.token aside and restart to generate a new private key.");
	} catch (error) {
		if (error.code !== "ENOENT") throw error;
		const token = crypto.randomBytes(32).toString("hex");
		try {
			fs.writeFileSync(TOKEN_FILE, token + "\n", { flag: "wx", mode: 0o600 });
			return token;
		} catch (writeError) {
			if (writeError.code !== "EEXIST") throw writeError;
			return loadOrCreateToken();
		}
	}
}

const token = loadOrCreateToken();

function sendJson(res, status, value) {
	const body = JSON.stringify(value);
	res.writeHead(status, {
		"Content-Type": "application/json; charset=utf-8",
		"Content-Length": Buffer.byteLength(body),
		"Cache-Control": "no-store",
		"X-Content-Type-Options": "nosniff",
		"Referrer-Policy": "no-referrer",
		"Content-Security-Policy": "default-src 'self'; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'",
	});
	res.end(body);
}

function tokenMatches(req) {
	const header = req.headers.authorization || "";
	if (!header.startsWith("Bearer ")) return false;
	const supplied = Buffer.from(header.slice(7));
	const expected = Buffer.from(token);
	return supplied.length === expected.length && crypto.timingSafeEqual(supplied, expected);
}

function sameOrigin(req) {
	const origin = req.headers.origin || "";
	return origin === `http://127.0.0.1:${PORT}` || origin === `http://localhost:${PORT}`;
}

function powerShellJson(script) {
	const result = spawnSync("powershell.exe", ["-NoProfile", "-NonInteractive", "-Command", script], {
		cwd: ROOT,
		encoding: "utf8",
		windowsHide: true,
		timeout: 5000,
	});
	if (result.error || result.status !== 0) {
		throw new Error((result.stderr || result.error?.message || "Windows process query failed").trim());
	}
	const text = (result.stdout || "").trim();
	return text ? JSON.parse(text) : [];
}

function processIds(kind) {
	const filter = kind === "server"
		? "$_.Name -eq 'HOOD.exe' -and $_.CommandLine -match '--hood-server'"
		: "$_.Name -eq 'cmd.exe' -and $_.CommandLine -match 'HOOD_Server\\.bat'";
	const script = `$ErrorActionPreference='Stop'; $ids=@(Get-CimInstance Win32_Process | Where-Object { ${filter} } | ForEach-Object { [int]$_.ProcessId }); ConvertTo-Json -InputObject $ids -Compress`;
	const result = powerShellJson(script);
	return Array.isArray(result) ? result.map(Number) : [Number(result)];
}

function portFromConfig() {
	try {
		const cfg = fs.readFileSync(CONFIG, "utf8");
		const section = cfg.match(/\[server\]([\s\S]*?)(?:\r?\n\[|$)/i)?.[1] || "";
		return Number(section.match(/^\s*port\s*=\s*(\d+)/mi)?.[1] || 27015);
	} catch (_error) {
		return 27015;
	}
}

function status() {
	if (process.platform !== "win32") {
		return { state: "unknown", pids: [], port: portFromConfig(), players: null };
	}
	const pids = processIds("server");
	const wrappers = processIds("wrapper");
	return {
		state: pids.length > 0 ? "running" : wrappers.length > 0 ? "starting" : "stopped",
		pids,
		port: portFromConfig(),
		players: null,
	};
}

function delay(ms) {
	return new Promise((resolve) => setTimeout(resolve, ms));
}

async function startServer() {
	if (process.platform !== "win32") throw new Error("El lanzador de HOOD requiere Windows.");
	let current = status();
	if (current.state !== "stopped") return { ...current, message: "El servidor ya está iniciado o arrancando." };
	if (!fs.existsSync(CONFIG)) {
		return { ...current, message: "Falta hood_server.cfg. Ejecuta HOOD_Server.bat una vez para crearlo." };
	}
	if (!fs.existsSync(SERVER_BATCH)) throw new Error("No se encontró HOOD_Server.bat.");
	try { fs.rmSync(STOP_FILE, { force: true }); } catch (_error) {}
	const child = spawn(process.env.ComSpec || "cmd.exe", ["/d", "/c", "call", "HOOD_Server.bat"], {
		cwd: ROOT,
		detached: true,
		windowsHide: true,
		stdio: "ignore",
	});
	child.unref();
	await delay(750);
	current = status();
	return { ...current, message: current.state === "stopped" ? "Se solicitó el inicio del servidor." : "Iniciando servidor dedicado." };
}

async function stopServer() {
	if (process.platform !== "win32") throw new Error("El lanzador de HOOD requiere Windows.");
	let current = status();
	if (current.state === "stopped") return { ...current, message: "El servidor ya está apagado." };
	fs.writeFileSync(STOP_FILE, new Date().toISOString() + "\n", { encoding: "utf8" });
	const until = Date.now() + STOP_WAIT_MS;
	while (Date.now() < until) {
		await delay(500);
		current = status();
		if (current.state === "stopped") {
			return { ...current, message: "El servidor guardó el mundo y se apagó." };
		}
	}
	return { ...status(), message: "La solicitud de apagado sigue pendiente. El servidor guardará antes de cerrar." };
}

function sendPage(res, file = PAGE) {
	const body = fs.readFileSync(file);
	res.writeHead(200, {
		"Content-Type": "text/html; charset=utf-8",
		"Content-Length": body.length,
		"Cache-Control": "no-store",
		"X-Content-Type-Options": "nosniff",
		"Referrer-Policy": "no-referrer",
		"Content-Security-Policy": "default-src 'self'; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'",
	});
	res.end(body);
}

function readObject(file, maxBytes) {
	let fd;
	try {
		fd = fs.openSync(file, "r");
		if (!fs.fstatSync(fd).isFile()) return null;
		const bytes = Buffer.alloc(maxBytes + 1);
		const length = fs.readSync(fd, bytes);
		if (length > maxBytes) return null;
		const parsed = JSON.parse(bytes.subarray(0, length).toString("utf8"));
		return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : null;
	} catch {
		return null;
	} finally {
		if (fd !== undefined) fs.closeSync(fd);
	}
}

function liveStatus() {
	const row = readObject(LIVE, 128 * 1024);
	const age = row ? Math.floor(Date.now() / 1000) - row.updated : NaN;
	if (!row || row.version !== 1 || !Number.isFinite(age) || age < -2 || age > 4 ||
		!/^[a-f0-9]{32}$/.test(row.session) || !Array.isArray(row.players) || !Array.isArray(row.bans)) return null;
	return { session: row.session, players: row.players, bans: row.bans };
}

async function readBody(req) {
	if (req.headers["content-type"]?.split(";")[0] !== "application/json") return null;
	const chunks = [];
	let length = 0;
	for await (const chunk of req) {
		length += chunk.length;
		if (length > 4096) return null;
		chunks.push(chunk);
	}
	try { return JSON.parse(Buffer.concat(chunks).toString("utf8")); }
	catch { return null; }
}

function validAction(body) {
	if (!body || !/^[a-f0-9]{32}$/.test(body.session)) return false;
	if (body.action === "unban") return typeof body.address === "string" && net.isIP(body.address) !== 0;
	if (!["kick", "ban", "give_item"].includes(body.action) ||
		!Number.isInteger(body.peer_id) || body.peer_id < 2 || body.peer_id > 2147483647 ||
		!/^[a-f0-9]{32}$/.test(body.key)) return false;
	return body.action !== "give_item" || (typeof body.item === "string" && body.item.length >= 1 &&
		body.item.length <= 64 && Number.isInteger(body.count) && body.count >= 1 && body.count <= 100);
}

async function adminCommand(req, res) {
	const body = await readBody(req);
	if (!validAction(body)) return sendJson(res, 400, { error: "Acción o parámetros inválidos." });
	const live = liveStatus();
	if (!live) return sendJson(res, 503, { error: "El servidor no está enviando datos al panel." });
	if (live.session !== body.session) return sendJson(res, 409, { error: "El servidor se reinició. Actualiza la lista." });
	if (adminBusy) return sendJson(res, 409, { error: "Hay otra acción pendiente." });
	adminBusy = true;
	const id = crypto.randomBytes(16).toString("hex");
	const expires = Math.floor(Date.now() / 1000) + 6;
	const tmp = REQUEST + "." + id + ".tmp";
	try {
		const existing = readObject(REQUEST, 4096);
		if (existing && existing.expires < Math.floor(Date.now() / 1000)) fs.rmSync(REQUEST, { force: true });
		const command = { id, expires, session: body.session, action: body.action,
			peer_id: body.peer_id, key: body.key, item: body.item, count: body.count, address: body.address };
		fs.writeFileSync(tmp, JSON.stringify(command), { flag: "wx", mode: 0o600 });
		try {
			// Publish only a complete request and never replace a pending one.
			fs.linkSync(tmp, REQUEST);
		} catch (error) {
			if (error.code === "EEXIST") return sendJson(res, 409, { error: "Hay otra acción pendiente." });
			throw error;
		}
		const deadline = Date.now() + 7000;
		while (Date.now() < deadline) {
			const result = readObject(RESULT, 4096);
			if (result?.id === id) {
				return sendJson(res, result.ok ? 200 : 409, { message: result.message, error: result.ok ? undefined : result.message });
			}
			await delay(100);
		}
		return sendJson(res, 504, { error: "Sin confirmación de HOOD. Comprueba el resultado antes de volver a intentarlo." });
	} finally {
		if (readObject(REQUEST, 4096)?.id === id) fs.rmSync(REQUEST, { force: true });
		fs.rmSync(tmp, { force: true });
		adminBusy = false;
	}
}

const server = http.createServer(async (req, res) => {
	const url = new URL(req.url || "/", `http://${HOST}:${PORT}`);
	if (req.method === "GET" && url.pathname === "/health") return sendJson(res, 200, { ok: true });
	if (req.method === "GET" && (url.pathname === "/" || url.pathname === "/panel")) return sendPage(res);
	if (req.method === "GET" && url.pathname === "/admin") return sendPage(res, ADMIN_PAGE);
	if (!["GET", "POST"].includes(req.method)) return sendJson(res, 405, { error: "method not allowed" });
	if (req.method === "POST" && !sameOrigin(req)) return sendJson(res, 403, { error: "origin not allowed" });
	if (!tokenMatches(req)) return sendJson(res, 401, { error: "token inválido" });
	try {
		if (req.method === "GET" && url.pathname === "/api/players") {
			const data = liveStatus();
			return sendJson(res, 200, data ? { online: true, ...data } : { online: false, players: [], bans: [] });
		}
		if (req.method === "POST" && url.pathname === "/api/admin/action") return await adminCommand(req, res);
		if (req.method === "GET" && url.pathname === "/api/status") return sendJson(res, 200, status());
		if (req.method === "POST" && url.pathname === "/api/start") return sendJson(res, 200, await startServer());
		if (req.method === "POST" && url.pathname === "/api/stop") return sendJson(res, 200, await stopServer());
		return sendJson(res, 404, { error: "not found" });
	} catch (error) {
		return sendJson(res, 500, { error: error.message || "control error" });
	}
});

if (process.argv.includes("--launch")) {
	const probe = http.get(`http://${HOST}:${PORT}/health`, (res) => {
		res.resume();
		if (res.statusCode === 200) openPanel();
	});
	probe.setTimeout(500, () => probe.destroy());
	probe.on("error", () => {
		const child = spawn(process.execPath, [__filename], {
			cwd: ROOT,
			detached: true,
			windowsHide: true,
			stdio: "ignore",
		});
		child.unref();
		setTimeout(openPanel, 1200);
	});
} else {
	server.listen(PORT, HOST, () => {
		console.log(`HOOD control panel listening on http://${HOST}:${PORT}`);
	});
	server.on("error", (error) => {
		console.error("HOOD control panel:", error.message);
		process.exitCode = 1;
	});
}

function openPanel() {
	spawn(process.env.ComSpec || "cmd.exe", ["/d", "/c", "start", "", `http://127.0.0.1:${PORT}/`], {
		cwd: ROOT,
		detached: true,
		windowsHide: true,
		stdio: "ignore",
	}).unref();
}
