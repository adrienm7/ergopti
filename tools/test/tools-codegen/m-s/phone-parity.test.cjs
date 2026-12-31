// tools/test/tools-codegen/m-s/phone-parity.test.cjs

/**
 * ==============================================================================
 * MODULE: Phone Parity Table Codegen
 * DESCRIPTION:
 * Each refusal of codegen-phone-parity.cjs with its whole message, the table it
 * writes for a small set of rows, and its command line, on planted rules.
 *
 * ROOT CAUSE ENCODED:
 * The committed rules break no rule, so a check that accepted a cell without a
 * reason, an unknown key or a missing title left the committed table fresh.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { ROOT, load } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = 'settings/codegen-phone-parity.cjs';
const KEYBOARD = `${repoPaths.rel('ergoptia.android')}/planted/Keyboard.java`;
const RULES = repoPaths.abs('ergoptia.shared', 'settings/data/features/phone_parity.toml');
const TABLE = repoPaths.abs('ergoptia.docs', 'phone-parity-table.md');
const FILES = { [path.join(ROOT, KEYBOARD)]: 'class Keyboard {}' };
const SOURCES = { android: `${repoPaths.rel('ergoptia.android')}/planted` };

const row = (name, more = {}) => ({
	kind: 'feature',
	path: name,
	id: name,
	cells: { windows: { status: 'supported' } },
	...more
});
const cannot = () => ({ status: 'cannot', reason: 'No way.' });
const have = (evidence = 'android/Keyboard.java#class Keyboard') => ({ status: 'have', evidence });
const both = (android) => ({ android, ios: cannot() });

/** What the platform table gives, in place of the build of the whole repository. */
const platform = (more = {}) => ({
	build: () => ({ errors: [], table: [row('a')], locales: { en: {} }, ...more }),
	format: (text) => `${text}formatted\n`
});
const generator = (options = {}) => {
	const modules = { './codegen-platform-parity.cjs': platform(), ...options.modules };
	return load(SCRIPT, { files: FILES, ...options, modules });
};
const { exports: parity } = generator();
/** Values built inside the sandbox, as plain objects of this realm. */
const plain = (value) => JSON.parse(JSON.stringify(value));
const built = (rules, more = {}) =>
	plain(
		parity.build({
			rows: [row('a')],
			rules: { sources: SOURCES, rules, ...more.declared },
			...more
		})
	);
const errorsOf = (android) => built({ a: both(android) }).errors;

test('each broken cell is refused with its reason', () => {
	const at = 'rule a (android): ';
	const evidence = `${at}evidence must be « source/file#text » with a source of [sources]`;
	for (const [cell, error] of [
		[{ status: 'maybe' }, `${at}unknown status "maybe"`],
		[{ status: 'could' }, `${at}a could cell needs a reason`],
		[{ status: 'cannot', reason: ' ' }, `${at}a cannot cell needs a reason`],
		[{ ...have(), status: 'partial', reason: 1 }, `${at}a partial cell needs a reason`],
		[{ status: 'have' }, evidence],
		[have('android/Keyboard.java'), evidence],
		[have('nowhere/Keyboard.java#class'), evidence],
		[have('android/No.java#x'), `${at}evidence file ${SOURCES.android}/No.java does not exist`],
		[have('android/Keyboard.java#enum'), `${at}${KEYBOARD} does not spell "enum"`],
		[{ ...cannot(), evidence: 'x' }, `${at}a cannot cell takes no evidence`]
	])
		assert.deepEqual(errorsOf(cell), [error]);
	for (const cell of [have(), { ...have(), status: 'partial', reason: 'Less.' }, cannot()])
		assert.deepEqual(errorsOf(cell), []);
});

test('a rule holds the two phones and a note, and owns a cell', () => {
	assert.deepEqual(built({ a: { ...both(cannot()), note: 'why' } }).errors, []);
	assert.deepEqual(built({ a: { ...both(cannot()), windows: cannot() } }).errors, [
		'rule a: unknown key windows'
	]);
	assert.deepEqual(built({ a: both(cannot()), b: { ios: cannot() } }).errors, [
		'rule b: owns no iOS cell'
	]);
	const file = repoPaths.rel('ergoptia.shared', 'settings/data/features/phone_parity.toml');
	assert.deepEqual(built({ a: { ios: cannot() } }).errors, [
		`a: no rule of ${file} says what Android does`
	]);
});

