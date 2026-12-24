// tools/test/test-editor-mutation-layer.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Model Behaviour Tests
 * DESCRIPTION:
 * Runs the package's layer_model.js in this realm and checks each rule of it on
 * chosen inputs: the layer-file reader (the format of
 * _shared/layouts/data/layer_actions.toml, "File format"), the writer, the
 * per-OS edits, what a binding means and where it exists, the words a key and a
 * binding show, and what a host sends.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');

const { LayerModel: Model, DATA } = loadEditorPackage();

const tests = [];
const test = (name, fn) => tests.push([name, fn]);

const BOM = '\uFEFF';
const OSES = ['windows', 'macos', 'linux'];

/** A translator that shows the key and every argument it was given. */
const t = (key, ...args) => (args.length ? `${key}(${JSON.stringify(args)})` : key);

const view = (os, legends, translate = t, data = DATA) => ({ os, data, t: translate, legends });

// ==============================
// ==============================
// ======= 1/ File reader =======
// ==============================
// ==============================

const read = (text) => Model.parseToml(text);
const rootOf = (text) => {
	const parsed = read(text);
	assert.equal(parsed.problem, null, `${JSON.stringify(text)} is inside the format`);
	return parsed.root;
};
const refused = (text, problem) => {
	const parsed = read(text);
	assert.equal(parsed.root, null, `${JSON.stringify(text)} has no root`);
	assert.match(String(parsed.problem), problem, `problem of ${JSON.stringify(text)}`);
};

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

// ==============================
// ==============================
// ======= 2/ File writer =======
// ==============================
// ==============================

// The shared fixture the three drivers read is the reference for the header.
const HEADER = fs
	.readFileSync(shared('tests', 'corpus', 'layer_editor', 'edited_layers.toml'), 'utf8')
	.split('\n[_meta]')[0];

const EMPTY_FILE = `${HEADER}\n[_meta]\nschema_version = 1\n`;

test('an empty document is the header and the schema version', () => {
	assert.ok(HEADER.startsWith('# layers.toml'), 'the fixture starts with its header');
	assert.equal(Model.serialize({ layers: {} }, DATA), EMPTY_FILE);
	assert.equal(Model.serialize({ layers: { nav: { all: {} } } }, DATA), EMPTY_FILE);
});

test('the written file: the edited layer first, sections and keys in order', () => {
	const doc = {
		layers: {
			beta: { all: { KeyA: 'none' } },
			zed: { all: { KeyA: 'none' } },
			nav: {
				zos: { KeyA: 'none' },
				linux: { KeyA: 'none' },
				beos: { KeyA: 'none' },
				macos: {},
				windows: { KeyA: 'none' },
				all: { Zzz: true, KeyB: 2, KeyQ: 'x', Aaa: false }
			},
			alpha: { all: { KeyA: 'none' } }
		}
	};
	const section = (name) => [`[layers.${name}]`, '"KeyA" = "none"', ''];
	assert.equal(
		Model.serialize(doc, DATA),
		`${EMPTY_FILE}\n` +
			[
				'[layers.nav.all]',
				// The registry's order (KeyQ before KeyB), then unknown codes sorted.
				'"KeyQ" = "x"',
				'"KeyB" = 2',
				'"Aaa" = false',
				'"Zzz" = true',
				'',
				...section('nav.windows'),
				...section('nav.linux'),
				...section('nav.beos'),
				...section('nav.zos'),
				...section('alpha.all'),
				...section('beta.all'),
				...section('zed.all')
			].join('\n')
	);
});

test('the written strings escape quotes, backslashes and control characters', () => {
	const value = 'a"b\\c\td\ne\u007f\u001f é';
	const text = Model.serialize({ layers: { nav: { all: { KeyA: value } } } }, DATA);
	assert.ok(text.endsWith('"KeyA" = "a\\"b\\\\c\\u0009d\\u000Ae\\u007F\\u001F é"\n'), text);
	assert.equal(Model.parseToml(text).root.layers.nav.all.KeyA, value);
});

