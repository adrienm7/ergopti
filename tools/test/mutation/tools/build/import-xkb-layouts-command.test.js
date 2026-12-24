// tools/test/mutation/tools/build/import-xkb-layouts-command.test.js

/**
 * ==============================================================================
 * MODULE: XKB Layout Import Tests
 * DESCRIPTION:
 * The import from the pinned files to the library: the pins, the keysym table,
 * the Compose trees, the layouts it re-encodes, and what the command writes or
 * checks. The files are the test's own, and a fake hash answers their pins.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { loadBuildTool, plain, tableFs } from './lib/load-build-tool.cjs';

const TOOL = 'import-xkb-layouts.cjs';
const DIR = path.join(path.sep, 'sources');
const LIBRARY = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json');
const FORMATS = repoPaths.abs('analyzer', 'src', 'common', 'layout_formats.js');
const MODEL = repoPaths.abs('analyzer', 'catalog', 'common', 'analysis_model.json');
const OPTIMOT_XKB = 'optimot/Optimot_Linux_ISO_18 [ISO].xkb';
const OPTIMOT_COMPOSE = 'optimot/Optimot_Linux_ISO_18.XCompose';
const PINS = {
	'symbols/de': '6a67c83d10e13651d15028d5b64ff55af48d486ff0cca6bc92dccdd70f647d65',
	'symbols/it': '260bcbb28179f3eff5d37bc8e031700b94bd6dbba217eae225f9e0ef5216444a',
	'symbols/level3': 'cdeddada22f8593f89cb8693d728dc02a24abef92d62cf0ce61c4f947b6d47d0',
	'symbols/level5': '8009418071d2bc55d0f5d38522fc9552a910af4e930945b261a7cdfc2ea7e750',
	'symbols/shift': 'f78597c70f29261bf49c2254e36e9d11718cc0c3665fb47bf0218d9761ed1605',
	'mine_2.39': '26fdffb463b375c01b9d128eb51cbc5a7eaaab82fd948d6604599ed6204f2641',
	'Compose.pre': 'cba1921a6b927218a9d4c2888454ec4970ce976842ba7a6a1dc018220bf55ac0',
	XCompose: '445facbeb1b88dbea735f87673332b62cc5ab432c5819963cf0972a9228378a9',
	'keysymdef.h': '4ba0724695c817a08b4ea3a79c5e8a52e0798cc8d5906281b10f89dc6225208d',
	'symbols/latin': '442253255e7aade71aab3caf325041cd2242d248ce856252e7eb364fef30b91b',
	[OPTIMOT_XKB]: 'a6a395fc7d2e18d5b4112816a99f54fcdd7ce5ef19d0f0151bc85c42d26d03ef',
	[OPTIMOT_COMPOSE]: 'e428fb9716e3f576842a143923f0191647505dd03e0059998e50ac625932b084'
};
const NEO = 'include "level3(both)+level5(both)"\nkey <AD02> { [ dead_x, a ] };\n';
const NEO_VARIANTS = ['neo', 'bone', 'bone_eszett_home', 'koy', 'adnw', 'noted'];
const NEO_IDS = ['neo2_new', 'bone', 'bone_eszett_home', 'koy', 'adnw', 'noted'];
const section = (name, body) => `xkb_symbols "${name}" {\n${body}\n};\n`;
const compose = (output) => `<dead_x> <a> : "${output}"\n`;

/** One text per source file: each neo variant types its own letter on Q. */
const SOURCES = {
	'symbols/de': NEO_VARIANTS.map((name, at) =>
		section(name, `${NEO}key <AD01> { [ ${'bcdefg'[at]} ] };`)
	).join(''),
	'symbols/it': section('basic', 'include "latin+level3(ralt)"\nkey <AD02> { [ dead_x ] };'),
	'symbols/level3':
		section('both', 'key <CAPS> { [ ISO_Level3_Shift ] };\nkey <BKSL> { [ ISO_Level3_Shift ] };') +
		section('ralt', 'key <RALT> { [ ISO_Level3_Shift ] };'),
	'symbols/level5': section(
		'both',
		'key <LSGT> { [ ISO_Level5_Shift ] };\nkey <RALT> { [ ISO_Level5_Shift ] };'
	),
	'symbols/shift': section('unused', ''),
	'mine_2.39': section('mine', `${NEO}key <AD01> { [ h ] };`),
	'Compose.pre': compose('libx11'),
	XCompose: compose('neo'),
	'keysymdef.h': 'abcdefghi'
		.split('')
		.map((letter) => `#define XK_${letter} 0x00${letter.charCodeAt(0).toString(16)}\n`)
		.join(''),
	'symbols/latin': section('basic', 'key <AD01> { [ a ] };'),
	[OPTIMOT_XKB]: section('optimot_iso_18', 'include "level3(ralt)"\nkey <AD02> { [ dead_x, a ] };'),
	[OPTIMOT_COMPOSE]: compose('optimot')
};
const FORMATS_SCRIPT = `
	const LAYOUT_FORMATS = {
		XKB_KEYS: { AD01: 'KeyQ', AD02: 'KeyW', BKSL: 'Backslash', LSGT: 'IntlBackslash' },
		ACCENTS: { acute: '\\u0301' },
		composeAccent: (...asked) => ({ ' ': JSON.stringify(asked) })
	};`;
