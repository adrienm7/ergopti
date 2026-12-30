// tools/test/outside_lots/releases/lanes/fd_digest_lane.test.cjs

/**
 * ==============================================================================
 * MODULE: Native File Digest Lane Test
 * DESCRIPTION:
 * An update is trusted by the digest of its file, computed by the driver itself.
 * The lane that proves that digest runs the driver from three folders with odd
 * names, then from the repository. This goes through its command with a double
 * for the interpreter: what is copied, started and kept, and what refuses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { ROOT, sha256 } = require('../../support/native_run_world.cjs');

const RUNNER = require.resolve('../../../run-linux-fd-sha256-native.cjs');
const HARDWARE = 'apps/ergoptia/src/linux/tests/hardware';
const DRIVER = path.join(ROOT, 'apps/ergoptia/src/linux');
const PASSED = [
	...[1, 2].flatMap((vector) =>
		[
			'native input bytes',
			'pathname absent before digest',
			'independent NIST SHA256',
			'read context timer retirement',
			'exact parent FD close',
			'no retained IO timer debt'
		].map((label) => `PASS vector ${vector} ${label}`)
	),
	'12 PASS, 0 FAIL, 0 SKIP',
	'Native subreaper: 0 adopted descendants physically reaped',
	'Native subreaper closure: {"adopted": 0, "pending": 0, "rescue": 0}',
	''
].join('\n');
const SUBJECT = 'PASS native retained FD SHA-256: 12 checks; 0 failed; 0 skipped.\n';
const PATHS =
	'PASS native retained FD SHA-256 standalone path controls: 3 paths; 0 failed; 0 skipped.\n';
const linux = (name, act) => test(name, { skip: process.platform !== 'linux' }, act);

/**
 * Runs the command with a small program in place of Python: it notes how it was
 * started, then does what the case says, given how often it ran.
 */
