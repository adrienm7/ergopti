// tools/test/test-editor-mutation-layer-reader.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor File Reader Tests
 * DESCRIPTION:
 * Runs the package's layer_model.js in this realm on chosen inputs and checks
 * the layer-file reader (the format of
 * _shared/layouts/data/layer_actions.toml, "File format").
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Model, DATA, read, rootOf, refused } = require('./lib/editor-mutation-layer.cjs');
const { createSuite } = require('./lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layer editor file reader tests');

// ==============================
// ==============================
// ======= 1/ File reader =======
// ==============================
// ==============================

const BOM = '\uFEFF';

const PROBLEM = {
	control: /^line 1: control characters other than tab are not allowed$/,
	header: /^line 1: a table header names bare keys only, like \[layers\.nav\.all\]$/,
	pair: /^line 1: expected a table header or one key = value pair \(dotted keys are not part of the format\)$/,
	value:
		/^line 1: a value is a one-line string, true, false, a decimal integer or a decimal float$/,
	digits: /^line 1: an integer has at most 15 digits$/
};

test('the reader: blank lines, comments, CRLF, tabs and a byte order mark', () => {
	assert.deepEqual(rootOf(''), {});
	assert.deepEqual(rootOf(`${BOM}[_meta]\nschema_version = 1\n`), {
		_meta: { schema_version: 1 }
	});
	// Only a leading mark is one: a mark at the end of a comment changes nothing.
	assert.deepEqual(rootOf(`a = 1 #${BOM}`), { a: 1 });
	assert.deepEqual(rootOf('a = 1\r\nb = 2\r\n'), { a: 1, b: 2 });
	assert.deepEqual(rootOf('   \n\t\n  # note\n \t a = "x  y"  \t \n'), { a: 'x  y' });
	assert.deepEqual(rootOf('a\t \t=\t \t1'), { a: 1 });
	assert.deepEqual(rootOf('a=1'), { a: 1 });
});

test('the reader: a control character other than tab is refused, its line named', () => {
	for (const c of ['\u0000', '\u0008', '\u000B', '\u000C', '\r', '\u001F', '\u007F'])
		refused(`# a${c}b`, PROBLEM.control);
	for (const c of ['\t', ' ', '\u0080']) rootOf(`# a${c}b`);
	refused('a = 1\n\u0001', /^line 2: control characters/);
});

test('the reader: table headers', () => {
	assert.deepEqual(rootOf('[a]'), { a: {} });
	assert.deepEqual(rootOf('[ \t a \t . \t b \t ]  \t # a comment'), { a: { b: {} } });
	assert.deepEqual(rootOf('[aZ_-09.Cd-2]#c'), { 'aZ_-09': { 'Cd-2': {} } });
	assert.deepEqual(rootOf('[a]\nx = 1\n[b]\ny = 2'), { a: { x: 1 }, b: { y: 2 } });
	for (const text of [
		'[a] x',
		'[a b] [c]',
		'[[a]',
		'[[a]]',
		'["a"]',
		'[a.]',
		'[]',
		'[a b]',
		'[a]\u2028'
	])
		refused(text, PROBLEM.header);
});

test('the reader: a table defined twice, or over a value, is refused', () => {
	refused('[a]\n[a]', /^line 2: this table is defined twice$/);
	refused('[a.b]\n[a.b]', /^line 2: this table is defined twice$/);
	refused('[a]\n[a.b]\n[a]', /^line 3: this table is defined twice$/);
	refused('a = 1\n[a]', /^line 2: "a" is already a value, not a table$/);
	refused('a = 1\n[a.b]', /^line 2: "a" is already a value, not a table$/);
	refused('[x]\na = 1\n[x.a.b]', /^line 3: "a" is already a value, not a table$/);
	// A header's parent is not defined by it: it may be opened once, later.
	assert.deepEqual(rootOf('[a.b]\n[a]\nc = 1'), { a: { b: {}, c: 1 } });
	assert.deepEqual(rootOf('[a.b]\nx = 1\n[a.c]\ny = 2'), { a: { b: { x: 1 }, c: { y: 2 } } });
});

test('the reader: a key defined twice is refused, per table', () => {
	refused('a = 1\na = 2', /^line 2: "a" is defined twice$/);
	refused('a = 1\n"a" = 2', /^line 2: "a" is defined twice$/);
	refused("[t]\na = 1\n'a' = 2", /^line 3: "a" is defined twice$/);
	// A key cannot take the name of a table a header implied or opened.
	refused('[a.b.c]\n[a]\nb = 1', /^line 3: "b" is defined twice$/);
	refused('[a.b]\n[a]\nb = 1', /^line 3: "b" is defined twice$/);
	assert.deepEqual(rootOf('[a]\nk = 1\n[b]\nk = 2\n[b.c]\nk = 3'), {
		a: { k: 1 },
		b: { k: 2, c: { k: 3 } }
	});
});

test('the reader: one key = value per line, bare, basic or literal', () => {
	assert.deepEqual(rootOf('aZ_-9 = 1'), { 'aZ_-9': 1 });
	assert.deepEqual(rootOf('"a b" = 1\n\'c\\d\' = 2\n"e\\"f" = 3\n"" = 4'), {
		'a b': 1,
		'c\\d': 2,
		'e"f': 3,
		'': 4
	});
	for (const text of ['a b = 1', 'a.b = 1', '= 1', 'a', '"a = 1', 'a : 1', 'a = true\u2028'])
		refused(text, PROBLEM.pair);
	refused('"\\q" = 1', /^line 1: "\\q" is not a TOML escape$/);
});

