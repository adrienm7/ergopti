// tools/lib/host/git-bash.cjs

/**
 * ==============================================================================
 * MODULE: The Bash A Tool Spawns
 * DESCRIPTION:
 * The single resolver for the bash that build and test scripts spawn.
 *
 * WHY A BARE "bash" IS WRONG ON WINDOWS:
 * PATH order decides which executable answers, and from PowerShell or cmd the
 * first one is WSL's launcher (System32\bash.exe or WindowsApps\bash.exe). The
 * script then runs inside a Linux distribution, with /mnt/<drive> paths, a
 * checkout whose .git file points at a Windows path, and none of the host's
 * tools. Measured on 2026-09-26: six JS suite checks were red from PowerShell
 * for that reason alone and green from Git Bash, where PATH lists Git's bash
 * first. Each script had grown its own resolver, and the fallbacks disagreed:
 * some fell back to a bare "bash", one to "/bin/bash", one to a fixed
 * C:\Program Files path.
 *
 * FEATURES & RATIONALE:
 * 1. Windows resolves Git for Windows' own bash from `git --exec-path`, the
 *    installation the repository is already driven with, whatever PATH says.
 * 2. Missing is loud: no git, or a Git with no bash, throws. A test that needs
 *    bash fails instead of skipping or reaching WSL.
 * 3. Elsewhere /bin/bash, the interpreter the replayed scripts' shebangs name
 *    (#!/bin/bash): on macOS that is bash 3.2, so a construct it rejects fails
 *    here as it would for users, even when Homebrew's bash comes first on
 *    PATH. A host with no /bin/bash (NixOS) has no bash the shebangs could
 *    name, and takes PATH's bash.
 * 4. A script given as text runs from a private file (spawnBashScript), so
 *    its arguments stay positional parameters and never become shell code.
 * 5. Run as a script (`node <this file> <script.sh> [args...]`) it
 *    runs that script with the same bash. npm hands every script line to
 *    cmd.exe on Windows, so an npm script that starts a bare "bash" reaches
 *    WSL from PowerShell; the npm scripts start their bash scripts this way.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('../repo-paths.cjs');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

/** The interpreter the repository's `#!/bin/bash` scripts name. */
const SYSTEM_BASH = '/bin/bash';

let cachedRoot = null;

/**
 * The Git for Windows installation root: the nearest ancestor of
 * `git --exec-path` that carries the MSYS userland (usr/bin/sh.exe).
 * @returns {string} Absolute directory.
 * @throws {Error} When git cannot run or has no MSYS userland above it.
 */
function gitForWindowsRoot() {
	if (cachedRoot) return cachedRoot;
	const git = spawnSync('git', ['--exec-path'], { encoding: 'utf8' });
	if (git.error || git.status !== 0 || !git.stdout.trim()) {
		throw new Error(
			`git --exec-path failed, so Git for Windows' bash cannot be located: ${git.error || git.stderr}`
		);
	}
	const execPath = path.resolve(git.stdout.trim());
	let root = execPath;
	while (!fs.existsSync(path.join(root, 'usr', 'bin', 'sh.exe'))) {
		const parent = path.dirname(root);
		if (parent === root) throw new Error(`no Git for Windows MSYS userland above ${execPath}`);
		root = parent;
	}
	cachedRoot = root;
	return root;
}

/**
 * The bash executable to spawn: Git for Windows' bin/bash.exe on Windows,
 * which puts the MSYS tools on the script's PATH, and /bin/bash elsewhere
 * (PATH's "bash" on a host that has none).
 * @returns {string}
 * @throws {Error} On Windows, when Git for Windows ships no bash.
 */
function bashExecutable() {
	if (process.platform !== 'win32') return fs.existsSync(SYSTEM_BASH) ? SYSTEM_BASH : 'bash';
	const bash = path.join(gitForWindowsRoot(), 'bin', 'bash.exe');
	if (!fs.existsSync(bash)) throw new Error(`Git for Windows has no ${bash}`);
	return bash;
}

/**
 * Spells a native path for the selected Bash without rewriting POSIX filename bytes.
 * @param {string} value Native path, already resolved when the caller requires it.
 * @returns {string} Git Bash drive spelling on Windows, unchanged bytes elsewhere.
 */
function bashPath(value) {
	if (typeof value !== 'string') throw new TypeError('A Bash path must be a string.');
	if (process.platform !== 'win32') return value;
	return value
		.replaceAll('\\', '/')
		.replace(/^([A-Za-z]):/, (_, drive) => `/${drive.toLowerCase()}`);
}

/**
 * Runs a bash script given as text with bashExecutable(). The text is written
 * to a private temporary file that bash runs, so every argument reaches the
 * script as a positional parameter ("$1"...) and no argument is ever part of
 * the text bash parses, unlike `bash -c <text> <name> <args>`. "$0" is that
 * file's path.
 * @param {string} script Script text.
 * @param {string[]} args Positional parameters, already spelled for bash.
 * @param {import('child_process').SpawnSyncOptions} [options] spawnSync options.
 * @returns {import('child_process').SpawnSyncReturns<string|Buffer>} The run.
 */
function spawnBashScript(script, args, options = {}) {
	if (typeof script !== 'string') throw new TypeError('A bash script must be a string.');
	if (!Array.isArray(args)) throw new TypeError('Bash script arguments must be an array.');
	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-bash-'));
	try {
		const file = path.join(directory, 'script.sh');
		fs.writeFileSync(file, script, { mode: 0o600 });
		return spawnSync(bashExecutable(), [bashPath(file), ...args], options);
	} finally {
		fs.rmSync(directory, { recursive: true });
	}
}

/**
 * Runs a bash script with bashExecutable(), inheriting stdio.
 * @param {string[]} argv The script path, then its arguments.
 * @returns {number} Process exit code: the script's, or 1 when it could not
 *   start or was killed by a signal.
 */
function runScript(argv) {
	if (argv.length === 0) {
		console.error(repoPath('usage: node {tools.lib}/host/git-bash.cjs <script.sh> [args...]'));
		return 2;
	}
	const bash = bashExecutable();
	const result = spawnSync(bash, argv, { stdio: 'inherit' });
	if (result.error) {
		console.error(`${bash} could not start: ${result.error.message}`);
		return 1;
	}
	if (result.status === null) {
		console.error(`${bash} ${argv[0]} was killed by ${result.signal}`);
		return 1;
	}
	return result.status;
}

if (require.main === module) process.exitCode = runScript(process.argv.slice(2));

module.exports = {
	SYSTEM_BASH,
	bashExecutable,
	bashPath,
	gitForWindowsRoot,
	runScript,
	spawnBashScript
};
