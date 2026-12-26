// packages/layout/generator/tests/common/unit/lib/klc-writer-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Windows Keyboard Layout Source Fixtures
 * DESCRIPTION:
 * Runs generate() of windows-keyboard-layout.cjs on a few keys and reads the
 * sources it writes: C array initializers by table name, KLC sections by header.
 *
 * FEATURES & RATIONALE:
 * 1. A test states its keys (as klc-model-fixtures.cjs) and the parts of the
 *    context it is about; the metadata, the DLL spec and a two-key name
 *    registry are given here.
 * 2. The readers know C and KLC, not the generator: a table that is missing or
 *    written twice fails the test instead of reading as empty.
 * 3. MINIMAL and FULL are the two layouts whose whole files are compared.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { generate } = require('../../../../src/common/windows-keyboard-layout.cjs');
const { layoutFixture } = require('./klc-model-fixtures.cjs');

const META = {
	name: 'Fixture',
	version: '1.2.3',
	author: 'Ada Lovelace',
	licence: 'MIT',
	keycode_convention: 'iso'
};

const SPEC = {
	dll_name: 'kbdtest',
	language_id: '040C',
	locale_name: 'fr-FR',
	language_name: 'French (France)',
	layout_text: 'Test layout',
	layout_description: 'Test keyboard layout'
};

const SOURCE_REL = 'layouts/fixture.keylayout';

/** A registry record of a key whose name Windows shows. */
const named = (ahk) => ({ kind: 'key', ahk, ahk_send: 'Name' });

const PHYSICAL_KEYS = { keys: { Escape: named('SC001'), ArrowUp: named('SC148') } };

/** A banner names its generator by its path, whose folder is the repository's business. */
const bannerFile = (text) => text.replace(/\S+\/(codegen-windows-keyboard-layout\.cjs)/g, '$1');

/**
 * Everything generate() returns for a few keys, each banner naming the
 * generator's file without its folder.
 * @param {object} rows - Code -> layer -> cell, as layoutFixture.
 * @param {object} [parts]
 * @param {object} [parts.layout] - layoutFixture's options.
 * @param {object} [parts.meta] - Fields that replace META's.
 * @param {object} [parts.spec] - Fields that replace SPEC's.
 * @param {object} [parts.context] - Further context (physicalKeys, modifierBits, shortcutKeys).
 * @returns {{model: object, files: Map<string, string>, klc: string}}
 */
function sources(rows, { layout, meta, spec, context } = {}) {
	const { canonical, keycodes } = layoutFixture(rows, layout);
	const generated = generate(canonical, {
		meta: { ...META, ...meta },
		spec: { ...SPEC, ...spec },
		keycodes,
		physicalKeys: PHYSICAL_KEYS,
		sourceRel: SOURCE_REL,
		...context
	});
	const files = [...generated.files].map(([name, text]) => [name, bannerFile(text)]);
	return { ...generated, files: new Map(files), klc: bannerFile(generated.klc) };
}

/** The C source of a few keys. */
const cSource = (rows, parts) => sources(rows, parts).files.get('kbdtest.c');

/**
 * One table of a C source.
 * @param {string} text - C source.
 * @param {string} name - Array name.
 * @returns {{type: string, rows: string[]}} The element type and the initializer's lines.
 */
function cTable(text, name) {
	const found = [
		...text.matchAll(
			new RegExp(`^static KBD_DATA (\\w+) ${name}\\[\\] = \\{\\n([^]*?)^\\};$`, 'gm')
		)
	];
	assert.equal(found.length, 1, `the source defines ${name} once`);
	return {
		type: found[0][1],
		rows: found[0][2]
			.trimEnd()
			.split('\n')
			.map((line) => line.trim())
	};
}

// The section headers of a KLC file, in the order MSKLC writes them.
const KLC_HEADERS = [
	'SHIFTSTATE',
	'LAYOUT',
	'LIGATURE',
	'DEADKEY',
	'KEYNAME',
	'KEYNAME_EXT',
	'KEYNAME_DEAD',
	'DESCRIPTIONS',
	'LANGUAGENAMES',
	'ENDKBD'
];

/**
 * The lines of one KLC section, without blank lines and comments.
 * @param {string} klc - KLC text.
 * @param {string} header - The section's whole header line ("DEADKEY\t00b4").
 * @returns {string[]}
 */
function klcSection(klc, header) {
	const lines = klc.split('\n');
	assert.equal(lines.filter((line) => line === header).length, 1, `the KLC has ${header} once`);
	const body = lines.slice(lines.indexOf(header) + 1);
	const end = body.findIndex((line) => KLC_HEADERS.includes(line.split('\t')[0]));
	return body.slice(0, end).filter((line) => line !== '' && !line.startsWith('//'));
}

// One letter, no dead key, no ligature: every optional part is empty.
const MINIMAL = { KeyA: { base: 'a', shift: 'A' } };

// Two dead keys on one key (acute, and circumflex on Shift), acute again on
// AltGr of a key Caps Lock leaves alone, ligatures of two and three units, a
// dead key that leads to the other one, and three sequences no DLL can type.
const ACUTE = 's1_acute';
const CIRCUMFLEX = 's2_circumflex';
const FULL = {
	Quote: { base: { action: 'dead_acute' }, shift: { action: 'dead_circumflex' } },
	Digit2: { base: 'é', shift: '2', altgr: '~' },
	KeyA: { base: { action: 'a' }, shift: { action: 'A' }, altgr: 'œ', shift_altgr: 'Œ' },
	KeyE: {
		base: { action: 'e' },
		shift: 'E',
		altgr: { action: 'guillemet' },
		shift_altgr: '\u202f!?'
	},
	Slash: { base: '/', shift: '/', altgr: { action: 'dead_acute' } },
	Space: { base: { action: 'space' }, shift: { action: 'space' } }
};
const FULL_PARTS = {
	layout: {
		caps: 'shift',
		actions: {
			dead_acute: { none: { next: ACUTE }, [ACUTE]: { output: '\u00b4' } },
			dead_circumflex: { none: { next: CIRCUMFLEX }, [ACUTE]: { next: CIRCUMFLEX } },
			a: { none: { output: 'a' }, [ACUTE]: { output: 'á' }, [CIRCUMFLEX]: { output: 'â' } },
			A: {
				none: { output: 'A' },
				[ACUTE]: { output: 'Á' },
				[CIRCUMFLEX]: { output: 'A\u0302' }
			},
			e: { none: { output: 'e' }, [ACUTE]: { output: '\u{1f600}' } },
			guillemet: { none: { output: '\u00ab\u00a0' }, [ACUTE]: { output: '\u201c' } },
			space: { none: { output: ' ' }, [ACUTE]: { output: "'" }, [CIRCUMFLEX]: { output: '^' } }
		},
		terminators: { [ACUTE]: '\u00b4', [CIRCUMFLEX]: '^' }
	},
	context: {
		physicalKeys: {
			keys: {
				Tab: named('SC00F'),
				Escape: named('SC001'),
				NumpadEnter: named('SC11C'),
				ArrowUp: named('SC148'),
				KeyA: { kind: 'key', ahk: 'SC01E', ahk_send: null }
			}
		}
	}
};

module.exports = {
	FULL,
	FULL_PARTS,
	MINIMAL,
	cSource,
	cTable,
	klcSection,
	named,
	sources
};
