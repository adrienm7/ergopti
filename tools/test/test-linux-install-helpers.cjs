// tools/test/test-linux-install-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Linux Install Helpers
 * DESCRIPTION:
 * Runs the small scripts the installer, the launcher and package removal share:
 * the configuration base, the layout registry copy, the source capability probe
 * and the stop of running sessions at removal. Every program that would touch
 * the machine is a stub, and every file lives in a temporary folder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable, bashPath } = require('../lib/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');

const INSTALL = appPath('linux', 'install');
const HANG_BOUND_MS = 30000;

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'install-helpers-'));
let planted = 0;
const failures = [];

/**
 * Records one failed case without stopping the others.
 * @param {string} name What a developer sees when it fails.
 * @param {Function} fn The assertions.
 */
function check(name, fn) {
	try {
		fn();
	} catch (error) {
		failures.push(`${name}: ${error.message}`);
	}
}

/**
 * Makes one empty planted folder.
 * @returns {string} Its absolute path.
 */
function folder() {
	const made = path.join(scratch, String(planted++));
	fs.mkdirSync(made);
	return made;
}

/**
 * Writes one planted file with its folders.
 * @param {string} file Absolute path.
 * @param {string} body Content.
 * @param {number} [mode] File mode.
 */
function plant(file, body, mode = 0o644) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, body, { mode });
}

/**
 * Makes a folder of stubbed programs that record their calls.
 * @param {Object<string,string>} programs Name to bash body.
 * @returns {{dir: string, calls: Function}}
 */
function stubs(programs) {
	const dir = folder();
	const log = path.join(dir, 'calls');
	for (const [name, body] of Object.entries(programs))
		plant(
			path.join(dir, name),
			`#!/bin/bash\nprintf '%s\\n' "${name} $*" >> '${bashPath(log)}'\n${body}\n`,
			0o755
		);
	return {
		dir,
		calls: () =>
			fs.existsSync(log) ? fs.readFileSync(log, 'utf8').split('\n').filter(Boolean) : []
	};
}

/**
 * Runs bash on a script text, with only the given variables.
 * @param {string} script Script text.
 * @param {string[]} args Positional parameters.
 * @param {Object<string,string>} [env] Variables.
 * @returns {{status: number, stdout: string, stderr: string}}
 */
function bash(script, args, env = {}) {
	const result = spawnSync(bashExecutable(), ['-c', script, 'case', ...args], {
		encoding: 'utf8',
		env: { PATH: process.env.PATH, ...env },
		timeout: HANG_BOUND_MS
	});
	assert.ifError(result.error);
	return { status: result.status, stdout: result.stdout, stderr: result.stderr };
}

/** The configuration base every install, start and removal agree on. */
function configHome() {
	const script =
		'source "$1" || exit 90\nbase=unset\nergopti_resolve_config_home base\nprintf "%s" "$base"';
	const resolve = (env) =>
		bash(script, [bashPath(path.join(INSTALL, 'config_home.sh'))], env).stdout;
	check('an absolute XDG base is taken without its trailing slashes', () => {
		assert.equal(resolve({ XDG_CONFIG_HOME: '/base//', HOME: '/accounts/a' }), '/base');
		assert.equal(resolve({ XDG_CONFIG_HOME: '/', HOME: '/accounts/a' }), '/');
	});
	check('a relative XDG base falls back to the account folder', () => {
		assert.equal(
			resolve({ XDG_CONFIG_HOME: 'base', HOME: '/accounts/a///' }),
			'/accounts/a/.config'
		);
		assert.equal(resolve({ HOME: '/' }), '/.config');
	});
	check('without an absolute HOME the temporary folder holds the base', () => {
		assert.equal(resolve({ HOME: 'a', TMPDIR: '/scratch//' }), '/scratch/.config');
		assert.equal(resolve({ TMPDIR: 'relative' }), '/tmp/.config');
		assert.equal(resolve({}), '/tmp/.config');
	});
}

/** A source that carries the registry has nothing more to copy. */
function layoutRegistry() {
	check('an empty registry source copies nothing at all', () => {
		// Stubbed: an unguarded copy of "/." would read the whole machine.
		const tools = stubs({ cp: ':', install: ':' });
		const run = bash('source "$1" || exit 90\nPATH="$2:$PATH"\ninstall_layout_registry "" "$3"', [
			bashPath(path.join(INSTALL, 'layout_registry.sh')),
			bashPath(tools.dir),
			bashPath(folder())
		]);
		assert.deepEqual([run.status, run.stderr, tools.calls()], [0, '', []]);
	});
}

/** The probe that admits a source build of the publication module. */
function sourceProbe() {
	const probe = 'source "$1" || exit 90\nPATH="$2"\nnative_source_compile_probe "$3"';
	const script = bashPath(path.join(INSTALL, 'native_source_build.sh'));
	const complete = () => {
		const source = folder();
		for (const name of ['archive_publication.c', 'archive_publication.h'])
			plant(path.join(source, name), 'source');
		return source;
	};
	const run = (source, tools, env) =>
		bash(probe, [script, bashPath(tools.dir), bashPath(source)], env).status;
	check('a complete source is parsed by the system compiler', () => {
		const tools = stubs({ cc: ':', gcc12: ':' });
		const source = complete();
		assert.equal(run(source, tools), 0);
		assert.equal(run(source, tools, { CC: 'gcc12' }), 0);
		const calls = tools.calls();
		assert.match(calls[0], /^cc .*-fsyntax-only .*archive_publication\.c$/);
		assert.match(calls[1], /^gcc12 .*-fsyntax-only /);
	});
	check('a source that lacks a file, or links one, is refused before any compiler', () => {
		for (const name of ['archive_publication.c', 'archive_publication.h']) {
			const missing = complete();
			fs.rmSync(path.join(missing, name));
			const tools = stubs({ cc: ':' });
			assert.equal(run(missing, tools), 1, `without ${name}`);
			if (process.platform !== 'win32') {
				const linked = complete();
				fs.renameSync(path.join(linked, name), path.join(linked, 'other'));
				fs.symlinkSync('other', path.join(linked, name));
				assert.equal(run(linked, tools), 1, `with ${name} linked`);
			}
			assert.deepEqual(tools.calls(), []);
		}
	});
	check('a machine without a compiler, or whose compiler refuses, is refused', () => {
		assert.equal(run(complete(), stubs({})), 1);
		assert.equal(run(complete(), stubs({ cc: 'exit 3' })), 3);
	});
}

