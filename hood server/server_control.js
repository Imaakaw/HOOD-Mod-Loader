"use strict";

const crypto = require("node:crypto");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");
const { spawn, spawnSync } = require("node:child_process");

const ROOT = __dirname;
const HOST = "127.0.0.1";
const PORT = Number.parseInt(process.env.HOOD_CONTROL_PORT || "8788", 10);
const PAGE = path.join(ROOT, "HOOD_Server_Panel.html");
const TOKEN_FILE = path.join(ROOT, "hood_server_control.token");
const STOP_FILE = path.join(ROOT, "hood_server.stop");
const SERVER_BATCH = path.join(ROOT, "HOOD_Server.bat");
const CONFIG = path.join(ROOT, "hood_server.cfg");
const STOP_WAIT_MS = 20_000;

function loadOrCreateToken() {
	try {
		const existing = fs.readFileSync(TOKEN_FILE, "utf8").trim();
		if (existing.length > 0) return existing;
		throw new Error("hood_server_control.token must not be empty");
	} catch (error) {
		if (error.code !== "ENOENT") throw error;
		const token = crypto.randomBytes(32).toString("hex");
		try {
			fs.writeFileSync(TOKEN_FILE, token + "\n", { flag: "wx", mode: 0o600 });
			return token;
		} catch (writeError) {
			if (writeError.code !== "EEXIST") throw writeError;
			return fs.readFileSync(TOKEN_FILE, "utf8").trim();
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

function sendPage(res) {
	const body = fs.readFileSync(PAGE);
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

const server = http.createServer(async (req, res) => {
	const url = new URL(req.url || "/", `http://${HOST}:${PORT}`);
	if (req.method === "GET" && url.pathname === "/health") return sendJson(res, 200, { ok: true });
	if (req.method === "GET" && (url.pathname === "/" || url.pathname === "/panel")) return sendPage(res);
	if (!["GET", "POST"].includes(req.method)) return sendJson(res, 405, { error: "method not allowed" });
	if (req.method === "POST" && !sameOrigin(req)) return sendJson(res, 403, { error: "origin not allowed" });
	if (!tokenMatches(req)) return sendJson(res, 401, { error: "token inválido" });
	try {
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