const MODEL_JSON = {
	fingerings: {
		standard: {
			KeyQ: 'l5',
			KeyW: 'l4',
			CapsLock: 'l5',
			IntlBackslash: 'l5',
			Backslash: 'r5',
			AltRight: 'r1'
		}
	},
	modifier_keys: { altgr: 'AltRight' }
};

/**
 * The tool on fake sources, library and page files.
 * @param {object} [options]
 * @param {Object<string, string|undefined>} [options.sources] Source texts replaced, or removed.
 * @param {object} [options.library] The library.
 * @returns {{load: function(string[]=): object, table: object}} The loader and its files.
 */
function setup({ sources = {}, library = {} } = {}) {
	const texts = { ...SOURCES, ...sources };
	const files = {
		[LIBRARY]: JSON.stringify(library),
		[FORMATS]: FORMATS_SCRIPT,
		[MODEL]: JSON.stringify(MODEL_JSON)
	};
	const pinned = new Map();
	for (const [file, text] of Object.entries(texts)) {
		if (text === undefined) continue;
		files[path.join(DIR, file)] = text;
		pinned.set(text, PINS[file]);
	}
	const crypto = {
		createHash(algorithm) {
			assert.equal(algorithm, 'sha256');
			let hashed;
			return {
				update(bytes) {
					assert.ok(Buffer.isBuffer(bytes), 'the bytes of the file are hashed');
					hashed = bytes.toString();
					return this;
				},
				digest(form) {
					assert.equal(form, 'hex');
					return pinned.get(hashed);
				}
			};
		}
	};
	const table = tableFs(files);
	return { table, load: (argv) => loadBuildTool(TOOL, { fs: table, modules: { crypto }, argv }) };
}

/** The import context of fake sources. */
const contextOf = (sources) => setup({ sources }).load().exports.importContext(DIR);

// ==========================
// ======= 1/ Sources =======
// ==========================

test('every source file is read, at its pin', () => {
	const { texts } = contextOf();
	assert.deepEqual(Object.fromEntries(texts), SOURCES);
	assert.deepEqual([...texts.keys()], Object.keys(PINS));
});

test('a missing file or another content is refused', () => {
	for (const file of Object.keys(PINS))
		assert.throws(() => contextOf({ [file]: undefined }), {
			message: `import-xkb-layouts: ${path.join(DIR, file)} is missing`
		});
	const { load, table } = setup();
	table.files.set(path.join(DIR, 'symbols/it'), SOURCES.XCompose);
	assert.throws(() => load().exports.importContext(DIR), {
		message: `import-xkb-layouts: symbols/it is ${PINS.XCompose}, pinned ${PINS['symbols/it']}`
	});
});