test('the reader: strings and their escapes', () => {
	assert.equal(rootOf('a = "\\b\\t\\n\\f\\r\\"\\\\"').a, '\b\t\n\f\r"\\');
	assert.equal(rootOf('a = "x\\u0041y\\U0001F600z"').a, 'xAy\u{1F600}z');
	assert.equal(rootOf('a = "\\uD7FF\\uE000\\U0010FFFF\\u00e9\\u0001"').a.length, 6);
	assert.equal(rootOf('a = "\\uD7FF\\uE000\\U0010FFFF"').a, '\uD7FF\uE000\u{10FFFF}');
	assert.equal(rootOf('a = \'C:\\new "q"\'  # c').a, 'C:\\new "q"');
	assert.equal(rootOf('a = "#"#c').a, '#');
	assert.equal(rootOf('a = ""').a, '');
	assert.equal(rootOf('a = "x"  # a longer comment').a, 'x');
	assert.equal(rootOf("a = 'x'").a, 'x');
	refused('a = "y"x', PROBLEM.value);
	for (const [text, shown] of [
		['\\x', '\\x'],
		['\\x00000041', '\\x'],
		['\\u12', '\\u'],
		['\\u12G4', '\\u'],
		['\\uG123', '\\u'],
		['\\U1234', '\\U']
	]) {
		const parsed = read(`a = "${text}"`);
		assert.equal(parsed.problem, `line 1: "${shown}" is not a TOML escape`);
	}
	for (const escape of ['\\u0000', '\\uD800', '\\uDFFF', '\\uDABC', '\\U00110000'])
		assert.equal(
			read(`a = "${escape}"`).problem,
			`line 1: "${escape}" is not a character a layer file can hold`
		);
});

test('the reader: booleans, integers of at most 15 digits, floats', () => {
	const value = (text) => rootOf(`a = ${text}`).a;
	assert.equal(value('true'), true);
	assert.equal(value('false # no'), false);
	assert.equal(value('true#yes'), true);
	assert.equal(value('0'), 0);
	assert.equal(value('+42'), 42);
	assert.equal(value('-7  # minus'), -7);
	assert.equal(value('10'), 10);
	assert.equal(value('1_000_2#c'), 10002);
	assert.equal(value('123456789012345'), 123456789012345);
	// The sign and the separators are not digits.
	assert.equal(value('-123456789012345'), -123456789012345);
	assert.equal(value('+123_456_789_012_345'), 123456789012345);
	refused('a = 1234567890123456', PROBLEM.digits);
	refused('a = 1234567890123456 # too long', PROBLEM.digits);
	refused('a = -1_234_567_890_123_456', PROBLEM.digits);
	assert.equal(value('1.5'), 1.5);
	assert.equal(value('-10.25 # f'), -10.25);
	assert.equal(value('+0.0625#f'), 0.0625);
	assert.equal(value('1e3'), 1000);
	assert.equal(value('25E+2'), 2500);
	assert.equal(value('5e-1'), 0.5);
	assert.equal(value('1.25e12'), 1.25e12);
	assert.equal(value('1e10'), 1e10);
	for (const text of [
		'',
		'x"y"',
		'"y" x',
		"x'y'",
		"'y' x",
		'xtrue',
		'truex',
		'false 1',
		'x1',
		'1 x',
		'01',
		'1__0',
		'_1',
		'1_',
		'.5',
		'1.',
		'01.5',
		'x1.5',
		'1.5x',
		'1.5 x',
		'1e',
		'[1]',
		'"open'
	])
		refused(`a = ${text}`, PROBLEM.value);
});

test('a layer file read into the editor document', () => {
	const none = { layers: {} };
	assert.deepEqual(Model.readLayerFile(null, DATA), { doc: none, problem: null });
	assert.deepEqual(Model.readLayerFile(undefined, DATA), { doc: none, problem: null });
	assert.deepEqual(Model.readLayerFile('# nothing\n', DATA), { doc: none, problem: null });
	assert.deepEqual(Model.readLayerFile(12, DATA), {
		doc: none,
		problem: 'the file content is not text'
	});
	assert.deepEqual(Model.readLayerFile('a', DATA), {
		doc: none,
		problem: read('a').problem
	});
	const meta = '[_meta]\nschema_version = 1\n';
	assert.deepEqual(Model.readLayerFile(meta, DATA), { doc: none, problem: null });
	for (const text of [
		'[layers.nav.all]\n',
		'_meta = 1',
		'[_meta]\n',
		'[_meta]\nschema_version = 2',
		'[_meta]\nschema_version = "1"'
	])
		assert.deepEqual(Model.readLayerFile(text, DATA), {
			doc: none,
			problem: '[_meta].schema_version must be 1'
		});
	assert.deepEqual(Model.readLayerFile(`layers = 3\n${meta}`, DATA), {
		doc: none,
		problem: '"layers" must be a table'
	});
	assert.deepEqual(Model.readLayerFile(`${meta}[layers]\nnav = 1`, DATA), {
		doc: none,
		problem: 'layers.nav must be a table'
	});
	assert.deepEqual(Model.readLayerFile(`${meta}[layers.nav]\nall = "x"`, DATA), {
		doc: none,
		problem: 'layers.nav.all must be a table'
	});
	const full = `${meta}[layers.nav.all]\nKeyA = "arrow_up"\n[layers.nav.linux]\nKeyB = "none"\n[layers.num]\n`;
	assert.deepEqual(Model.readLayerFile(full, DATA), {
		doc: { layers: { nav: { all: { KeyA: 'arrow_up' }, linux: { KeyB: 'none' } }, num: {} } },
		problem: null
	});
});

run();
