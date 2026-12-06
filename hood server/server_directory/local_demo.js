"use strict";

// One-machine demo: a private loopback directory and the existing Windows launcher.
const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const { spawn } = require("node:child_process");

const serverDir = path.resolve(__dirname, "..");
const pathFile = path.join(serverDir, "hood_game_path.txt");
const gameDir = fs.existsSync(pathFile)
	? path.resolve(serverDir, fs.readFileSync(pathFile, "utf8").trim())
	: serverDir;
const sameDirectory = gameDir.toLowerCase() === serverDir.toLowerCase();
const shared = path.join(serverDir, sameDirectory ? "server_mods" : "mods", "shared");
const config = path.join(serverDir, "hood_server.cfg");

if (!fs.existsSync(path.join(gameDir, "HOOD.exe"))) {
	console.error("No se encontro HOOD.exe. Indica su carpeta en hood_game_path.txt.");
	process.exit(1);
}
if (!fs.existsSync(config)) {
	fs.copyFileSync(path.join(serverDir, "hood_server.example.cfg"), config);
	console.log("Se creo hood_server.cfg. Revisalo y vuelve a iniciar la demostracion.");
	process.exit(0);
}
fs.mkdirSync(shared, { recursive: true });
const token = crypto.randomBytes(32).toString("hex");
const url = "http://127.0.0.1:8790";
const directory = spawn(process.execPath, [path.join(__dirname, "server.js")], {
	cwd: serverDir,
	env: { ...process.env, HOST: "127.0.0.1", PORT: "8790", TRUST_PROXY: "0",
		DIRECTORY_TOKEN: token, HOOD_LOCAL_SHARED_MODS_DIR: shared },
	stdio: ["ignore", "pipe", "inherit"],
});
let game;
let started = false;
let stopping = false;
let output = "";
directory.stdout.on("data", (chunk) => {
	const text = chunk.toString();
	process.stdout.write(text);
	output += text;
	if (started || !output.includes("HOOD server directory listening")) return;
	started = true;
	console.log("Pon los ZIP compartidos en: " + shared);
	console.log("En SERVERS, Directory URL: " + url);
	console.log("El directorio solo admite clientes en esta computadora.");
	game = spawn(process.env.ComSpec || "cmd.exe", ["/d", "/c", "call", "HOOD_Server.bat"], {
		cwd: serverDir,
		env: { ...process.env, HOOD_LOCAL_DIRECTORY_URL: url, HOOD_LOCAL_DIRECTORY_TOKEN: token },
		stdio: "inherit",
	});
	game.on("error", (error) => { console.error(error.message); process.exitCode = 1; directory.kill(); });
	game.on("exit", (code) => { process.exitCode = code || 0; directory.kill(); });
});
directory.on("error", (error) => { console.error(error.message); process.exitCode = 1; });
directory.on("exit", (code) => {
	if (!started) {
		console.error("No se pudo iniciar el directorio local. Comprueba si el puerto 8790 esta ocupado.");
		process.exitCode = code || 1;
	} else if (!stopping && game && game.exitCode === null) {
		console.error("El directorio local se detuvo. Deten el servidor y reinicia la demostracion.");
		fs.writeFileSync(path.join(serverDir, "hood_server.stop"), "");
		process.exitCode = 1;
	}
});
process.on("SIGINT", () => {
	if (stopping) return;
	stopping = true;
	// The normal server polls this marker, saves the world and stops its restart loop.
	fs.writeFileSync(path.join(serverDir, "hood_server.stop"), "");
	console.log("Solicitando el apagado del servidor...");
});
