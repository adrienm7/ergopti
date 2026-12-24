// tools/test/mutation/tools/dev/private-ahk.test.js

/**
 * ==============================================================================
 * MODULE: Private AHK Pipeline Tests
 * DESCRIPTION:
 * The private file sync, the personal section removal and the two watcher
 * scripts on an in-memory file system: exact bytes written, commands, messages
 * and exit codes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { REPO, load, exitCode, fakeFs, fakeProcess, fakeConsole } from '../lib/load-source.js';

const WINDOWS = 'apps/ergoptia/src/windows';
const LOCAL = `${WINDOWS}/.local_ahk_path`;
const PUBLIC = `${WINDOWS}/Main.ahk`;
const BAR = '; =====';
const banner = (title, bar = BAR) => `${bar}\n${bar}\n; === ${title} ===\n${bar}\n${bar}\n`;
const PERSONAL = banner('2/ PERSONAL SHORTCUTS');
const LAYOUT = banner('3/ LAYOUT MODIFICATION');
const KEPT = '; note\n#InputLevel 2\n\n  \n';
const HEAD = 'top\n';
const FULL = `${HEAD}${PERSONAL}${KEPT}secret\n#InputLevel 3\n${LAYOUT}tail\n`;
const STRIPPED = `${HEAD}${PERSONAL}${KEPT}${LAYOUT}tail\n`;

/** Runs the removal over the given folder files. */
function remove(files) {
	const fs = fakeFs(
		Object.fromEntries(Object.entries(files).map(([n, c]) => [`${WINDOWS}/${n}`, c]))
	);
	const listed = [];
	fs.readdirSync = (dir) => {
		listed.push(dir);
		return Object.keys(files);
	};
	const console_ = fakeConsole();
	load('tools/dev/remove_ahk_personal_configuration.js', {
		console: console_,
		fakes: { fs, path }
	});
	return { fs, listed, out: console_.out };
}

/** The content the removal leaves in one file, or null when it writes nothing. */
function removed(content) {
	const run = remove({ 'a.ahk': content });
	return run.fs.log.length ? run.fs.log[0][2] : null;
}

test('the personal section is emptied down to its #InputLevel, in AHK files only', () => {
	const run = remove({ 'a.ahk': FULL, 'b.txt': FULL, 'c.ahk': 'nothing\n', 'd.ahk': FULL });
	assert.deepEqual(run.listed, [WINDOWS]);
	assert.deepEqual(run.fs.log, [
		['write', `${WINDOWS}/a.ahk`, STRIPPED, 'utf8'],
		['write', `${WINDOWS}/d.ahk`, STRIPPED, 'utf8']
	]);
	assert.deepEqual(
		run.fs.reads.map((r) => r[1]),
		['utf8', 'utf8', 'utf8']
	);
	assert.deepEqual(run.out, ['✅ a.ahk cleaned', '✅ d.ahk cleaned']);
});

test('without an #InputLevel line the whole section body goes', () => {
	assert.equal(removed(`${PERSONAL}secret\n${LAYOUT}t\n`), `${PERSONAL}${LAYOUT}t\n`);
	// The directive must start its line, after at least one other line.
	assert.equal(removed(`${PERSONAL}a #InputLevel 1\n${LAYOUT}`), `${PERSONAL}${LAYOUT}`);
});

test('the #InputLevel line is kept whole, with the blank lines that follow', () => {
	const kept = 'x\ny\n#InputLevel 50 ; why\n\n';
	assert.equal(removed(`${PERSONAL}${kept}z\n${LAYOUT}`), `${PERSONAL}${kept}${LAYOUT}`);
});

/** Banner variants: the block must be recognised exactly as strictly as written. */
const MATCHING = {
	'longer bars': (t) => banner(t, '; =========  '),
	'three bars': (t) => `${BAR}\n${BAR}\n${BAR}\n; === ${t} ===\n${BAR}\n${BAR}\n${BAR}\n`,
	'longer title rule, spaced': (t) =>
		`${BAR}  \n\n${BAR}\n; ===== ${t} =====  \n\n${BAR}  \n\n${BAR}\n`
};
const REJECTED = {
	'one bar above': (t) => `${BAR}\n; === ${t} ===\n${BAR}\n${BAR}\n`,
	'one bar below': (t) => `${BAR}\n${BAR}\n; === ${t} ===\n${BAR}\nx\n`,
	'short bars above': (t) => `; ====\n; ====\n; === ${t} ===\n${BAR}\n${BAR}\n`,
	'short bars below': (t) => `${BAR}\n${BAR}\n; === ${t} ===\n; ====\n; ====\n`,
	'short title rule left': (t) => `${BAR}\n${BAR}\n; == ${t} ===\n${BAR}\n${BAR}\n`,
	'short title rule right': (t) => `${BAR}\n${BAR}\n; === ${t} ==\n${BAR}\n${BAR}\n`,
	'indented bars': (t) => `  ${BAR}\n  ${BAR}\n; === ${t} ===\n${BAR}\n${BAR}\n`,
	'indented lower bars': (t) => `${BAR}\n${BAR}\n; === ${t} ===\n ${BAR}\n ${BAR}\n`,
	'text after upper bar': (t) => `${BAR}x\n${BAR}x\n; === ${t} ===\n${BAR}\n${BAR}\n`,
	'text after title': (t) => `${BAR}\n${BAR}\n; === ${t} === x\n${BAR}\n${BAR}\n`,
	'text after lower bar': (t) => `${BAR}\n${BAR}\n; === ${t} ===\n${BAR}x\n${BAR}x\n`
};