test('a value the file cannot hold is refused', () => {
	for (const [value, shown] of [
		[null, 'null'],
		[Infinity, 'null'],
		[NaN, 'null'],
		[{ a: 1 }, '{"a":1}']
	])
		assert.throws(() => Model.serialize({ layers: { nav: { all: { KeyA: value } } } }, DATA), {
			message: `a layer file cannot hold ${shown}`
		});
});

// ========================
// ========================
// ======= 3/ Edits =======
// ========================
// ========================

test('what a key does on an OS is its OS entry, else the shared one', () => {
	const doc = {
		layers: {
			nav: { all: { KeyA: '1', KeyB: '2' }, linux: { KeyB: '3', KeyC: '4' }, macos: { KeyA: '5' } }
		}
	};
	assert.deepEqual(Model.effective(doc, 'nav', 'linux'), {
		KeyA: { value: '1', section: 'all' },
		KeyB: { value: '3', section: 'linux' },
		KeyC: { value: '4', section: 'linux' }
	});
	assert.deepEqual(Model.effective(doc, 'other', 'linux'), {});
	// A section that is no table binds nothing.
	assert.deepEqual(
		Model.effective({ layers: { nav: { all: 'ab', linux: ['c'] } } }, 'nav', 'linux'),
		{}
	);
});

test('binding a key writes the OS section and keeps every other binding', () => {
	const doc = { layers: {} };
	Model.setBinding(doc, 'nav', 'linux', 'KeyA', 'arrow_up');
	assert.deepEqual(doc.layers, { nav: { linux: { KeyA: 'arrow_up' } } });
	Model.setBinding(doc, 'nav', 'linux', 'KeyB', 'arrow_down');
	Model.setBinding(doc, 'nav', 'macos', 'KeyA', 'arrow_left');
	assert.deepEqual(doc.layers, {
		nav: { linux: { KeyA: 'arrow_up', KeyB: 'arrow_down' }, macos: { KeyA: 'arrow_left' } }
	});
});

test('binding the shared value again drops the OS override', () => {
	const doc = { layers: { nav: { all: { KeyA: 'x' }, linux: { KeyA: 'y', KeyB: 'z' } } } };
	Model.setBinding(doc, 'nav', 'linux', 'KeyA', 'x');
	assert.deepEqual(doc.layers, { nav: { all: { KeyA: 'x' }, linux: { KeyB: 'z' } } });
	// No section for this OS: nothing to drop, and none is created.
	Model.setBinding(doc, 'nav', 'macos', 'KeyA', 'x');
	assert.deepEqual(doc.layers, { nav: { all: { KeyA: 'x' }, linux: { KeyB: 'z' } } });
	// Another value than the shared one is an override.
	Model.setBinding(doc, 'nav', 'macos', 'KeyA', 'w');
	assert.deepEqual(doc.layers.nav.macos, { KeyA: 'w' });
	Model.setBinding(doc, 'nav', 'macos', 'KeyA', 'x');
	assert.deepEqual(doc.layers, { nav: { all: { KeyA: 'x' }, linux: { KeyB: 'z' } } });
});

test('making a key native moves a shared entry to the other OSes', () => {
	const doc = {
		layers: {
			nav: {
				all: { KeyA: 'shared', KeyK: 'keep' },
				windows: { KeyB: 'w' },
				linux: { KeyA: 'own' },
				macos: { KeyA: 'mac' }
			}
		}
	};
	Model.makeNative(doc, 'nav', 'linux', 'KeyA', OSES);
	assert.deepEqual(doc.layers, {
		nav: {
			all: { KeyK: 'keep' },
			windows: { KeyB: 'w', KeyA: 'shared' },
			macos: { KeyA: 'mac' }
		}
	});
});

