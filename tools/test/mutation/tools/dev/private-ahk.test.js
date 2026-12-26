// tools/test/mutation/tools/dev/private-ahk.test.js

/**
 * ==============================================================================
 * MODULE: Private AHK Pipeline Tests
 * DESCRIPTION:
 * The private file sync and the personal section removal on an in-memory file
 * system: exact bytes written, messages and exit codes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, tool, exitCode, fakeFs, fakeConsole } from '../lib/load-source.js';

const WINDOWS = repoPaths.rel('ergoptia.windows');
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
	load(tool('dev', 'ahk/remove_ahk_personal_configuration.js'), {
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
		load(tool('dev', 'ahk/sync-private-ahk.js'), {
			console: console_,
			globals: { Date: clock(offset) },
			fakes: {
				fs,
				path,
				module: {
					createRequire: (url) => (id) => {
						assert.match(url, /sync-private-ahk\.js$/);
						assert.equal(id, '../../lib/product/identifiers.cjs');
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

test('a banner line that ends a code line delimits no personal section', () => {
	const half = `x := 1 ${BAR}\n${BAR}\n; === 2/ PERSONAL SHORTCUTS ===\n${BAR}\n${BAR}\n`;
	const content = (secret) => `${half}${KEPT}${secret}\n${LAYOUT}tail\n`;
	const run = sync({ [LOCAL]: '/p', '/p': content('mine'), [PUBLIC]: content('theirs') });
	assert.match(run.fs.files.get(PUBLIC), /mine/);
});

test('only the blank lines after #InputLevel stay outside the personal section', () => {
	const content = (secret) => `${PERSONAL}; note\n#InputLevel 2\n${secret}\n${LAYOUT}tail\n`;
	const run = sync({ [LOCAL]: '/p', '/p': content('a::b'), [PUBLIC]: content('c::d') });
	assert.deepEqual(run.lines.at(-1), SKIPPED);
});

test('a change in the blank lines after #InputLevel is synced', () => {
	const content = (blank) => `${PERSONAL}; note\n#InputLevel 2\n${blank}mine\n${LAYOUT}tail\n`;
	const run = sync({ [LOCAL]: '/p', '/p': content('\n'), [PUBLIC]: content('') });
	assert.notDeepEqual(run.lines.at(-1), SKIPPED);
});

test('the layout banner too must open its own line', () => {
	const half = `x := 1 ${BAR}\n${BAR}\n; === 3/ LAYOUT MODIFICATION ===\n${BAR}\n${BAR}\n`;
	const content = (secret) => `${PERSONAL}${KEPT}${secret}\n${half}tail\n`;
	const run = sync({ [LOCAL]: '/p', '/p': content('mine'), [PUBLIC]: content('theirs') });
	assert.match(run.fs.files.get(PUBLIC), /mine/);
});
