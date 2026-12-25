// packages/analysis/analyzer/tests/common/unit/keyboards/layout_rows.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Layout Rows And Levels Test
 * DESCRIPTION:
 * layoutFromRows: the library shape it returns, and what it refuses, above all
 * the levels and modifiers a layout declares (layout-analysis.md, « Levels »).
 *
 * WHAT IS CHECKED:
 * 1. The library shape and its defaults.
 * 2. Malformed layouts, rows and command keys.
 * 3. Levels: the modifiers, the level list, the first four shapes.
 * 4. A modifier key the layout types on, tap-hold keys, rechecked per layout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: layout_rows');
const { engine: E } = loadAnalysis();

// ===========================
// ======= 1/ Helpers ========
// ===========================

const ID = 't';
const FOUR = [null, null, null, null];

/** Asserts layoutFromRows refuses a layout with « layout_analysis: <what> ». */
const refuses = (layout, what) =>
	assert.throws(() => E.layoutFromRows(layout), { message: `layout_analysis: ${what}` });

/** Fresh modifiers: Mod3 on Caps Lock, Mod4 on the ISO key or AltGr. */
const modifiers = () => ({
	mod3: { label: 'Mod3', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] },
	mod4: { label: 'Mod4', for_left_hand: ['IntlBackslash'], for_right_hand: ['AltRight'] }
});

/** Fresh levels: the four default shapes on Mod3, then Mod4 and both. */
const levels = () => [
	{ id: 'base' },
	{ id: 'shift', shift: true },
	{ id: 'altgr', hold: ['mod3'] },
	{ id: 'shift_altgr', shift: true, hold: ['mod3'] },
	{ id: 'mod4', hold: ['mod4'] },
	{ id: 'both', shift: false, hold: ['mod4', 'mod3'] }
];

/** A layout with its own levels; `edit` changes copies before the check. */
const custom = (edit = () => {}, rows = {}) => {
	const layout = { id: ID, rows, levels: levels(), modifiers: modifiers() };
	edit(layout);
	return layout;
};

// ====================================
// ======= 2/ The library shape =======
// ====================================

check('a minimal layout gets every default', () => {
	const rows = { KeyA: ['a', 'A', null, { dead: 's' }] };
	assert.deepStrictEqual(E.layoutFromRows({ id: ID, rows }), {
		id: ID,
		name: ID,
		language: '',
		origin: 'user',
		source: '',
		authors: [],
		year: undefined,
		url: '',
		licence: '',
		fingering: 'standard',
		rows,
		command: {},
		dead: {},
		levels: undefined,
		modifiers: undefined,
		context: undefined,
		magic: undefined,
		family: '',
		geometry: ''
	});
});

check('a layout keeps what it declares', () => {
	const given = {
		id: ID,
		name: 'Name',
		language: 'fr',
		origin: 'library',
		source: 'somewhere',
		authors: ['A'],
		year: 2020,
		url: 'u',
		licence: 'MIT',
		fingering: 'angle',
		rows: { KeyA: FOUR },
		command: { KeyA: 'a' },
		dead: { s: { a: 'x' } },
		family: 'f',
		geometry: 'iso'
	};
	const layout = E.layoutFromRows(given);
	assert.deepStrictEqual(layout, {
		...given,
		levels: undefined,
		modifiers: undefined,
		context: undefined,
		magic: undefined
	});
});

check('authors that are no list are dropped', () => {
	assert.deepStrictEqual(E.layoutFromRows({ id: ID, rows: {}, authors: 'A' }).authors, []);
});

// ===============================
// ======= 3/ Malformations ======
// ===============================

check('a layout needs an id and rows', () => {
	for (const layout of [undefined, null, {}, { rows: {} }, { id: 1, rows: {} }, { id: ID }])
		refuses(layout, 'a layout needs an id and rows');
});

check('a row has one cell per level', () => {
	for (const row of [['a'], [null, null, null, null, null], 'aAaA'])
		refuses({ id: ID, rows: { KeyA: row } }, `${ID}.KeyA is not 4 cells`);
});

check('a cell is a text, null or a dead key', () => {
	for (const cell of [undefined, 0, 1, {}, { dead: 5 }, false, []])
		refuses({ id: ID, rows: { KeyA: [null, cell, null, null] } }, `${ID}.KeyA has an invalid cell`);
});