test('making a key native creates the other sections and prunes empty ones', () => {
	const doc = { layers: { nav: { all: { KeyA: 'shared' } } } };
	Model.makeNative(doc, 'nav', 'linux', 'KeyA', OSES);
	assert.deepEqual(doc.layers, {
		nav: { windows: { KeyA: 'shared' }, macos: { KeyA: 'shared' } }
	});
	Model.makeNative(doc, 'nav', 'windows', 'KeyA', OSES);
	assert.deepEqual(doc.layers, { nav: { macos: { KeyA: 'shared' } } });
	Model.makeNative(doc, 'nav', 'macos', 'KeyA', OSES);
	assert.deepEqual(doc.layers, {});
	// An absent layer stays absent.
	Model.makeNative(doc, 'nav', 'macos', 'KeyA', OSES);
	assert.deepEqual(doc.layers, {});
	// A key with no shared entry only leaves its own OS section.
	const own = { layers: { nav: { all: { KeyB: 'b' }, linux: { KeyA: 'a' } } } };
	Model.makeNative(own, 'nav', 'linux', 'KeyA', OSES);
	assert.deepEqual(own.layers, { nav: { all: { KeyB: 'b' } } });
});

test('restoring copies the recommended layer, clearing removes the layer', () => {
	const recommended = { all: { KeyA: 'x' }, linux: {} };
	const doc = { layers: { nav: { macos: { KeyZ: 'z' } }, other: { all: { KeyB: 'b' } } } };
	Model.restoreRecommended(doc, 'nav', recommended);
	assert.deepEqual(doc.layers, { nav: { all: { KeyA: 'x' } }, other: { all: { KeyB: 'b' } } });
	Model.setBinding(doc, 'nav', 'linux', 'KeyA', 'y');
	doc.layers.nav.all.KeyA = 'changed';
	assert.deepEqual(recommended, { all: { KeyA: 'x' }, linux: {} });
	Model.restoreRecommended(doc, 'nav', {});
	assert.deepEqual(Object.keys(doc.layers), ['other']);
	// No recommended layer at all leaves every key native.
	Model.restoreRecommended(doc, 'nav', null);
	assert.deepEqual(Model.effective(doc, 'nav', 'linux'), {});
	Model.clearLayer(doc, 'other');
	assert.equal(Object.hasOwn(doc.layers, 'other'), false);
});

// ===================================
// ===================================
// ======= 4/ Meaning of a value =====
// ===================================
// ===================================

test('the registry entry of a code, indexed once per data object', () => {
	let reads = 0;
	const keys = [{ code: 'KeyA', kind: 'key' }];
	const data = {
		get keys() {
			reads += 1;
			return keys;
		}
	};
	assert.equal(Model.keyEntry('KeyA', data), keys[0]);
	assert.equal(Model.keyEntry('KeyB', data), undefined);
	assert.equal(Model.keyEntry('KeyA', data), keys[0]);
	assert.equal(reads, 1);
});

test('the binding forms', () => {
	const parse = (value) => Model.parseBinding(value, DATA);
	const invalid = (value, problem) =>
		assert.deepEqual(parse(value), { type: 'invalid', problem }, String(value));
	invalid(3, 'a binding must be a string');
	invalid('nope', '"nope" is not a layer action');
	invalid('toString', '"toString" is not a layer action');
	invalid(':x', '":" is not a binding form');
	invalid('mouse:x', '"mouse:" is not a binding form');
	assert.deepEqual(parse('arrow_up'), { type: 'action', id: 'arrow_up' });
	for (const [text, count] of [
		['1', 1],
		['99', 99],
		['42', 42]
	])
		assert.deepEqual(parse(`repeat_count:${text}`), { type: 'repeat_count', count });
	for (const text of ['0', '100', '', 'x5', '5x', ' 5', '+5', '1e1', '5.0'])
		invalid(`repeat_count:${text}`, 'repeat_count takes an integer from 1 to 99');
	assert.deepEqual(parse('keystroke:KeyZ'), {
		type: 'keystroke',
		chords: [{ mods: [], key: 'KeyZ' }]
	});
	assert.deepEqual(parse('keystroke:primary+shift+KeyZ,fn+F2'), {
		type: 'keystroke',
		chords: [
			{ mods: ['primary', 'shift'], key: 'KeyZ' },
			{ mods: ['fn'], key: 'F2' }
		]
	});
	invalid('keystroke:', '"" is not a keyboard key');
	invalid('keystroke:KeyZ,', '"" is not a keyboard key');
	invalid('keystroke:ctrl+Nope', '"Nope" is not a keyboard key');
	invalid('keystroke:MouseLeft', '"MouseLeft" is not a keyboard key');
	invalid('keystroke:hyper+KeyZ', 'unknown modifier "hyper"');
	invalid('keystroke:ctrl+ctrl+KeyZ', 'modifier "ctrl" named twice');
});