test('one evidence file is read once', () => {
	const reads = [];
	const counted = {
		existsSync: () => true,
		readFileSync: (file) => (reads.push(file), 'class Keyboard {}')
	};
	const { exports: counting } = generator({ modules: { fs: counted } });
	const rules = { a: both(have()), b: both(have()) };
	const { errors } = counting.build({
		rows: [row('a'), row('b')],
		rules: { sources: SOURCES, rules }
	});
	assert.deepEqual(plain(errors), []);
	assert.deepEqual(reads, [path.join(ROOT, KEYBOARD)]);
});

const FEATURE = () => ({
	title: 'Slide',
	...Object.fromEntries(['ios', 'windows', 'macos', 'linux'].map((id) => [id, cannot()])),
	android: have()
});
const feature = (more) =>
	built(
		{ a: both(have()) },
		{ declared: { phone_features: { slide: { ...FEATURE(), ...more } } } }
	);

test('a phone feature has a title, an answer for every system and no other key', () => {
	const at = 'phone feature slide';
	for (const [more, errors] of [
		[{}, []],
		[{ note: 'why' }, []],
		[{ computer_path: 'a' }, []],
		[{ since: 2 }, [`${at}: unknown key since`]],
		[{ title: ' ' }, [`${at}: needs a title`]],
		[{ title: 5 }, [`${at}: needs a title`]],
		[{ title: undefined }, [`${at}: needs a title`]],
		[{ macos: undefined }, [`${at}: says nothing of macOS`]],
		[{ linux: { status: 'cannot' } }, [`${at} (linux): a cannot cell needs a reason`]],
		[{ computer_path: 'a', android: undefined }, [`${at}: says nothing of Android`]],
		[{ computer_path: 'a', android: cannot() }, [`${at}: Android is cannot here, have in rule a`]],
		[{ computer_path: 'b' }, [`${at}: computer_path b is no row of the platform parity table`]]
	])
		assert.deepEqual(feature(more).errors, errors, JSON.stringify(more));
	assert.equal(feature({}).features[0].id, 'slide');
	assert.equal(feature({}).features[0].title, 'Slide');
});

test('the rows and the names come from the platform table, which must hold', () => {
	const rules = { sources: SOURCES, rules: { a: both(cannot()) } };
	const en = { 'name.a': 'First' };
	const given = platform({ locales: { en } });
	const { exports: own } = generator({ modules: { './codegen-platform-parity.cjs': given } });
	assert.deepEqual(plain(own.build({ rules }).en), en);
	assert.deepEqual(plain(own.build({ rules }).table.map((one) => one.path)), ['a']);
	assert.deepEqual(plain(parity.build({ rows: [], rules: {}, en }).en), en);
	assert.deepEqual(plain(parity.build({ rows: [], rules: {} }).en), {});
	const broken = platform({ errors: ['one', 'two'] });
	const { exports: refused } = generator({ modules: { './codegen-platform-parity.cjs': broken } });
	assert.throws(() => refused.build({ rules }), {
		message: 'Platform parity rules broken:\n  - one\n  - two'
	});
});

test('only what a computer has is compared, and only the three kinds of rows', () => {
	const rows = [
		row('a'),
		row('a.menu', { kind: 'menu' }),
		row('a.none', { cells: { linux: { status: 'unavailable' } } }),
		row('a.one', { cells: { linux: { status: 'unavailable' }, macos: { status: 'supported' } } })
	];
	const { table } = parity.build({ rows, rules: { rules: { a: both(cannot()) } } });
	assert.deepEqual(plain(table.map((one) => one.path)), ['a', 'a.one']);
});

const PLANTED = `[sources]
android = "${SOURCES.android}"
[rules.a]
android = { status = "have", evidence = "android/Keyboard.java#class Keyboard" }
ios = { status = "could", reason = "One | two." }
[phone_features.slide]
title = "Slide | swipe"
android = { status = "partial", reason = "Less.", evidence = "android/Keyboard.java#class" }
ios = { status = "cannot", reason = "No." }
windows = { status = "cannot", reason = "No." }
macos = { status = "cannot", reason = "No." }
linux = { status = "could", reason = "Later." }
`;
const withRules = { files: { ...FILES, [RULES]: PLANTED } };