/**
 * Plants the removal hook with its session folder moved below a temporary root.
 * A regular file stands for the session bus: no real bus is ever reached.
 * @param {string[]} sessions Names of the session folders that hold a bus.
 * @param {Object<string,string>} [programs] Stubs replacing the default ones.
 * @returns {{run: Function, calls: Function, runtime: string}}
 */
function removal(sessions, programs = {}) {
	const root = folder();
	const runtime = path.join(root, 'sessions');
	fs.mkdirSync(runtime);
	for (const name of sessions) plant(path.join(runtime, name, 'bus'), 'bus');
	plant(
		path.join(root, 'install', 'stop_sessions.sh'),
		fs
			.readFileSync(path.join(INSTALL, 'stop_sessions.sh'), 'utf8')
			.replaceAll('/run/user/', `${bashPath(runtime)}/`)
			.replaceAll('[ -S ', '[ -f ')
	);
	fs.copyFileSync(path.join(INSTALL, 'messages.sh'), path.join(root, 'install', 'messages.sh'));
	fs.cpSync(
		appPath('linux', '_generated', 'shell_messages'),
		path.join(root, '_generated', 'shell_messages'),
		{ recursive: true }
	);
	const tools = stubs({
		id: 'echo 0',
		getent: 'echo "user$2:x:$2:$2::/accounts/user$2:/bin/bash"',
		runuser: 'export ACCOUNT="$2"\nwhile [ "$1" != systemctl ]; do shift; done\nexec "$@"',
		systemctl: '[ "$2" != show ] || echo "/usr/lib/systemd/user/${@: -4:1}"',
		...programs
	});
	return {
		runtime,
		calls: () => tools.calls().filter((line) => line.startsWith('systemctl ')),
		run: () =>
			bash(
				'PATH="$2:$PATH" exec "$BASH" "$1"',
				[bashPath(path.join(root, 'install', 'stop_sessions.sh')), bashPath(tools.dir)],
				{ LANG: 'C' }
			)
	};
}

/** Package removal stops the package's own unit in every live session. */
function sessionStop() {
	const stopped = (hook) => hook.calls().filter((line) => line.includes('disable --now')).length;
	check('only root may stop the sessions', () => {
		const hook = removal(['1000'], { id: 'echo 1000' });
		const run = hook.run();
		assert.equal(run.status, 77);
		assert.match(run.stderr, /\broot\b/);
		assert.deepEqual(hook.calls(), []);
	});
	check('a session folder without a bus is passed over, the next one still stopped', () => {
		const hook = removal(['1001']);
		fs.mkdirSync(path.join(hook.runtime, '1000'));
		const run = hook.run();
		assert.deepEqual([run.status, stopped(hook)], [0, 1], run.stderr);
	});
	check('a session folder that is no user number stops the removal', () => {
		const hook = removal(['1000x']);
		assert.equal(hook.run().status, 1);
		assert.deepEqual(hook.calls(), []);
	});
	check('an account the directory names differently stops the removal', () => {
		for (const getent of ['echo "other:x:4:4::/accounts/other:/bin/bash"', 'echo ":x:$2:$2::/:"']) {
			const hook = removal(['1000'], { getent });
			const run = hook.run();
			assert.equal(run.status, 1, getent);
			assert.equal(run.stderr, '[stop_sessions] code=identity-mismatch uid=1000\n');
			assert.deepEqual(hook.calls(), []);
		}
	});
	check('a session whose manager does not answer stops the removal', () => {
		const hook = removal(['1000'], { systemctl: 'exit 1' });
		assert.equal(hook.run().status, 1);
	});
	check('a session that ended while being asked is left, the next one still stopped', () => {
		const hook = removal(['1000', '1001'], {
			systemctl: [
				'if [ "$ACCOUNT" = user1000 ]; then rm -- "${XDG_GONE}"; exit 1; fi',
				'[ "$2" != show ] || echo /usr/lib/systemd/user/${@: -4:1}'
			].join('\n'),
			runuser: [
				'export ACCOUNT="$2" XDG_GONE="${5#XDG_RUNTIME_DIR=}/bus"',
				'while [ "$1" != systemctl ]; do shift; done',
				'exec "$@"'
			].join('\n')
		});
		const run = hook.run();
		assert.deepEqual([run.status, stopped(hook)], [0, 1], run.stderr);
	});
}

try {
	configHome();
	layoutRegistry();
	sourceProbe();
	sessionStop();
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

if (failures.length) {
	console.error(`linux install helpers: ${failures.length} failure(s)`);
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exitCode = 1;
} else {
	console.log('linux install helpers: ok');
}