for (const [title, other] of [
	['2/ PERSONAL SHORTCUTS', LAYOUT],
	['3/ LAYOUT MODIFICATION', PERSONAL]
]) {
	const build = (block) =>
		title.startsWith('2') ? `h\n${block}secret\n${other}t\n` : `h\n${other}secret\n${block}t\n`;
	const expected = (block) =>
		title.startsWith('2') ? `h\n${block}${other}t\n` : `h\n${other}${block}t\n`;
	test(`the « ${title} » banner variants are recognised`, () => {
		for (const [name, variant] of Object.entries(MATCHING))
			assert.equal(removed(build(variant(title))), expected(variant(title)), name);
	});
	test(`a damaged « ${title} » banner leaves the file alone`, () => {
		for (const [name, variant] of Object.entries(REJECTED))
			assert.equal(removed(build(variant(title))), null, name);
	});
}

/** A fixed local time, `offset` in minutes east of UTC. */
function clock(offset) {
	return class {
		getTimezoneOffset = () => -offset;
		getFullYear = () => 2026;
		getMonth = () => 0;
		getDate = () => 5;
		getHours = () => 7;
		getMinutes = () => 9;
	};
}

/** Runs the sync over an in-memory world. */
function sync(files, offset = 60) {
	const fs = fakeFs(files);
	const console_ = fakeConsole();
	const code = exitCode(() =>
		load('tools/dev/sync-private-ahk.js', {
			console: console_,
			globals: { Date: clock(offset) },
			fakes: {
				fs,
				path,
				module: {
					createRequire: (url) => (id) => {
						assert.match(url, /sync-private-ahk\.js$/);
						assert.equal(id, '../lib/identifiers.cjs');
						return { app: { ahk: 'Main.ahk' } };
					}
				}
			}
		})
	);
	return { fs, code, lines: console_.lines };
}

const DATE = '; Last modified on 2026-01-05 at 07:09 (UTC+01:00)';
const SYNCED = ['log', `✅ Synced private AHK → ${PUBLIC} (date line added)`];
const SKIPPED = ['log', 'ℹ️  No changes outside personal section — skipping sync and date update.'];

test('without a .local_ahk_path the sync is a no-op', () => {
	const run = sync({});
	assert.equal(run.code, 0);
	assert.deepEqual(run.lines, [
		['log', 'ℹ️  No .local_ahk_path found — skipping private AHK sync.']
	]);
	assert.deepEqual(run.fs.reads, []);
	assert.deepEqual(run.fs.log, []);
});

test('an empty or dangling private path fails', () => {
	const empty = sync({ [LOCAL]: '  \n' });
	assert.equal(empty.code, 1);
	assert.deepEqual(empty.lines, [['error', '❌ .local_ahk_path is empty.']]);
	const gone = sync({ [LOCAL]: ' /p/x.ahk \n' });
	assert.equal(gone.code, 1);
	assert.deepEqual(gone.lines, [['error', '❌ Private AHK file not found: /p/x.ahk']]);
});

test('a first sync writes the date, a BOM and LF only', () => {
	const run = sync({ [LOCAL]: '/p\n', '/p': '\uFEFFa\r\nb\rc\n' });
	assert.equal(run.code, -1);
	assert.deepEqual(run.fs.log, [['write', PUBLIC, `\uFEFF${DATE}\na\nb\nc\n`, 'utf8']]);
	assert.deepEqual(run.lines, [SYNCED]);
});