test('the table counts, links and explains each cell', () => {
	const names = {
		rows: undefined,
		table: [row('a', { label_key: 'k' })],
		locales: { en: { k: 'A | b' } }
	};
	const { exports: own } = generator({
		...withRules,
		modules: { './codegen-platform-parity.cjs': platform(names) }
	});
	const text = own.output();
	const link = path.posix.relative(
		path.posix.dirname(repoPaths.rel('ergoptia.docs', 'x')),
		KEYBOARD
	);
	for (const line of [
		'| Android | 1 | 0 | 0 | 0 |',
		'| iOS | 0 | 0 | 1 | 0 |',
		'## Features and settings (1)',
		'## Bindable actions (0)',
		'## Navigation layer entries (0)',
		`| \`a\` | A \\| b | ✓ [Keyboard.java](${link}) | ○ One \\| two. |`,
		'## Phone features on the computers (1)',
		'| Feature | Title | Android | iOS | Windows | macOS | Linux |',
		`| \`slide\` | Slide \\| swipe | ◐ [Keyboard.java](${link}) Less. | — No. | — No. | — No. | ○ Later. |`
	])
		assert.ok(text.split('\n').includes(line), `${line}\n\n${text}`);
	assert.ok(text.endsWith('\nformatted\n'), 'the platform table formats it');
});

test('the longest rule that names a phone owns its cell, and each status is counted', () => {
	const partial = { ...have(), status: 'partial', reason: 'Less.' };
	const rules = { a: both(have()), 'a.b': { android: partial }, 'a.b.c': { ios: have() } };
	const rows = [row('a'), row('a.b'), row('a.b.c'), row('a.bc')];
	for (const order of [Object.entries(rules), Object.entries(rules).reverse()]) {
		const declared = { sources: SOURCES, rules: Object.fromEntries(order) };
		const { table, errors, en } = parity.build({ rows, rules: declared });
		assert.deepEqual(plain(errors), []);
		const lines = parity.render(table, en).split('\n');
		assert.ok(lines.includes('| Android | 2 | 2 | 0 | 0 |'), lines.join('\n'));
		assert.ok(lines.includes('| iOS | 1 | 0 | 0 | 3 |'), lines.join('\n'));
	}
});

test('all that is no row or figure is the text of the committed table', () => {
	// The formatter aligns the committed columns, and the planted rows are others.
	const frame = (text) =>
		text
			.replace(/^\| (?:`.*|Android +\| +\d.*|iOS +\| +\d.*)\n/gm, '')
			.replace(/^(## .*) \(\d+\)$/gm, '$1')
			.replace(/-{2,}/g, '--')
			.replace(/ {2,}/g, ' ');
	const { table, en } = parity.build({ rows: [row('a')], rules: { rules: { a: both(cannot()) } } });
	assert.equal(frame(parity.render(table, en)), frame(fs.readFileSync(TABLE, 'utf8')));
});

test('a row without a label shows its id, or its path', () => {
	const phones = both(cannot());
	const shown = (more) => parity.render([row('a.path', { phones, ...more })], { k: 'Name' });
	assert.match(shown({ label_key: 'k' }), /\| `a\.path` \| Name \|/);
	assert.match(shown({ label_key: 'none', id: 'the id' }), /\| `a\.path` \| the id \|/);
	assert.match(shown({ id: undefined }), /\| `a\.path` \| a\.path \|/);
});

test('a link is written with slashes on every system', () => {
	const { exports: windows } = generator({ modules: { path: path.win32 } });
	const phones = both({ ...have(), file: 'apps\\one\\two.java' });
	const text = windows.render([row('a', { phones })], {});
	const [, link] = /\[two\.java\]\(([^)]+)\)/.exec(text);
	assert.match(link, /^(?:\.\.\/)+one\/two\.java$|^(?:\.\.\/)+apps\/one\/two\.java$/);
});

test('the command writes the table, and --check refuses a stale one', () => {
	const wrote = generator({ ...withRules, main: true });
	assert.deepEqual([...wrote.writes.keys()], [TABLE]);
	const fresh = wrote.writes.get(TABLE);
	assert.ok(fresh.endsWith('formatted\n'));
	const stale = { ...withRules.files, [TABLE]: `${fresh} ` };
	const checked = (files) => generator({ files, main: true, argv: ['--check'] });
	assert.throws(() => checked(stale), {
		message:
			`${repoPaths.rel('ergoptia.docs', 'phone-parity-table.md')} is stale; ` +
			`run node ${repoPaths.rel('tools.codegen', SCRIPT)}`
	});
	assert.throws(
		() => generator({ ...withRules, roots: [TABLE], main: true, argv: ['--check'] }),
		/is stale/,
		'no table at all'
	);
	assert.equal(checked({ ...stale, [TABLE]: fresh }).writes.size, 0);
	assert.equal(generator(withRules).writes.size, 0, 'a module that loads it writes nothing');
	const broken = PLANTED.replace('reason = "One | two."', 'reason = ""');
	assert.throws(() => generator({ files: { ...FILES, [RULES]: broken }, main: true }), {
		message: 'Phone parity rules broken:\n  - rule a (ios): a could cell needs a reason'
	});
	assert.ok(fs.existsSync(TABLE), 'the committed table is where the command writes');
});
