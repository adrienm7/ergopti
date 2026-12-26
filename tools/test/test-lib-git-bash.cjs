// tools/test/test-lib-git-bash.cjs

/**
 * ==============================================================================
 * MODULE: Spawned Bash Resolver Test
 * DESCRIPTION:
 * Resolves the bash of a planted Windows installation and of this host, spells paths
 * for it, and reports how a script ended.
 *
 * ROOT CAUSE ENCODED:
 * On Windows the first bash of the PATH is another system's. A script that failed
 * to start, or was killed, and still reported success hides a red gate.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const printError = console.error;

const real = { spawn: childProcess.spawnSync, exists: fs.existsSync, platform: process.platform };
let spawn = real.spawn;
childProcess.spawnSync = (...args) => spawn(...args);
const load = () => {
	delete require.cache[require.resolve('../lib/host/git-bash.cjs')];
	return require('../lib/host/git-bash.cjs');
};
const on = (platform) => Object.defineProperty(process, 'platform', { value: platform });
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-git-bash-'));
const said = [];
console.error = (line) => said.push(line);
try {
	const plant = (file) => {
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, '');
	};
	const root = path.join(temporary, 'Git');
	const exec = path.join(root, 'mingw64', 'libexec', 'git-core');
	fs.mkdirSync(exec, { recursive: true });
	plant(path.join(root, 'usr', 'bin', 'sh.exe'));
	const calls = [];
	const git = (result) => {
		spawn = (command, args, { encoding }) => {
			calls.push([command, ...args]);
			assert.equal(encoding, 'utf8');
			return { status: 0, stdout: `${exec}\n`, stderr: '', ...result };
		};
	};
	on('win32');
	git({});
	let bash = load();
	assert.throws(() => bash.bashExecutable(), /has no .*bash\.exe/);
	plant(path.join(root, 'bin', 'bash.exe'));
	assert.equal(bash.bashExecutable(), path.join(root, 'bin', 'bash.exe'));
	assert.equal(bash.gitForWindowsRoot(), root);
	assert.deepEqual(calls, [['git', '--exec-path']], 'git is asked once');
	for (const [result, message] of [
		[{ error: new Error('no git'), status: null }, /no git/],
		[{ status: 1, stderr: 'broken' }, /broken/],
		[{ stdout: ' \n' }, /cannot be located/],
		[{ stdout: temporary }, /no Git for Windows MSYS userland above/]
	]) {
		git(result);
		assert.throws(() => load().gitForWindowsRoot(), message);
	}
	git({ stdout: `${root}\n` });
	assert.equal(load().gitForWindowsRoot(), root, 'the first folder counts');
	for (const [value, spelled] of [
		['C:\\a b\\c', '/c/a b/c'],
		['d:/x', '/d/x'],
		['\\\\server\\x', '//server/x'],
		['a\\C:\\b', 'a/C:/b']
	])
		assert.equal(bash.bashPath(value), spelled, value);

	on('linux');
	bash = load();
	assert.equal(bash.bashPath('C:\\a'), 'C:\\a', 'elsewhere a backslash is a character');
	assert.throws(() => bash.bashPath(5), TypeError);
	for (const [present, executable] of [
		[true, '/bin/bash'],
		[false, 'bash']
	]) {
		fs.existsSync = (file) => {
			assert.equal(file, bash.SYSTEM_BASH);
			return present;
		};
		assert.equal(bash.bashExecutable(), executable);
	}
	fs.existsSync = real.exists;

	assert.throws(() => bash.spawnBashScript(5, []), /^TypeError: A bash script must be/);
	assert.throws(() => bash.spawnBashScript('exit', 'x'), TypeError);
	const scripts = [];
	spawn = (command, args, options) => {
		const [script, ...rest] = args;
		scripts.push(script);
		assert.match(path.basename(path.dirname(script)), /^ergopti-bash-./);
		assert.equal(fs.readFileSync(script, 'utf8'), 'echo "$1"');
		assert.equal(fs.statSync(script).mode & 0o777, 0o600, 'the script is private');
		assert.deepEqual([command, rest, options], [bash.bashExecutable(), ['$(x)', ''], { cwd: '/' }]);
		return { status: 7 };
	};
	assert.deepEqual(bash.spawnBashScript('echo "$1"', ['$(x)', ''], { cwd: '/' }), { status: 7 });
	spawn = (_command, [script], options) => {
		scripts.push(script);
		assert.deepEqual(options, {});
		throw new Error('spawn failed');
	};
	assert.throws(() => bash.spawnBashScript('x', []), /spawn failed/);
	assert.equal(new Set(scripts).size, 2);
	for (const script of scripts) assert.ok(!fs.existsSync(path.dirname(script)), 'nothing is left');

	const run = (result, argv = ['s.sh', 'a']) => {
		said.length = 0;
		spawn = (command, args, options) => {
			assert.deepEqual(
				[command, args, options],
				[bash.bashExecutable(), argv, { stdio: 'inherit' }]
			);
			return result;
		};
		return bash.runScript(argv);
	};
	for (const [result, code, message] of [
		[{ status: 0 }, 0],
		[{ status: 5 }, 5],
		[{ status: null, signal: 'SIGKILL' }, 1, /s\.sh was killed by SIGKILL/],
		[{ status: null, error: new Error('EACCES') }, 1, /could not start: EACCES/]
	]) {
		assert.equal(run(result), code);
		if (message) assert.match(said.join('\n'), message);
		assert.equal(said.length, message ? 1 : 0);
	}
	assert.equal(run(null, []), 2);
	assert.match(said.join('\n'), /^usage: /);

	// The module run as a script gives the exit code and the arguments through.
	const file = path.join(temporary, 'ends.sh');
	fs.writeFileSync(file, 'printf %s "$2"; exit "$1"');
	const child = real.spawn(
		process.execPath,
		[require.resolve('../lib/host/git-bash.cjs'), file, '9', 'two words'],
		{ encoding: 'utf8' }
	);
	assert.deepEqual([child.status, child.stdout], [9, 'two words']);
} finally {
	Object.defineProperty(process, 'platform', { value: real.platform });
	childProcess.spawnSync = real.spawn;
	fs.existsSync = real.exists;
	console.error = printError;
	fs.rmSync(temporary, { recursive: true, force: true });
}
console.log('[OK] spawned bash: the right one on each system, and the way a script ended.');
