// tools/test/test-ollama-server-command.cjs

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../lib/host/git-bash.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const MACOS_ROOT = path.join(ROOT, 'apps', 'ergoptia', 'src', 'macos');
const SHARED_LUA_ROOT = path.join(ROOT, 'apps', 'ergoptia', 'src', '_shared');
const PORT = 45678;

function toBashPath(filePath) {
	if (process.platform !== 'win32') return filePath;
	const match = path.resolve(filePath).match(/^([A-Za-z]):[\\/](.*)$/);
	if (!match) throw new Error(`cannot convert path for Git Bash: ${filePath}`);
	return `/${match[1].toLowerCase()}/${match[2].replace(/\\/g, '/')}`;
}

function shellQuote(value) {
	return `'${String(value).replace(/'/g, `'"'"'`)}'`;
}

/** The [adapters] proxy relay deadlines of the real timings registry, as a Lua table literal. */
function luaTimings() {
	const toml = fs.readFileSync(
		path.join(
			ROOT,
			'apps',
			'ergoptia',
			'src',
			'_shared',
			'core',
			'timing',
			'data',
			'constants.toml'
		),
		'utf8'
	);
	const section = toml.split(/^\[adapters\]$/m)[1].split(/^\[/m)[0];
	const entries = ['dial', 'handshake', 'idle'].map((name) => {
		const key = `proxy_relay_${name}_timeout_ms`;
		const value = new RegExp(`^${key} = (\\d+)$`, 'm').exec(section);
		assert.ok(value, key);
		return `["adapters.${key}"] = ${value[1]}`;
	});
	return `{ ${entries.join(', ')} }`;
}

function buildCommand(fakeBinary, logFile) {
	const moduleRoot = MACOS_ROOT.replace(/\\/g, '/');
	const sharedRoot = SHARED_LUA_ROOT.replace(/\\/g, '/');
	const source = [
		`package.path = ${JSON.stringify(`${moduleRoot}/?.lua;${moduleRoot}/?/init.lua;${sharedRoot}/?.lua;${sharedRoot}/?/init.lua;`)} .. package.path`,
		'package.loaded["core.fs.adapters.storage"] = { get = function(_, default) return default end }', // no proxy override stored
		// Hammerspoon always provides hs.fs.attributes, and FileSystem.exists
		// refuses to classify a path without a metadata probe. Plain Lua has no
		// stat, so this host stand-in reports the regular files the builder
		// locates (the bundled network policy and daemon owner) as present.
		'hs = { fs = { attributes = function(p) local f = io.open(p, "rb"); if not f then return nil end; f:close(); return { mode = "file" } end } }',
		// The prelude reads the shared route inventory through read_with_status,
		// whose symlink-safe walk needs hs.fs.dir and symlinkAttributes. Plain Lua
		// has neither, so the stand-in serves that one file's real bytes.
		'local FileSystem = require("core.fs.adapters.file_system")',
		'local read_with_status = FileSystem.read_with_status',
		'FileSystem.read_with_status = function(p, ...) if p:match("/core/network/data/route_origins%.json$") then local f = assert(io.open(p, "rb")); local bytes = f:read("*a"); f:close(); return bytes, "ok" end; return read_with_status(p, ...) end',
		// Native Windows Lua expands module dots with backslashes. Load this
		// path-sensitive macOS module with its real POSIX filename on every host.
		`package.loaded["ai.engine.api.network_env"] = assert(loadfile(${JSON.stringify(`${moduleRoot}/ai/engine/api/network_env.lua`)}))()`,
		// The timings owner resolves the shared tree through Hammerspoon paths; the
		// stand-in serves the real registry values the builder reads (relay deadlines).
		`package.loaded["core.timing.engine.timings"] = { ms = function(section, key) return assert((${luaTimings()})[section .. "." .. key], key) end }`,
		'local Builder = require("ai.engine.ollama.server_command")',
		`local command, detail = Builder.build(${JSON.stringify(fakeBinary)}, ${JSON.stringify(logFile)}, ${PORT})`,
		'if not command then io.stderr:write(tostring(detail)); os.exit(2) end',
		'io.write(command)'
	].join('; ');
	const result = spawnSync('lua', ['-e', source], {
		cwd: MACOS_ROOT,
		encoding: 'utf8'
	});
	assert.equal(result.status, 0, result.stderr || result.stdout);
	return result.stdout;
}

function readOnlyLog(logDir) {
	const names = fs.readdirSync(logDir).filter((name) => /^Ergoptia_.*\.log$/.test(name));
	assert.equal(names.length, 1, `expected one dated log in ${logDir}`);
	return fs.readFileSync(path.join(logDir, names[0]), 'utf8');
}

const bash = bashExecutable();
const temporaryRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ollama-command-'));

try {
	const fakeBinaryPath = path.join(temporaryRoot, 'fake ollama');
	fs.writeFileSync(
		fakeBinaryPath,
		[
			'#!/usr/bin/env bash',
			'if [[ "$1" != "serve" ]]; then exit 64; fi',
			'printf "first line\\nhost=%s" "$OLLAMA_HOST"',
			''
		].join('\n')
	);
	const fakeBinary = toBashPath(fakeBinaryPath);
	const chmod = spawnSync(bash, ['-c', `chmod +x ${shellQuote(fakeBinary)}`], { encoding: 'utf8' });
	assert.equal(chmod.status, 0, chmod.stderr || chmod.stdout);

	const mutantDir = path.join(temporaryRoot, 'mutant');
	fs.mkdirSync(mutantDir);
	const mutantCommand = buildCommand(
		fakeBinary,
		`${toBashPath(mutantDir)}/Ergoptia_launch.log`
	).replace('while IFS= read -r LINE || [ -n "$LINE" ]; do', 'while IFS= read -r LINE; do');
	const mutantRun = spawnSync(bash, ['-c', mutantCommand], { encoding: 'utf8' });
	assert.equal(mutantRun.status, 0, mutantRun.stderr || mutantRun.stdout);
	const mutantLog = readOnlyLog(mutantDir);
	assert.match(mutantLog, /first line/);
	assert.doesNotMatch(
		mutantLog,
		/host=/,
		'the behavioral harness must detect the original unterminated-tail loss'
	);

	const fixedDir = path.join(temporaryRoot, 'fixed');
	fs.mkdirSync(fixedDir);
	const command = buildCommand(fakeBinary, `${toBashPath(fixedDir)}/Ergoptia_launch.log`);
	assert.match(command, new RegExp(`OLLAMA_HOST=.*127\\.0\\.0\\.1:${PORT}`));
	const run = spawnSync(bash, ['-c', command], { encoding: 'utf8' });
	assert.equal(run.status, 0, run.stderr || run.stdout);
	const fixedLog = readOnlyLog(fixedDir);
	assert.match(fixedLog, /first line/);
	assert.match(
		fixedLog,
		new RegExp(`host=127\\.0\\.0\\.1:${PORT}`),
		'the final non-newline record and configured bind port must reach the dated log'
	);

	console.log('ollama server command: ok');
} finally {
	fs.rmSync(temporaryRoot, { recursive: true, force: true });
}