test('a binding exists on the OSes the data says', () => {
	const data = {
		actions: { only: { platforms: ['macos'], reason_key: 'r.action' } },
		repeat_count: { min: 1, max: 9, platforms: ['linux'], reason_key: 'r.count' },
		modifier_order: ['ctrl', 'fn'],
		primary_modifier: { windows: 'ctrl', macos: 'fn', linux: 'fn' },
		modifiers: {
			ctrl: { platforms: OSES, reason_key: null },
			fn: { platforms: ['macos'], reason_key: 'r.fn' }
		},
		keys: [{ code: 'KeyA', kind: 'key' }]
	};
	const on = (value, os) => Model.bindingAvailability(value, os, data);
	const yes = { ok: true, reason_key: null };
	const no = (reason_key) => ({ ok: false, reason_key });
	assert.deepEqual(on('gone', 'macos'), no(null));
	assert.deepEqual(on('only', 'macos'), yes);
	assert.deepEqual(on('only', 'linux'), no('r.action'));
	assert.deepEqual(on('repeat_count:2', 'linux'), yes);
	assert.deepEqual(on('repeat_count:2', 'macos'), no('r.count'));
	assert.deepEqual(on('keystroke:ctrl+KeyA', 'linux'), yes);
	assert.deepEqual(on('keystroke:fn+KeyA', 'macos'), yes);
	assert.deepEqual(on('keystroke:fn+KeyA', 'linux'), no('r.fn'));
	assert.deepEqual(on('keystroke:KeyA,ctrl+fn+KeyA', 'windows'), no('r.fn'));
	// `primary` is the OS's own main modifier.
	assert.deepEqual(on('keystroke:primary+KeyA', 'windows'), yes);
	assert.deepEqual(on('keystroke:primary+KeyA', 'linux'), no('r.fn'));
});

test('a physical input is a layer key where its kind is taken', () => {
	const data = {
		keys: [
			{ code: 'KeyA', kind: 'key' },
			{ code: 'Wheel', kind: 'wheel' }
		],
		source_kinds: {
			key: { platforms: OSES, reason_key: null },
			wheel: { platforms: ['linux'], reason_key: 'r.wheel' }
		}
	};
	const on = (code, os) => Model.inputAvailability(code, os, data);
	assert.deepEqual(on('Nope', 'linux'), { ok: false, reason_key: null });
	assert.deepEqual(on('KeyA', 'macos'), { ok: true, reason_key: null });
	assert.deepEqual(on('Wheel', 'linux'), { ok: true, reason_key: null });
	assert.deepEqual(on('Wheel', 'macos'), { ok: false, reason_key: 'r.wheel' });
});

// =========================
// =========================
// ======= 5/ Words ========
// =========================
// =========================

// The locale key of every named key (layer_editor.key.<name>).
const NAMED = {
	Escape: 'escape',
	Backspace: 'backspace',
	Tab: 'tab',
	CapsLock: 'caps_lock',
	Enter: 'enter',
	ShiftLeft: 'shift',
	ShiftRight: 'shift',
	ControlLeft: 'ctrl',
	ControlRight: 'ctrl',
	AltLeft: 'alt',
	AltRight: 'alt_gr',
	Space: 'space',
	ContextMenu: 'menu',
	Insert: 'insert',
	Delete: 'delete',
	Home: 'home',
	End: 'end',
	PageUp: 'page_up',
	PageDown: 'page_down',
	NumLock: 'num_lock',
	NumpadEnter: 'enter',
	NonConvert: 'non_convert',
	Convert: 'convert',
	KanaMode: 'kana_mode'
};