test('the date line carries the offset sign, hours and minutes', () => {
	for (const [offset, text] of [
		[0, 'UTC+00:00'],
		[-210, 'UTC-03:30'],
		[345, 'UTC+05:45']
	]) {
		const run = sync({ [LOCAL]: '/p', '/p': 'a' }, offset);
		assert.equal(
			run.fs.files.get(PUBLIC),
			`\uFEFF; Last modified on 2026-01-05 at 07:09 (${text})\na`
		);
	}
});

test('an existing date line is replaced, a lookalike is kept', () => {
	for (const old of ['; Created on x', '; Last modified on y']) {
		const run = sync({ [LOCAL]: '/p', '/p': `${old}\nbody\n` });
		assert.equal(run.fs.files.get(PUBLIC), `\uFEFF${DATE}\nbody\n`, old);
	}
	for (const first of ['x; Created on x', '; Created at x', '']) {
		const run = sync({ [LOCAL]: '/p', '/p': `${first}\nbody\n` });
		assert.equal(run.fs.files.get(PUBLIC), `\uFEFF${DATE}\n${first}\nbody\n`, first);
	}
});

test('a changed body replaces the public file', () => {
	const run = sync({ [LOCAL]: '/p', '/p': 'new\n', [PUBLIC]: '\uFEFF; Created on z\nold\n' });
	assert.equal(run.fs.files.get(PUBLIC), `\uFEFF${DATE}\nnew\n`);
	assert.deepEqual(run.lines, [SYNCED]);
});

test('an unchanged body writes nothing, whatever the dates, spaces and endings', () => {
	for (const [mine, theirs] of [
		['; Created on 1\nbody\n', '\uFEFF; Last modified on 2\nbody\n'],
		['body\n\n', '\uFEFFbody\n'],
		['  body', '\uFEFFbody'],
		['; Created on 1\nbody', '\uFEFFbody']
	]) {
		const run = sync({ [LOCAL]: '/p', '/p': mine, [PUBLIC]: theirs });
		assert.equal(run.code, 0, mine);
		assert.deepEqual(run.fs.log, [], mine);
		assert.deepEqual(run.lines, [SKIPPED]);
	}
});

test('a date line is ignored only as the first line', () => {
	for (const [mine, theirs] of [
		['a\n; Created on 1\nb', 'a\nb'],
		['x; Created on 1\nb', 'xb'],
		['; Created at 1\nb', 'b']
	]) {
		const run = sync({ [LOCAL]: '/p', '/p': mine, [PUBLIC]: theirs });
		assert.equal(run.code, -1, mine);
		assert.deepEqual(run.lines, [SYNCED]);
	}
});

test('an unchanged public file with CRLF or no BOM is repaired without a new date', () => {
	for (const theirs of ['; Created on 2\r\nbody\r\n', '; Created on 2\nbody\n']) {
		const run = sync({ [LOCAL]: '/p', '/p': 'body\n', [PUBLIC]: theirs });
		assert.equal(run.code, 0);
		assert.deepEqual(run.fs.log, [['write', PUBLIC, '\uFEFF; Created on 2\nbody\n', 'utf8']]);
		assert.deepEqual(run.lines, [
			['log', 'Normalized public AHK encoding without changing its date or source.'],
			SKIPPED
		]);
	}
});

test('personal shortcuts alone are no change', () => {
	const run = sync({ [LOCAL]: '/p', '/p': FULL, [PUBLIC]: `\uFEFF${STRIPPED}` });
	assert.equal(run.code, 0);
	assert.deepEqual(run.fs.log, []);
});

test('the comparison keeps everything outside the personal section', () => {
	for (const changed of [
		STRIPPED.replace('top', 'other'),
		STRIPPED.replace('tail', 'other'),
		STRIPPED.replace('; note', '; other'),
		STRIPPED.replace(KEPT, '')
	]) {
		const run = sync({ [LOCAL]: '/p', '/p': FULL, [PUBLIC]: `\uFEFF${changed}` });
		assert.equal(run.code, -1, changed);
	}
});

test('the comparison strips the section only when both banners are recognised', () => {
	const same = (two, three) =>
		sync({
			[LOCAL]: '/p',
			'/p': `h\n${two}${KEPT}s\n${three}`,
			[PUBLIC]: `h\n${two}${KEPT}${three}`
		}).code === 0;
	for (const [name, variant] of Object.entries(MATCHING)) {
		assert.ok(same(variant('2/ PERSONAL SHORTCUTS'), LAYOUT), name);
		assert.ok(same(PERSONAL, variant('3/ LAYOUT MODIFICATION')), name);
	}
	for (const [name, variant] of Object.entries(REJECTED)) {
		assert.ok(!same(variant('2/ PERSONAL SHORTCUTS'), LAYOUT), name);
		assert.ok(!same(PERSONAL, variant('3/ LAYOUT MODIFICATION')), name);
	}
});