test('the context holds the model and the readers of the page', () => {
	const ctx = contextOf();
	assert.deepEqual(ctx.model, MODEL_JSON);
	assert.deepEqual([...ctx.typing], Object.keys(MODEL_JSON.fingerings.standard));
	assert.deepEqual(plain(ctx.codes), {
		AD01: 'KeyQ',
		AD02: 'KeyW',
		BKSL: 'Backslash',
		LSGT: 'IntlBackslash'
	});
	assert.deepEqual(plain(ctx.accents), { acute: '\u0301' });
	assert.equal(ctx.alone('acute'), JSON.stringify([{ rows: {}, dead: {} }, 'acute', 'acute']));
});

test('an error of the page script names its file', () => {
	const { load, table } = setup();
	table.files.set(FORMATS, 'throw new Error(new Error().stack);');
	assert.throws(
		() => load().exports.importContext(DIR),
		(error) => error.message.includes(FORMATS)
	);
});

// ==========================
// ======= 2/ Keysyms =======
// ==========================

test('a keysym types its U+ comment, else the character of its value', () => {
	const { keysyms } = contextOf({
		'keysymdef.h': [
			'#define XK_BackSpace                     0xff08  /* Back space, back char */',
			'#define XK_leftarrow                     0x08fb  /* U+2190 LEFTWARDS ARROW */',
			'#define XK_aliasarrow 0x08fb /* deprecated alias for leftarrow */',
			'#define XK_tight 0x0ab0/*U+2191*/',
			'#define XK_paren 0x0ab1 /*(U+2192 RIGHTWARDS ARROW)*/',
			'#define XK_angle 0x0ab2 /*  <  U+2193 DOWNWARDS ARROW>*/',
			'#define XK_wide 0x0ab3    /*   U+1F600 */',
			'#define XK_six 0x0ab4 /* U+10FFFF */',
			'#define XK_short 0x0ab5 /* U+219 */',
			'#define XK_first 0x0ab6 /* U+0041 */',
			'#define XK_second 0x0ab6 /* U+0042 */',
			'#define XK_lower 0xabcd /* U+00ab */',
			'#define XK_control 0x0ab7 /* U+000A */',
			'#define XK_named 0x0041 /* U+0042 */',
			'#define XK_null 0x0042 /* U+0000 */',
			'#define XK_us 0x001f',
			'#define XK_space 0x0020',
			'#define XK_tilde 0x007e',
			'#define XK_del 0x007f',
			'#define XK_apc 0x009f',
			'#define XK_nobreakspace 0x00a0',
			'#define XK_ydiaeresis 0x00ff',
			'#define XK_after 0x0100',
			'#define XK_Unull 0x1000000',
			'#define XK_Uus 0x100001f',
			'#define XK_Uspace 0x1000020',
			'#define XK_Udel 0x100007f',
			'#define XK_Uschwa 0x1000259',
			'#define XK_Uother 0x1000258 /* U+0043 */',
			'#define XK_Ucomment 0x1000257 /* U+0000 */',
			'  #define XK_indented 0x0043',
			'// #define XK_commented 0x0043',
			'#define OTHER 0x0043',
			'#define XK_nothex 12'
		].join('\n')
	});
	assert.deepEqual(
		Array.from(keysyms, ([name, { value, char }]) => [name, value, char]),
		[
			['BackSpace', 0xff08, null],
			['leftarrow', 0x8fb, '\u2190'],
			['aliasarrow', 0x8fb, '\u2190'],
			['tight', 0xab0, '\u2191'],
			['paren', 0xab1, '\u2192'],
			['angle', 0xab2, '\u2193'],
			['wide', 0xab3, '\u{1f600}'],
			['six', 0xab4, '\u{10ffff}'],
			['short', 0xab5, null],
			['first', 0xab6, 'A'],
			['second', 0xab6, 'A'],
			['lower', 0xabcd, '\u00ab'],
			['control', 0xab7, null],
			['named', 0x41, 'B'],
			['null', 0x42, null],
			['us', 0x1f, null],
			['space', 0x20, ' '],
			['tilde', 0x7e, '~'],
			['del', 0x7f, null],
			['apc', 0x9f, null],
			['nobreakspace', 0xa0, '\u00a0'],
			['ydiaeresis', 0xff, 'ÿ'],
			['after', 0x100, null],
			['Unull', 0x1000000, null],
			['Uus', 0x100001f, null],
			['Uspace', 0x1000020, ' '],
			['Udel', 0x100007f, null],
			['Uschwa', 0x1000259, '\u0259'],
			['Uother', 0x1000258, 'C'],
			['Ucomment', 0x1000257, null]
		]
	);
});