check('a command letter is a text', () => {
	refuses({ id: ID, rows: {}, command: { KeyC: 3 } }, `${ID} command.KeyC is not text`);
});

// ===========================
// ======= 4/ Levels =========
// ===========================

check('declared levels and modifiers are kept', () => {
	const layout = custom((l) => {
		l.rows.KeyA = ['a', null, null, null, null, 'b'];
	});
	const out = E.layoutFromRows(layout);
	assert.equal(out.levels, layout.levels);
	assert.equal(out.modifiers, layout.modifiers);
});

check('rows count the declared levels', () => {
	refuses(custom(undefined, { KeyA: FOUR }), `${ID}.KeyA is not 6 cells`);
});

check('levels list more than the default four', () => {
	const message = `${ID} levels must list more than 4 levels`;
	refuses(
		custom((l) => (l.levels = levels().slice(0, 4))),
		message
	);
	refuses(
		custom((l) => (l.levels = { length: 9 })),
		message
	);
	refuses(
		custom((l) => (l.levels = undefined)),
		message
	);
});

check('levels need their modifiers', () => {
	for (const value of [undefined, null, 'mod3'])
		refuses(
			custom((l) => (l.modifiers = value)),
			`${ID} levels need their modifiers`
		);
});

check('a modifier name is lower-case words joined by « _ »', () => {
	for (const name of ['Mod3', '3mod', '_mod', 'mod_', 'mod__a', 'mod-a', 'mod a', 'shift', ''])
		refuses(
			custom((l) => (l.modifiers[name] = l.modifiers.mod3)),
			`${ID} modifier ${name} is not a modifier name`
		);
	// A name with digits and several words is one.
	const layout = custom((l) => {
		l.modifiers.level_5a_x = l.modifiers.mod3;
		l.levels.push({ id: 'level_8', hold: ['level_5a_x'] });
	});
	assert.equal(E.layoutFromRows(layout).levels.length, 7);
});

check('a modifier needs a label', () => {
	for (const value of [null, {}, { label: '' }, { label: 3 }])
		refuses(
			custom((l) => (l.modifiers.mod3 = value)),
			`${ID} modifier mod3 needs a label`
		);
});

check('a modifier names its keys for each hand', () => {
	for (const side of ['for_left_hand', 'for_right_hand'])
		for (const keys of [undefined, 'CapsLock', [], [1], ['CapsLock', null]])
			refuses(
				custom((l) => (l.modifiers.mod3[side] = keys)),
				`${ID} modifier mod3 needs its ${side} keys`
			);
});

check('tap_keys are among the keys of the modifier', () => {
	const message = `${ID} modifier mod4: its tap_keys must be among its keys`;
	refuses(
		custom((l) => (l.modifiers.mod4.tap_keys = 'AltRight')),
		message
	);
	refuses(
		custom((l) => (l.modifiers.mod4.tap_keys = ['AltRight', 'CapsLock'])),
		message
	);
	// A key of one hand only is among them.
	for (const tap of ['AltRight', 'IntlBackslash'])
		assert.ok(E.layoutFromRows(custom((l) => (l.modifiers.mod4.tap_keys = [tap]))));
});

check('each level has an id of its own', () => {
	const cases = [
		(l) => (l.levels[4] = null),
		(l) => (l.levels[4].id = 'Mod4'),
		(l) => (l.levels[4].id = 'base'),
		(l) => (l.levels[4].id = 5)
	];
	for (const edit of cases) refuses(custom(edit), `${ID} level 4 has no id of its own`);
});

check('shift is true or false', () => {
	refuses(
		custom((l) => (l.levels[4].shift = 'yes')),
		`${ID} level mod4: shift is true or false`
	);
});

check('a level holds declared modifiers, each once', () => {
	for (const hold of ['mod4', ['mod9'], ['mod4', 'mod4']])
		refuses(
			custom((l) => (l.levels[4].hold = hold)),
			`${ID} level mod4 holds an unknown modifier`
		);
});

check('the hold lists are left in the order the layout gives them', () => {
	const layout = custom((l) => (l.levels[5].hold = ['mod4', 'mod3']));
	E.layoutFromRows(layout);
	assert.deepStrictEqual(layout.levels[5].hold, ['mod4', 'mod3']);
});