const ROOTED = (...parts) => path.join(REPO, ...parts);
const OVERRIDE = ROOTED('apps', 'ergoptia', 'src', 'windows', '.local_ahk_path');

/** Loads the watcher and returns what it registered. */
function watch(files, { fail } = {}) {
	const fs = fakeFs(files);
	const runs = [];
	const watched = [];
	const timers = [];
	const cleared = [];
	const console_ = fakeConsole();
	const code = exitCode(() =>
		load('tools/dev/watch-ahk.js', {
			console: console_,
			process: fakeProcess({ execPath: '/n' }),
			globals: {
				setTimeout: (run, delay) => timers.push({ run, delay }),
				clearTimeout: (id) => cleared.push(id)
			},
			fakes: {
				fs: { ...fs, watchFile: (...args) => watched.push(args) },
				path,
				child_process: {
					execFileSync: (...call) => {
						runs.push(call);
						if (fail) throw new Error('x');
					}
				}
			}
		})
	);
	return { code, lines: console_.lines, runs, watched, timers, cleared };
}

test('the watcher refuses a missing override, an empty one or a dangling one', () => {
	const none = watch({});
	assert.equal(none.code, 1);
	assert.deepEqual(none.lines, [['error', '❌ No .local_ahk_path found — nothing to watch.']]);
	for (const [content, shown] of [
		[' \n', ''],
		['/gone\n', '/gone']
	]) {
		const run = watch({ [OVERRIDE]: content });
		assert.equal(run.code, 1);
		assert.deepEqual(run.lines, [['error', `❌ Private AHK file not found: ${shown}`]]);
		assert.equal(run.watched.length, 0);
	}
});

test('a save runs the sync then the removal, once, after 300 ms', () => {
	const run = watch({ [OVERRIDE]: '/p\n', '/p': '' });
	assert.deepEqual(run.lines, [
		['log', '👁  Watching: /p'],
		['log', '    Pipeline will run on every save.\n']
	]);
	assert.equal(run.watched.length, 1);
	const [file, options, listener] = run.watched[0];
	assert.equal(file, '/p');
	assert.deepEqual(options, { interval: 500 });
	listener({ mtimeMs: 1 }, { mtimeMs: 1 });
	assert.equal(run.timers.length, 0);
	listener({ mtimeMs: 2 }, { mtimeMs: 1 });
	listener({ mtimeMs: 3 }, { mtimeMs: 2 });
	assert.deepEqual(
		run.timers.map((t) => t.delay),
		[300, 300]
	);
	assert.deepEqual(run.cleared, [null, 1]);
	assert.equal(run.runs.length, 0);
	run.timers[1].run();
	const options_ = { cwd: REPO, stdio: 'inherit' };
	assert.deepEqual(run.runs, [
		['/n', [ROOTED('tools', 'dev', 'sync-private-ahk.js')], options_],
		['/n', [ROOTED('tools', 'dev', 'remove_ahk_personal_configuration.js')], options_]
	]);
	assert.deepEqual(run.lines.slice(2), [
		['log', '\n🔄 Change detected — running update pipeline…'],
		['log', '✅ Done.\n']
	]);
});

test('a failing step stops the pipeline and is reported', () => {
	const run = watch({ [OVERRIDE]: '/p', '/p': '' }, { fail: true });
	run.watched[0][2]({ mtimeMs: 2 }, { mtimeMs: 1 });
	run.timers[0].run();
	assert.equal(run.runs.length, 1);
	assert.deepEqual(run.lines.at(-1), ['error', '❌ Pipeline failed (see output above).\n']);
});

/** Loads the installer; `fails(command, args)` decides which calls throw. */
function install({ platform = 'linux', files, fails = () => false } = {}) {
	const fs = fakeFs(files || { [OVERRIDE]: '/p\n', '/p': '' });
	const calls = [];
	const console_ = fakeConsole();
	let error = null;
	let code = -1;
	try {
		code = exitCode(() =>
			load('tools/dev/install-ahk-watcher.js', {
				console: console_,
				fakes: {
					fs,
					path,
					os: { platform: () => platform },
					child_process: {
						execFileSync: (command, args, options) => {
							calls.push([command, args, options]);
							if (fails(command, args)) throw new Error('x');
						}
					}
				}
			})
		);
	} catch (caught) {
		error = caught;
	}
	return { calls, code, error, lines: console_.lines };
}