function command(words = [], script = 'pass', more = {}) {
	const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'ergopti-digest-'));
	const at = (name) => path.join(folder, name);
	fs.mkdirSync(at('work'));
	fs.writeFileSync(at('passed'), PASSED);
	fs.writeFileSync(
		at('python'),
		`#!${process.execPath}
const fs = require('node:fs');
const notes = ${JSON.stringify(at('notes'))};
fs.appendFileSync(notes, JSON.stringify({ args: process.argv.slice(2), cwd: process.cwd(), env: process.env }) + '\\n');
const time = fs.readFileSync(notes, 'utf8').trim().split('\\n').length;
const pass = () => process.stdout.write(fs.readFileSync(${JSON.stringify(at('passed'))}, 'utf8'));
(${script === 'pass' ? '() => pass()' : script})(time, pass, fs);
`,
		{ mode: 0o755 }
	);
	try {
		const answer = spawnSync(process.execPath, [...(more.preload ?? []), RUNNER, ...words], {
			encoding: 'utf8',
			env: {
				PATH: process.env.PATH,
				TMPDIR: at('work'),
				PYTHON: at('python'),
				LUA_INIT: 'foreign',
				LUA_INIT_5_4: 'foreign',
				LUA_INITIAL: 'kept',
				LUA_PATH: '/foreign',
				LUA_PATH_5_4: '/foreign',
				LUA_PATHS: 'kept',
				LUA_CPATH: '/other',
				...more.environment
			}
		});
		const started = fs.existsSync(at('notes'))
			? fs
					.readFileSync(at('notes'), 'utf8')
					.trim()
					.split('\n')
					.map((line) => JSON.parse(line))
			: [];
		more.act?.({ at, started, made: fs.readdirSync(at('work')).sort() });
		return [answer.status, answer.stdout, answer.stderr];
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

linux('the digest is proved from three odd folders, then from the repository', () => {
	const act = ({ at, started, made }) => {
		assert.equal(started.length, 4);
		const [paths, ...sinks] = [
			made.find((name) => name.startsWith('ergopti-fd-digest-paths-')),
			...made.filter((name) => name.startsWith('ergopti-fd-digest-native-'))
		];
		assert.equal(sinks.length, 4);
		const root = at(`work/${paths}`);
		const folders = ['ordinary', 'literal\\checkout', 'line\ncheckout'];
		const roots = [...folders.map((name) => path.join(root, name)), ROOT];
		started.forEach(({ args, cwd, env }, index) => {
			const hardware = path.join(roots[index], HARDWARE);
			assert.deepEqual(args, [
				path.join(hardware, 'core/run_native_subreaper.py'),
				'luajit',
				path.join(hardware, 'run_fd_sha256_native.lua')
			]);
			const last = index === 3;
			assert.equal(cwd, last ? DRIVER : path.join(root, 'cwd'));
			assert.deepEqual(
				[env.LUA_INIT, env.LUA_INIT_5_4, env.LUA_INITIAL, env.LUA_PATHS, env.LUA_CPATH],
				[undefined, undefined, 'kept', 'kept', '/own/?.so']
			);
			const common = path.join(DRIVER, '../common');
			assert.equal(
				env.LUA_PATH,
				last
					? `${DRIVER}/?.lua;${DRIVER}/?/init.lua;${common}/?.lua;${common}/?/init.lua`
					: undefined
			);
			if (!last) assert.equal(env.LUA_PATH_5_4, undefined);
		});
		const file = path.join(root, 'controls.private.json');
		const controls = JSON.parse(fs.readFileSync(file, 'utf8'));
		assert.equal(fs.readFileSync(file, 'utf8'), `${JSON.stringify(controls, null, 2)}\n`);
		assert.deepEqual(
			controls.map(({ inventory, private_directory, ...control }) => control),
			['ordinary', 'literal-backslash', 'newline'].map((label, index) => ({
				label,
				admitted: true,
				root: roots[index],
				status: 0,
				signal: null,
				error: null,
				sinks_closed: true
			}))
		);
		for (const { inventory, private_directory: kept, root: from } of controls) {
			assert.equal(fs.readFileSync(path.join(kept, 'stdout.private'), 'utf8'), PASSED);
			assert.equal(fs.readFileSync(path.join(kept, 'stderr.private'), 'utf8'), '');
			assert.equal(fs.statSync(kept).mode & 0o777, 0o700);
			for (const name of ['stdout.private', 'stderr.private'])
				assert.equal(fs.statSync(path.join(kept, name)).mode & 0o777, 0o600);
			const names = inventory.map((one) => one.path);
			assert.equal(new Set(names).size, names.length);
			assert.ok(names.includes(`${HARDWARE}/run_fd_sha256_native.lua`));
			assert.ok(names.includes('apps/ergoptia/src/linux/tests/runner_root.lua'));
			assert.ok(names.includes('apps/ergoptia/src/linux/core/network/engine/openssl_digest.lua'));
			assert.ok(
				names.every((name) => name.endsWith('.lua') || name.endsWith('run_native_subreaper.py'))
			);
			for (const one of [inventory[0], inventory.at(-1), inventory.at(-3)]) {
				const [source, copy] = [ROOT, from].map((base) => path.join(base, one.path));
				const bytes = fs.readFileSync(source);
				const mode = fs.statSync(source).mode & 0o7777;
				assert.deepEqual(fs.readFileSync(copy), bytes);
				assert.equal(fs.statSync(copy).mode & 0o7777, mode);
				assert.deepEqual(one, { path: one.path, mode, bytes: bytes.length, sha256: sha256(bytes) });
				const folder = (base) => fs.statSync(path.dirname(path.join(base, one.path))).mode & 0o777;
				if (one === inventory[0]) assert.equal(folder(from), folder(ROOT));
			}
		}
		for (const name of ['', 'cwd', ...folders])
			assert.equal(fs.statSync(path.join(root, name)).mode & 0o777, 0o700, name);
		assert.equal(fs.statSync(file).mode & 0o777, 0o600);
	};
	const told = command([], 'pass', { environment: { ERGOPTI_NATIVE_LUA_CPATH: '/own/?.so' }, act });
	assert.deepEqual(told, [0, SUBJECT, PATHS]);
	const own = ({ started }) => assert.ok(started.every(({ env }) => env.LUA_CPATH === '/other'));
	assert.equal(command([], 'pass', { act: own })[0], 0);
});

linux('one folder that does not prove it refuses the lane', () => {
	const refused = '[FAIL] Native retained FD SHA-256 standalone path controls refused.\n';
	for (const time of [1, 3]) {
		const act = ({ at, made, started }) => {
			assert.equal(started.length, 3, 'the other folders are still tried');
			const paths = made.find((name) => name.startsWith('ergopti-fd-digest-paths-'));
			const controls = JSON.parse(
				fs.readFileSync(at(`work/${paths}/controls.private.json`), 'utf8')
			);
			assert.deepEqual(
				controls.map(({ admitted, status }) => [admitted, status]),
				[1, 2, 3].map((index) => (index === time ? [false, 7] : [true, 0]))
			);
		};
		const script = `(time, pass) => { pass(); if (time === ${time}) process.exitCode = 7; }`;
		assert.deepEqual(command([], script, { act }), [1, '', refused]);
	}
	const last = '(time, pass) => time === 4 ? process.stdout.write("other") : pass()';
	assert.deepEqual(command([], last), [
		1,
		'',
		`${PATHS}[FAIL] Native retained FD SHA-256: prerequisite, control or physical closure receipt refused.\n`
	]);
	// An output beyond the size that is read, and an interpreter that is not there.
	const long = '(time, pass) => { pass(); process.stdout.write("x".repeat(65536)); }';
	assert.deepEqual(command([], long), [1, '', refused]);
	const kept = ({ at, made }) => {
		const paths = made.find((name) => name.startsWith('ergopti-fd-digest-paths-'));
		const [control] = JSON.parse(
			fs.readFileSync(at(`work/${paths}/controls.private.json`), 'utf8')
		);
		assert.deepEqual([control.status, control.signal], [null, null]);
		assert.match(control.error, /ENOENT/);
	};
	assert.deepEqual(command([], 'pass', { environment: { PYTHON: '/nowhere/python' }, act: kept }), [
		1,
		'',
		refused
	]);
	const nowhere = '[FAIL] Native retained FD SHA-256 path control namespace refused.\n';
	assert.deepEqual(command([], 'pass', { environment: { TMPDIR: '/nowhere/tmp' } }), [
		1,
		'',
		nowhere
	]);
});

linux('the evidence is the one line of a passed lane', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-digest-evidence-'));
	const at = (name) => path.join(folder, name);
	try {
		fs.writeFileSync(at('good'), SUBJECT);
		fs.writeFileSync(at('other'), `${SUBJECT}more\n`);
		fs.symlinkSync(at('good'), at('link'));
		assert.deepEqual(command(['--evidence', at('good')]), [0, '12\n', '']);
		const refused = [1, '', '[FAIL] Native retained FD SHA-256: evidence receipt refused.\n'];
		for (const name of ['other', 'link', 'none', '.'])
			assert.deepEqual(command(['--evidence', at(name)]), refused, name);
		const wrong = [1, '', '[FAIL] Native retained FD SHA-256: runner arguments refused.\n'];
		for (const words of [
			['--evidence'],
			['--other', at('good')],
			['--evidence', at('good'), 'more']
		])
			assert.deepEqual(command(words), wrong);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