const SYMBOLS = {
	ArrowUp: '↑',
	ArrowDown: '↓',
	ArrowLeft: '←',
	ArrowRight: '→',
	NumpadDivide: '/',
	NumpadMultiply: '*',
	NumpadSubtract: '-',
	NumpadAdd: '+',
	NumpadDecimal: '.'
};

const MARKS = {
	windows: { MetaLeft: 'Win', MetaRight: 'Win' },
	macos: {
		ControlLeft: '⌃',
		ControlRight: '⌃',
		AltLeft: '⌥',
		AltRight: '⌥',
		MetaLeft: '⌘',
		MetaRight: '⌘'
	},
	linux: { MetaLeft: 'Super', MetaRight: 'Super' }
};

test('a named key reads as its OS mark, else its translated name or symbol', () => {
	for (const os of [...OSES, 'other']) {
		const marks = MARKS[os] || {};
		for (const [code, name] of Object.entries(NAMED))
			assert.equal(
				Model.keyLegend(code, view(os, {})),
				marks[code] || `layer_editor.key.${name}`,
				`${code} on ${os}`
			);
		for (const [code, mark] of Object.entries(marks))
			assert.equal(Model.keyLegend(code, view(os, {})), mark, `${code} on ${os}`);
		for (const [code, symbol] of Object.entries(SYMBOLS))
			assert.equal(Model.keyLegend(code, view(os, {})), symbol, `${code} on ${os}`);
	}
});

test('a character key reads as the host says, else its name or its code', () => {
	const legends = { KeyA: 'q', KeyB: '', KeyC: 7, Convert: '変', ArrowUp: 'nope' };
	const legend = (code, given = legends) => Model.keyLegend(code, view('linux', given));
	assert.equal(legend('KeyA'), 'q');
	assert.equal(legend('KeyB'), 'KeyB');
	assert.equal(legend('KeyC'), 'KeyC');
	assert.equal(legend('KeyD'), 'KeyD');
	assert.equal(legend('KeyA', null), 'KeyA');
	assert.equal(legend('Convert'), '変');
	assert.equal(legend('Convert', {}), 'layer_editor.key.convert');
	// A host legend is only for the keys that type a character.
	assert.equal(legend('ArrowUp'), '↑');
});

test('a key the data marks as typing a character never reads as a fixed symbol', () => {
	// A numpad's decimal key types a comma or a point by layout.
	const data = { keys: [{ code: 'NumpadDecimal', character: true }] };
	assert.equal(Model.keyLegend('NumpadDecimal', view('linux', {}, t, data)), 'NumpadDecimal');
});

test('numpad digits, function keys and unknown codes', () => {
	const legend = (code) => Model.keyLegend(code, view('linux', {}));
	assert.equal(legend('Numpad0'), '0');
	assert.equal(legend('Numpad7'), '7');
	assert.equal(legend('F5'), 'F5');
	for (const code of ['Numpad12', 'xNumpad7', 'Numpad7x', 'Mystery'])
		assert.equal(legend(code), code);
});

test('the volume keys read by the sign and words of their action', () => {
	const soft = (key) => (key.startsWith('layer_short.') ? `vo\u00adlu\u00ad${key}` : `x ${key}`);
	for (const [code, action] of [
		['AudioVolumeMute', 'mute'],
		['AudioVolumeDown', 'vol_down'],
		['AudioVolumeUp', 'vol_up']
	]) {
		assert.equal(Model.keyLegend(code, view('linux', {}, soft)), `volulayer_short.${action}`);
		assert.equal(Model.keySign(code, view('linux', {}, soft)), DATA.actions[action].sign);
	}
	assert.equal(Model.keySign('KeyA', view('linux', {})), '');
});