check('the first four levels keep the default shape', () => {
	const message = `${ID} levels must start with none, Shift, a modifier set and Shift with that set`;
	const cases = [
		(l) => (l.levels[0].hold = ['mod4']),
		(l) => (l.levels[0].shift = true),
		(l) => (l.levels[1].hold = ['mod4']),
		(l) => (l.levels[1].shift = false),
		(l) => (l.levels[2].hold = []),
		// The same, with its Shift level: no set at all.
		(l) => {
			l.levels[2].hold = [];
			l.levels[3].hold = [];
		},
		(l) => (l.levels[2].shift = true),
		(l) => (l.levels[3].hold = ['mod4']),
		(l) => (l.levels[3].shift = false)
	];
	for (const edit of cases) refuses(custom(edit), message);
});

check('the Shift level of a set holds the same modifiers in any order', () => {
	const layout = custom((l) => {
		l.levels[2].hold = ['mod3', 'mod4'];
		l.levels[3].hold = ['mod4', 'mod3'];
		l.levels[5].hold = ['mod3'];
		l.levels[5].shift = false;
		l.levels.splice(5, 1);
	});
	assert.equal(E.layoutFromRows(layout).levels.length, 5);
});

check('no two levels hold the same modifiers', () => {
	const message = `${ID} levels hold the same modifiers twice`;
	refuses(
		custom((l) => (l.levels[4].hold = ['mod3'])),
		message
	);
	// The same set in another order.
	refuses(
		custom((l) => l.levels.push({ id: 'again', hold: ['mod3', 'mod4'] })),
		message
	);
});

check('two modifier sets whose names concatenate alike stay distinct', () => {
	const key = { label: 'L', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] };
	const layout = {
		id: ID,
		rows: {},
		modifiers: { ab: key, c: key, a: key, bc: key },
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'one', hold: ['ab', 'c'] },
			{ id: 'two', shift: true, hold: ['ab', 'c'] },
			{ id: 'three', hold: ['a', 'bc'] }
		]
	};
	assert.equal(E.layoutFromRows(layout).levels.length, 5);
});

check('every modifier is held by a level', () => {
	refuses(
		custom((l) => (l.modifiers.mod5 = l.modifiers.mod3)),
		`${ID} modifier mod5 is held by no level`
	);
});

// ==========================================
// ======= 5/ Typing on a modifier ==========
// ==========================================

const onCapsLock = ['a', null, null, null, null, null];

check('a layout may not type on a key that holds its modifier', () => {
	refuses(
		custom(undefined, { CapsLock: onCapsLock }),
		`${ID} types on CapsLock, which holds its modifier mod3`
	);
	refuses(
		custom(undefined, { AltRight: [null, null, null, null, null, 'b'] }),
		`${ID} types on AltRight, which holds its modifier mod4`
	);
	assert.ok(
		E.layoutFromRows(custom(undefined, { CapsLock: [null, null, null, null, null, null] }))
	);
});

check('a tap-hold key types when tapped', () => {
	const layout = custom((l) => (l.modifiers.mod3.tap_keys = ['CapsLock']), {
		CapsLock: onCapsLock
	});
	assert.ok(E.layoutFromRows(layout));
});

check('copies sharing checked levels are still checked for their rows', () => {
	const first = custom();
	E.layoutFromRows(first);
	refuses(
		{ ...first, rows: { CapsLock: onCapsLock } },
		`${ID} types on CapsLock, which holds its modifier mod3`
	);
	assert.equal(E.layoutFromRows({ ...first }).levels, first.levels);
});

check('checked levels with other modifiers are checked again', () => {
	const first = custom();
	E.layoutFromRows(first);
	refuses(
		{ ...first, modifiers: { mod3: first.modifiers.mod3 } },
		`${ID} level mod4 holds an unknown modifier`
	);
});

check('modifiers without levels are refused', () => {
	refuses(
		{ id: ID, rows: {}, modifiers: modifiers() },
		`${ID} levels must list more than 4 levels`
	);
});

check('a layout is converted before the generated data is loaded', () => {
	// The codegen converts layouts with no data yet (engine header, point 3).
	const { engine } = loadAnalysis({ globals: { LAYOUT_ANALYSIS_DATA: undefined } });
	assert.equal(engine.layoutFromRows({ id: ID, rows: {} }).id, ID);
});
