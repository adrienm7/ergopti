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
const { ROOT, linux, pipe, repo, sha256 } = require('../../support/native_run_world.cjs');

const RUNNER = require.resolve('../../../run-linux-fd-sha256-native.cjs');
const HARDWARE = repo('{ergoptia.linux}/tests/hardware');
const DRIVER = path.join(ROOT, repo('{ergoptia.linux}'));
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

/** What follows the tests into the programs they start: the hook that measures them. */
const MEASURING = Object.fromEntries(
	Object.entries(process.env).filter(([name]) => /^(?:NODE_OPTIONS|ERGOPTI_MUTATION_)/.test(name))
);

/**
 * Runs the command with a small program in place of Python: it notes how it was
 * started, then does what the case says, given how often it ran.
 */
function command(words = [], script = 'pass', more = {}) {
	const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'ergopti-digest-'));
	const at = (name) => path.join(folder, name);
	fs.mkdirSync(at('work'));
	if (more.preload) fs.writeFileSync(at('preload.cjs'), more.preload(at));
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
		const answer = spawnSync(
			process.execPath,
			[...(more.preload ? ['--require', at('preload.cjs')] : []), RUNNER, ...words],
			{
				encoding: 'utf8',
				env: {
					...MEASURING,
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
			}
		);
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

/** What one folder kept: what its program printed, and the copy of each source. */
function keepsItsCopies({ inventory, private_directory: kept, root: from }) {
	assert.equal(fs.readFileSync(path.join(kept, 'stdout.private'), 'utf8'), PASSED);
	assert.equal(fs.readFileSync(path.join(kept, 'stderr.private'), 'utf8'), '');
	assert.equal(fs.statSync(kept).mode & 0o777, 0o700);
	for (const name of ['stdout.private', 'stderr.private'])
		assert.equal(fs.statSync(path.join(kept, name)).mode & 0o777, 0o600);
	const names = inventory.map((one) => one.path);
	assert.equal(new Set(names).size, names.length);
	assert.ok(names.includes(`${HARDWARE}/run_fd_sha256_native.lua`));
	assert.ok(names.includes(repo('{ergoptia.linux}/tests/runner_root.lua')));
	assert.ok(names.includes(repo('{ergoptia.linux}/core/network/engine/openssl_digest.lua')));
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
		controls.forEach(keepsItsCopies);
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

/** What the lane wrote of its three folders. */
function controlsOf({ at, made }) {
	const paths = made.find((name) => name.startsWith('ergopti-fd-digest-paths-'));
	return JSON.parse(fs.readFileSync(at(`work/${paths}/controls.private.json`), 'utf8'));
}
const STOPPED = '[FAIL] Native retained FD SHA-256 standalone path controls refused.\n';

linux('an output too long, or a program that is killed, is written down as such', () => {
	const bound = 65536;
	const said = (size) => `(time, pass) => process.stdout.write('x'.repeat(${size}))`;
	const first = ({ status, signal, error, sinks_closed: closed }) => [
		status,
		signal,
		error,
		closed
	];
	for (const [script, wanted] of [
		[said(bound), [0, null, null, true]],
		[said(bound + 1), [null, null, 'true', true]],
		["() => process.kill(process.pid, 'SIGKILL')", [null, 'SIGKILL', null, true]]
	]) {
		const act = (world) => assert.deepEqual(first(controlsOf(world)[0]), wanted);
		assert.deepEqual(command([], script, { act }), [1, '', STOPPED]);
	}
});

linux('a sink that cannot be closed, or a program that cannot start, earns nothing', () => {
	const closed = `const fs = require('node:fs');
const { closeSync, openSync } = fs;
let sink;
fs.openSync = (name, ...rest) => {
	const descriptor = openSync(name, ...rest);
	if (sink === undefined && String(name).endsWith('stdout.private')) sink = descriptor;
	return descriptor;
};
fs.closeSync = (descriptor) => {
	closeSync(descriptor);
	if (descriptor === sink) {
		sink = null;
		throw new Error('EIO');
	}
};`;
	const spawns = `const child = require('node:child_process');
child.spawnSync = () => { throw new Error('no'); };`;
	for (const [preload, sinks] of [
		[closed, false],
		[spawns, true]
	]) {
		const act = (world) => {
			const [{ admitted, status, error, sinks_closed: told }] = controlsOf(world);
			assert.deepEqual([admitted, status, error, told], [false, null, 'true', sinks]);
		};
		assert.deepEqual(command([], 'pass', { preload: () => preload, act }), [1, '', STOPPED]);
	}
});

linux('the lane leaves no sink open', () => {
	const preload = (at) => `const fs = require('node:fs');
process.on('exit', () => {
	const open = fs.readdirSync('/proc/self/fd').map((one) => {
		try { return fs.readlinkSync('/proc/self/fd/' + one); } catch { return ''; }
	});
	fs.writeFileSync(${JSON.stringify(at('open'))}, open.filter((name) => name.endsWith('.private')).join());
});`;
	const act = ({ at }) => assert.equal(fs.readFileSync(at('open'), 'utf8'), '');
	assert.equal(command([], 'pass', { preload, act })[0], 0);
});

linux('a source is copied as it is, whatever the caller masks, or not at all', () => {
	const mask = process.umask(0o077);
	try {
		assert.equal(
			command([], 'pass', { act: (world) => controlsOf(world).forEach(keepsItsCopies) })[0],
			0
		);
	} finally {
		process.umask(mask);
	}
	const nested = repo('{ergoptia.shared}/core/');
	const act = (world) =>
		assert.ok(controlsOf(world)[0].inventory.some((one) => one.path.startsWith(nested)));
	assert.equal(command([], 'pass', { act })[0], 0);
	const root = path.join(ROOT, repo('{ergoptia.shared}'));
	const file = path.join(ROOT, repo('{ergoptia.linux}/tests/runner_root.lua'));
	/** One fact of one place is told otherwise. */
	const facts = (place, fact) => () => `const fs = require('node:fs');
const { lstatSync } = fs;
fs.lstatSync = (name, ...rest) => {
	const fact = lstatSync(name, ...rest);
	if (name === ${JSON.stringify(place)}) fact.${fact} = () => true;
	if (name === ${JSON.stringify(place)} && '${fact}' === 'isSymbolicLink') fact.isFile = fact.isDirectory = () => false;
	return fact;
};`;
	const entry = () => `const fs = require('node:fs');
const { readdirSync } = fs;
fs.readdirSync = (name, ...rest) => {
	const entries = readdirSync(name, ...rest);
	if (name === ${JSON.stringify(root)}) entries[0].isSymbolicLink = () => true;
	return entries;
};`;
	const other = () => `const fs = require('node:fs');
const { readFileSync } = fs;
fs.readFileSync = (name, ...rest) =>
	name === ${JSON.stringify(file)} ? Buffer.from('other') : readFileSync(name, ...rest);`;
	for (const [preload, refusal] of [
		[facts(root, 'isSymbolicLink'), 'Error: Native source directory refused.'],
		[facts(file, 'isSymbolicLink'), 'Error: Native source file refused.'],
		[entry, 'Error: Native source alias refused.'],
		[other, 'Error: Native source copy did not preserve bytes and mode.']
	]) {
		const told = (world) => {
			assert.deepEqual(controlsOf(world), [{ refused: refusal }]);
			assert.equal(world.started.length, 0);
		};
		assert.deepEqual(command([], 'pass', { preload, act: told }), [1, '', STOPPED], refusal);
	}
});

linux('the interpreter is the Python of the path, unless one is named', () => {
	const act = ({ started }) => assert.equal(started.length, 4);
	const preload = (at) => `const fs = require('node:fs');
fs.mkdirSync(${JSON.stringify(at('own'))});
fs.copyFileSync(${JSON.stringify(at('python'))}, ${JSON.stringify(at('own/python3'))});
process.env.PATH = ${JSON.stringify(at('own'))} + ':' + process.env.PATH;
delete process.env.PYTHON;`;
	assert.equal(command([], 'pass', { preload, act })[0], 0);
	const { receipt } = require(RUNNER);
	const told = (stdout) =>
		receipt({ status: 0, signal: null, sinks_closed: true, stdout, stderr: '' });
	assert.deepEqual(
		[told(PASSED), told(`${PASSED}\n`), told(PASSED.trimEnd())],
		[true, false, false]
	);
});

linux('what the lane keeps is private below any folder, and a pipe is no source', () => {
	const shared = () => `require('node:fs').chmodSync(process.env.TMPDIR, 0o2700);`;
	const act = ({ at, made }) => {
		assert.equal(made.length, 5);
		for (const name of made)
			assert.equal(fs.statSync(at(`work/${name}`)).mode & 0o7777, 0o700, name);
	};
	assert.equal(command([], 'pass', { preload: shared, act })[0], 0);
	const file = path.join(ROOT, repo('{ergoptia.linux}/tests/runner_root.lua'));
	const piped = () => `const fs = require('node:fs');
const { lstatSync } = fs;
fs.lstatSync = (name, ...rest) => {
	const fact = lstatSync(name, ...rest);
	if (name === ${JSON.stringify(file)}) fact.isFile = () => false;
	return fact;
};`;
	const told = (world) =>
		assert.deepEqual(controlsOf(world), [{ refused: 'Error: Native source file refused.' }]);
	assert.deepEqual(command([], 'pass', { preload: piped, act: told }), [1, '', STOPPED]);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-digest-pipe-'));
	try {
		assert.deepEqual(command(['--evidence', pipe(path.join(folder, 'pipe'))]), [
			1,
			'',
			'[FAIL] Native retained FD SHA-256: evidence receipt refused.\n'
		]);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

linux('a last folder that cannot be made is a failure, though three lines are written', () => {
	const preload = () => `const fs = require('node:fs');
const { mkdirSync } = fs;
fs.mkdirSync = (name, ...rest) => {
	if (String(name).endsWith('line\\ncheckout')) throw new Error('ENOSPC');
	return mkdirSync(name, ...rest);
};`;
	const act = (world) => {
		const controls = controlsOf(world);
		assert.deepEqual(
			controls.map(({ admitted }) => admitted),
			[true, true, undefined]
		);
		assert.deepEqual(controls[2], { refused: 'Error: ENOSPC' });
	};
	assert.deepEqual(command([], 'pass', { preload, act }), [1, '', STOPPED]);
});

linux('a record already there is not the one of the lane', () => {
	const script =
		"(time, pass, fs) => { pass(); if (time === 3) fs.writeFileSync('../controls.private.json', ''); }";
	assert.deepEqual(command([], script), [
		1,
		'',
		'[FAIL] Native retained FD SHA-256 path control namespace refused.\n'
	]);
});

test('a lane that is only loaded starts nothing and says nothing', () => {
	for (const lane of [RUNNER, require.resolve('../../../run-linux-runtime-native.cjs')]) {
		const { status, stdout, stderr } = spawnSync(
			process.execPath,
			['--eval', `require(${JSON.stringify(lane)})`],
			{ encoding: 'utf8', env: { PATH: '/nowhere' } }
		);
		assert.deepEqual([status, stdout, stderr], [0, '', ''], lane);
	}
});