test('a modifier is written as the OS writes it', () => {
	const name = (mod, os) => Model.modifierName(mod, view(os, {}));
	const names = (os) => ['ctrl', 'alt', 'shift', 'meta', 'fn'].map((mod) => name(mod, os));
	assert.deepEqual(names('macos'), ['⌃', '⌥', '⇧', '⌘', 'fn']);
	assert.deepEqual(names('windows'), [
		'layer_editor.key.ctrl',
		'layer_editor.key.alt',
		'layer_editor.key.shift',
		'Win',
		'Fn'
	]);
	assert.deepEqual(names('linux'), [
		'layer_editor.key.ctrl',
		'layer_editor.key.alt',
		'layer_editor.key.shift',
		'Super',
		'Fn'
	]);
});

test('shortcuts in the order and joint of the OS', () => {
	const chords = Model.parseBinding('keystroke:shift+primary+ctrl+KeyZ,meta+alt+Home', DATA).chords;
	const legends = { KeyZ: 'W' };
	assert.equal(
		Model.chordText(chords, view('windows', legends)),
		'layer_editor.key.ctrl+layer_editor.key.shift+W, layer_editor.key.alt+Win+layer_editor.key.home'
	);
	assert.equal(
		Model.chordText(chords, view('linux', legends)),
		'layer_editor.key.ctrl+layer_editor.key.shift+W, layer_editor.key.alt+Super+layer_editor.key.home'
	);
	assert.equal(Model.chordText(chords, view('macos', legends)), '⌃⇧⌘W, ⌥⌘layer_editor.key.home');
});

test('a binding in words', () => {
	const describe = (value) => Model.describeBinding(value, view('macos', { KeyZ: 'w' }));
	assert.equal(describe(undefined), 'layer_editor.value.native');
	assert.equal(describe(3), 'layer_editor.value.invalid(["3"])');
	assert.equal(describe('gone'), 'layer_editor.value.invalid(["gone"])');
	assert.equal(describe('mute'), DATA.actions.mute.label_key);
	assert.equal(describe('repeat_count:4'), 'layer_editor.value.repeat_count([4])');
	assert.equal(describe('keystroke:meta+KeyZ'), 'layer_editor.value.keystroke(["⌘w"])');
});

test('a label splits into its leading icon and its words', () => {
	const split = (label, icon, text) =>
		assert.deepEqual(Model.splitCaption(label), { icon, text }, JSON.stringify(label));
	split('', '', '');
	split('   ', '', '');
	split('  ⬚  ⤒  Select to start  ', '⬚ ⤒', 'Select to start');
	split('↞ Previous word', '↞', 'Previous word');
	split('⬚ ⤒', '⬚ ⤒', '');
	split('W ← Close', 'W ←', 'Close');
	split('a word', '', 'a word');
	split('A', '', 'A');
	split('Go → there', '', 'Go → there');
	split('é → x', 'é →', 'x');
	split(12, '12', '');
});

/** A translator over a small catalogue: captions start with an icon. */
const catalogue = (key, ...args) => {
	const texts = {
		'layer_editor.caption.repeat_count': () => `⟳ ×${JSON.stringify(args[0])}`,
		'layer_editor.caption.keystroke': () => `⌨ Send ${args[0]}`
	};
	return texts[key] ? texts[key]() : `◆ words of ${key}`;
};

test('what a drawn key shows of its binding', () => {
	const caption = (value) => Model.bindingCaption(value, view('macos', { KeyZ: 'w' }, catalogue));
	assert.equal(caption(undefined), null);
	assert.deepEqual(caption('repeat_count:4'), { icon: '⟳ ×4', text: '' });
	assert.deepEqual(caption('keystroke:meta+KeyZ'), { icon: '⌨', text: 'Send ⌘w' });
	assert.deepEqual(caption('mute'), { icon: '◆', text: `words of ${DATA.actions.mute.label_key}` });
	assert.deepEqual(caption('gone'), { icon: '◆', text: 'words of layer_editor.value.invalid' });
});