// ==========================
// ======= 3/ Compose =======
// ==========================

/** A Compose tree without its Maps. */
const flat = (tree) =>
	Object.fromEntries(
		Array.from(tree, ([key, node]) => [key, node.next ? flat(node.next) : node.output])
	);

test('a Compose file goes over the libX11 table', () => {
	const ctx = contextOf({
		'Compose.pre': [
			'# <dead_a> <z> : "a comment"',
			'include "%L"',
			'<dead_a> <a> : "1" U0031 # one',
			'  <dead_a>   <b>  :  "2"',
			'\t<dead_a><c>:"3"',
			'<Multi_key> <a> : "not a dead key"',
			'<dead_a> <d> : "\\"\\\\"',
			'<dead_a> <e> : ""',
			'<dead_a> <f> : nothing',
			'<dead_a> <g> <h> : "4"',
			'<dead_a> <g> <i> : "5"',
			'<dead_a> <g> : "skipped: longer ones pass"',
			'<dead_b> : "6"'
		].join('\n'),
		XCompose: '<dead_a> <a> : "over"\n<dead_a> <b> <c> <d> : "longer"\n<dead_b> <a> : "after"'
	});
	const base = {
		a: '1',
		b: '2',
		c: '3',
		d: '"\\',
		e: '',
		g: { h: '4', i: '5' }
	};
	assert.deepEqual(flat(ctx.tree(null)), { dead_a: base, dead_b: '6' });
	assert.deepEqual(flat(ctx.tree('XCompose')), {
		dead_a: { ...base, a: 'over', b: { c: { d: 'longer' } } },
		dead_b: { a: 'after' }
	});
	assert.equal(ctx.tree('XCompose'), ctx.tree('XCompose'), 'a tree is read once');
	assert.notEqual(ctx.tree('XCompose'), ctx.tree(null));
});

test('an unknown escape in a Compose output is refused', () => {
	const ctx = contextOf({ 'Compose.pre': '<dead_a> <a> : "x\\n"' });
	assert.throws(() => ctx.tree(null), {
		message: 'import-xkb-layouts: unknown escape \\n in a Compose output'
	});
});

// ==========================
// ======= 4/ Command =======
// ==========================

const NEO_FIELDS = {
	levels: [
		{ id: 'base' },
		{ id: 'shift', shift: true },
		{ id: 'mod3', hold: ['mod3'] },
		{ id: 'shift_mod3', shift: true, hold: ['mod3'] },
		{ id: 'mod4', hold: ['mod4'] },
		{ id: 'shift_mod4', shift: true, hold: ['mod4'] },
		{ id: 'mod3_mod4', hold: ['mod3', 'mod4'] }
	],
	modifiers: {
		mod3: {
			label: 'Mod3',
			for_left_hand: ['Backslash', 'CapsLock'],
			for_right_hand: ['CapsLock', 'Backslash']
		},
		mod4: {
			label: 'Mod4',
			for_left_hand: ['AltRight', 'IntlBackslash'],
			for_right_hand: ['IntlBackslash', 'AltRight']
		}
	}
};
const row = (length, ...cells) => [...cells, ...Array(length - cells.length).fill(null)];
const DEAD = { dead: 'x' };