const PM2 = ROOTED('node_modules', '.bin', 'pm2');
const LOG = ROOTED('logs', 'ahk-watcher.log');
const START = [
	'start',
	ROOTED('tools', 'dev', 'watch-ahk.js'),
	'--name',
	'ergopti-ahk-watcher',
	'--interpreter',
	'node',
	'--cwd',
	REPO,
	'--output',
	LOG,
	'--error',
	LOG,
	'--time'
];
const DELETE = ['delete', 'ergopti-ahk-watcher'];
const DONE = [
	'\n✅ Watcher started as pm2 process "ergopti-ahk-watcher"',
	'   Watching: /p',
	'   Logs: logs/ahk-watcher.log',
	'\n   To survive reboots, run once in your terminal:',
	'     npx pm2 startup',
	'   Then execute the command it prints.'
];

test('the installer refuses a missing override, an empty one or a dangling one', () => {
	const none = install({ files: {} });
	assert.equal(none.code, 1);
	assert.deepEqual(none.lines, [['error', '❌ No .local_ahk_path found.']]);
	for (const [content, shown] of [
		[' ', ''],
		['/gone ', '/gone']
	]) {
		const run = install({ files: { [OVERRIDE]: content } });
		assert.equal(run.code, 1);
		assert.deepEqual(run.lines, [['error', `❌ Private AHK file not found: ${shown}`]]);
		assert.equal(run.calls.length, 0);
	}
});

test('the daemon is pinged, the watcher replaced and the list saved', () => {
	for (const [platform, binary] of [
		['linux', PM2],
		['win32', `${PM2}.cmd`]
	]) {
		const run = install({ platform });
		const shared = { cwd: REPO, stdio: 'inherit', shell: platform === 'win32' };
		assert.deepEqual(run.calls, [
			[binary, ['ping'], { ...shared, stdio: 'ignore' }],
			[binary, DELETE, shared],
			[binary, START, shared],
			[binary, ['save'], shared]
		]);
		assert.deepEqual(
			run.lines,
			DONE.map((l) => ['log', l])
		);
	}
});

const WARN = ['warn', '⚠️  pm2 local binary failed, trying fallbacks (npx.cmd / npx).'];

test('a broken local binary falls back to npx, silently for the ping only', () => {
	const run = install({ fails: (command) => command === PM2 });
	assert.deepEqual(run.calls.map((c) => [c[0], c[1][0], c[1][1]]).slice(0, 4), [
		[PM2, 'ping', undefined],
		['npx', 'pm2', 'ping'],
		[PM2, 'delete', 'ergopti-ahk-watcher'],
		['npx', 'pm2', 'delete']
	]);
	assert.deepEqual(run.calls[3][1], ['pm2', ...DELETE]);
	assert.equal(run.calls.length, 8);
	assert.deepEqual(run.lines.slice(0, 3), [WARN, WARN, WARN]);
	assert.equal(run.lines.length, 3 + DONE.length);
});

test('Windows tries npx.cmd before npx', () => {
	const run = install({
		platform: 'win32',
		fails: (command) => command !== 'npx'
	});
	assert.deepEqual(
		run.calls.slice(0, 3).map((c) => c[0]),
		[`${PM2}.cmd`, 'npx.cmd', 'npx']
	);
	assert.equal(run.error, null);
});

test('a ping or delete that no candidate can run is tolerated, a start is not', () => {
	const ping = install({ fails: (command, args) => args.includes('ping') });
	assert.equal(ping.error, null);
	assert.equal(ping.calls.length, 5);
	const all = install({ fails: () => true });
	assert.equal(all.error.message, 'pm2 invocation failed (all fallbacks exhausted)');
	assert.equal(all.calls.length, 6);
	assert.deepEqual(all.lines, [WARN, WARN]);
});

test('a change between the banners is seen even after an earlier #InputLevel', () => {
	const head = 'x\n#InputLevel 1\n';
	const file = (note) => `${head}${PERSONAL}; ${note}\n#InputLevel 2\n${LAYOUT}`;
	const run = sync({ [LOCAL]: '/p', '/p': file('new'), [PUBLIC]: `\uFEFF${file('old')}` });
	assert.equal(run.code, -1);
});

test('a long date line, trailing blank lines and an inner BOM are handled exactly', () => {
	const dated = sync({
		[LOCAL]: '/p',
		'/p': `; Created on 2026-01-01 at 10:00\n${STRIPPED}\n\n`,
		[PUBLIC]: `\uFEFF${STRIPPED}`
	});
	assert.equal(dated.code, 0);
	const inner = sync({ [LOCAL]: '/p', '/p': 'a\uFEFFb' });
	assert.equal(inner.fs.files.get(PUBLIC), `\uFEFF${DATE}\na\uFEFFb`);
});