test('the sign, short words and name of an action id', () => {
	const data = {
		actions: {
			signed: { label_key: 'l.signed', short_key: 's.signed', sign: '♪' },
			plain: { label_key: 'l.plain', short_key: 's.plain' }
		}
	};
	const words = (key, args) => {
		if (key === 'l.signed') return '🔇 Mute';
		if (key === 'l.plain') return '⬚ ⤒ ↑ Select all';
		if (key === 'layer_editor.caption.repeat_count') return `⟳ × ${args[1]} times`;
		if (key === 'layer_editor.value.repeat_count') return `Repeat ${args[1]}`;
		return `short ${key}`;
	};
	const caption = (id) => Model.actionCaption(id, data, words);
	assert.deepEqual(caption('signed'), { sign: '♪', words: 'short s.signed', name: '🔇 Mute' });
	assert.deepEqual(caption('plain'), {
		sign: '⬚⤒↑',
		words: 'short s.plain',
		name: '⬚ ⤒ ↑ Select all'
	});
	assert.deepEqual(caption('repeat_count_12'), { sign: '⟳×12', words: 'times', name: 'Repeat 12' });
	for (const id of ['gone', 'xrepeat_count_2', 'repeat_count_2x'])
		assert.deepEqual(caption(id), { sign: '', words: id, name: id });
});

test('the picker lists each group, then its actions and why one is missing', () => {
	const data = {
		groups: [
			{ id: 'g1', label_key: 'g.one', actions: ['a', 'b'] },
			{ id: 'g2', label_key: 'g.two', actions: [] }
		],
		actions: {
			a: { label_key: 'l.a', platforms: ['linux'], reason_key: 'r.a' },
			b: { label_key: 'l.b', platforms: ['macos'], reason_key: 'r.b' }
		}
	};
	const tr = (key) => `[${key}]`;
	assert.deepEqual(Model.pickerItems(data, 'linux', tr), [
		{ type: 'heading', level: 1, id: 'g1', text: '[g.one]' },
		{ type: 'action', id: 'a', label: '[l.a]', available: true, reason: null },
		{ type: 'action', id: 'b', label: '[l.b]', available: false, reason: '[r.b]' },
		{ type: 'heading', level: 1, id: 'g2', text: '[g.two]' }
	]);
});

// ===================================
// ===================================
// ======= 6/ What the host sent =====
// ===================================
// ===================================

test('the legends a host sends', () => {
	const data = {
		keys: [
			{ code: 'KeyA', character: true },
			{ code: 'Enter' },
			{ code: 'KeyB', character: true },
			{ code: 'KeyC', character: true },
			{ code: 'KeyD', character: true }
		]
	};
	const host = (legends) => Model.readLegends(legends, data);
	const nothing = { source: null, keys: {}, missing: ['KeyA', 'KeyB', 'KeyC', 'KeyD'] };
	for (const legends of [undefined, null, 'text', [], {}, { keys: [] }, { keys: null }])
		assert.deepEqual(host(legends), nothing, JSON.stringify(legends));
	assert.deepEqual(
		host({ source: 'os', keys: { KeyA: 'q', Enter: 'x', KeyB: '', KeyC: 3, KeyZ: 'z' } }),
		{ source: 'os', keys: { KeyA: 'q' }, missing: ['KeyB', 'KeyC', 'KeyD'] }
	);
	assert.equal(host({ source: 'emulation' }).source, 'emulation');
	assert.equal(host({ source: 'guess' }).source, null);
	// A list is no legend map, whatever it carries.
	const list = Object.assign([], { source: 'os', keys: { KeyA: 'q' } });
	assert.deepEqual(host(list), nothing);
	assert.deepEqual(host({ keys: Object.assign([], { KeyA: 'q' }) }), nothing);
});

test('the layer keys a host sends are registry codes only', () => {
	assert.deepEqual(Model.readLayerKeys(['CapsLock', 'Nope', 4, null, 'AltRight'], DATA), [
		'CapsLock',
		'AltRight'
	]);
	assert.deepEqual(Model.readLayerKeys('CapsLock', DATA), []);
	assert.deepEqual(Model.readLayerKeys(undefined, DATA), []);
});

// =========================
// =========================
// ======= 7/ Runner =======
// =========================
// =========================

for (const [name, fn] of tests) {
	try {
		fn();
	} catch (error) {
		console.error(`not ok - ${name}`);
		throw error;
	}
}
console.log(`ok - ${tests.length} layer editor model behaviour tests`);