/** The library the fake sources give, its entries in another order than the tool's. */
const EXPECTED = {
	note: 'kept',
	layouts: [
		{ id: 'other', name: 'Not imported', rows: { KeyQ: ['z'] } },
		{
			id: 'qwerty_it',
			name: 'Name of qwerty_it',
			rows: { KeyQ: row(4, 'a'), KeyW: row(4, DEAD), Space: row(4, ' ', ' ') },
			dead_rules: { x: { a: 'libx11' } }
		},
		{
			id: 'optimot',
			name: 'Name of optimot',
			rows: { KeyW: row(4, DEAD, 'a') },
			dead_rules: { x: { a: 'optimot' } }
		},
		...[...NEO_IDS, 'mine'].map((id, at) => ({
			id,
			name: `Name of ${id}`,
			rows: { KeyW: row(7, DEAD, 'a'), KeyQ: row(7, 'bcdefgh'[at]) },
			...NEO_FIELDS,
			dead_rules: { x: { a: 'neo' } }
		}))
	]
};
const EXPECTED_TEXT = `${JSON.stringify(EXPECTED, null, '\t')}\n`;

test('the layouts re-encoded are the ones with an official XKB file', () => {
	const neo = (id, file, variant) => ({ id, file, variant, shape: 'neo', compose: 'XCompose' });
	assert.deepEqual(setup().load().exports.LAYOUTS, [
		...NEO_VARIANTS.map((variant, at) => neo(NEO_IDS[at], 'de', variant)),
		neo('mine', 'mine', 'mine'),
		{
			id: 'optimot',
			file: 'optimot',
			variant: 'optimot_iso_18',
			shape: 'altgr',
			compose: OPTIMOT_COMPOSE
		},
		{ id: 'qwerty_it', file: 'it', variant: 'basic', shape: 'national', compose: null }
	]);
});

test('loading the tool runs nothing', () => {
	const { load, table } = setup();
	const { logs, errors } = load();
	assert.deepEqual([logs, errors, table.writes], [[], [], []]);
});

test('the command needs the folder of the sources', () => {
	for (const argv of [[], ['--check']]) {
		const { load, table } = setup();
		assert.equal(
			load(argv).failure.message,
			'usage: node tools/build/import-xkb-layouts.cjs <folder of the sources> [--check]'
		);
		assert.deepEqual(table.writes, []);
	}
});

test('the command writes each entry again, its other fields kept', () => {
	const library = plain(EXPECTED);
	// An outdated entry: other rows, and a modifier its shape no longer states.
	library.layouts[1] = {
		id: 'qwerty_it',
		rows: {},
		levels: [],
		modifiers: {},
		dead_rules: {},
		name: 'Name of qwerty_it'
	};
	const { load, table } = setup({ library });
	const { failure, logs } = load([DIR]);
	assert.equal(failure, null);
	assert.deepEqual(table.writes, [LIBRARY]);
	assert.equal(table.files.get(LIBRARY), EXPECTED_TEXT);
	assert.deepEqual(logs, ['import-xkb-layouts — 9 layouts written (1 changed)']);
});

test('--check writes nothing and names the layouts that differ', () => {
	const same = setup({ library: EXPECTED });
	for (const argv of [
		['--check', DIR],
		[DIR, '--check']
	]) {
		const run = same.load(argv);
		assert.equal(run.failure, null);
		assert.deepEqual(run.logs, ['import-xkb-layouts — 9 layouts as their files']);
	}
	assert.deepEqual(same.table.writes, []);

	// One field of one layout each.
	const library = plain(EXPECTED);
	const of = (id) => library.layouts.find((entry) => entry.id === id);
	of('neo2_new').rows.KeyQ[0] = 'z';
	of('koy').levels[0].id = 'z';
	of('mine').modifiers.mod3.label = 'z';
	of('optimot').dead_rules.x.a = 'z';
	const different = setup({ library });
	const run = different.load([DIR, '--check']);
	assert.equal(
		run.failure.message,
		'import-xkb-layouts: the library differs from the files for neo2_new, koy, mine, optimot'
	);
	assert.deepEqual([run.logs, different.table.writes], [[], []]);
});

test('a layout the library does not have is refused', () => {
	const library = { layouts: EXPECTED.layouts.filter((entry) => entry.id !== 'koy') };
	const { load, table } = setup({ library });
	assert.equal(load([DIR]).failure.message, 'import-xkb-layouts: the library has no koy');
	assert.deepEqual(table.writes, []);
});
