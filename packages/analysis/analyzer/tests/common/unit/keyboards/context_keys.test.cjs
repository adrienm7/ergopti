// packages/analysis/analyzer/tests/common/unit/keyboards/context_keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Repeat And Magic Keys Test
 * DESCRIPTION:
 * The repeat and magic keys a layout declares (magic-and-repeat-keys.md): what
 * layoutFromRows refuses, what contextOutput types after a text and what
 * contextLabel shows.
 *
 * WHAT IS CHECKED:
 * 1. Accepted actions and tables, and the shape kept.
 * 2. Every malformed context, action, rule, table and fallback.
 * 3. contextOutput: repeat, skip-repeat, longest rule, fallback, own text.
 * 4. contextLabel.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: context_keys');
const { engine: E, data } = loadAnalysis();

// ===========================
// ======= 1/ Helpers ========
// ===========================

const ID = 't';
const { types_max: TYPES_MAX, context_max: CONTEXT_MAX, labels: LABELS } = data.model.context_keys;

/** A row of one action on the base level. */
const on = (action) => [action, null, null, null];

/** A layout with a context and magic tables. */
const layout = (context, magic, rows = {}) => ({ id: ID, rows, context, magic });

/** Asserts layoutFromRows refuses a layout with « layout_analysis: t <what> ». */
const refuses = (input, what) =>
	assert.throws(() => E.layoutFromRows(input), { message: `layout_analysis: ${ID} ${what}` });

const RULE = { after: 'a', types: 'b' };
const TABLE = { rules: [RULE] };
const tables = { m: TABLE };

// ================================
// ======= 2/ Accepted keys =======
// ================================

check('repeat and magic keys are kept beside the rows', () => {
	const context = {
		KeyA: on({ repeat: 1 }),
		KeyB: on({ repeat: 2 }),
		KeyC: on({ magic: 'm' }),
		KeyD: on({ repeat: 1, text: 'x' }),
		KeyE: on({ magic: 'm', text: 'x'.repeat(TYPES_MAX) })
	};
	const out = E.layoutFromRows(layout(context, tables));
	assert.equal(out.context, context);
	assert.equal(out.magic, tables);
});

check('a repeat key alone needs no magic table', () => {
	const out = E.layoutFromRows(layout({ KeyA: on({ repeat: 1 }) }));
	assert.deepStrictEqual(out.magic, {});
});

check('tables no key names are kept by the source and inert here', () => {
	const out = E.layoutFromRows(layout(undefined, tables));
	assert.equal(out.context, undefined);
	assert.equal(out.magic, undefined);
});

check('a key whose cell is null or absent on a level may hold an action', () => {
	const rows = { KeyA: [null, 'A', null, null] };
	assert.ok(E.layoutFromRows(layout({ KeyA: on({ repeat: 1 }) }, undefined, rows)).context);
});

check('contexts and outputs are counted in characters, not code units', () => {
	const table = {
		rules: [{ after: '😀😁'.slice(0, 2 * CONTEXT_MAX), types: '😀'.repeat(TYPES_MAX) }],
		fallback: ''
	};
	assert.ok(E.layoutFromRows(layout({ KeyA: on({ magic: 'm' }) }, { m: table })));
});

// ===============================
// ======= 3/ Malformations ======
// ===============================

check('context maps keys to their levels', () => {
	for (const context of [null, 'a', [], 5])
		refuses(layout(context), 'context must map keys to their levels');
});

check('magic maps table ids to their rules', () => {
	for (const magic of [null, 'm', []])
		refuses(layout(undefined, magic), 'magic must map table ids to their rules');
});

check('a context row has one action per level', () => {
	for (const row of [[null], [null, null, null, null, null], 'aaaa'])
		refuses(layout({ KeyA: row }), 'context.KeyA is not 4 cells');
});

check('an action is a repeat or a magic table, with at most a text of its own', () => {
	const invalid = [
		'repeat',
		['x'],
		{},
		{ text: 'x' },
		{ repeat: 1, extra: 1 },
		{ magic: 5 },
		{ magic: 'm', repeat: 1 },
		{ magic: 'm', text: 'x', extra: 1 },
		// Neither a repeat nor a magic key, so its text is not judged.
		{ text: '', extra: 1 },
		undefined
	];
	for (const action of invalid)
		refuses(layout({ KeyA: on(action) }, tables), 'context.KeyA has an invalid action');
});

check('the own text of a key is a typed text', () => {
	for (const text of ['', 'x'.repeat(TYPES_MAX + 1), 5, 'a\nb', 'a\tb'])
		for (const action of [
			{ repeat: 1, text },
			{ magic: 'm', text }
		])
			refuses(layout({ KeyA: on(action) }, tables), 'context.KeyA has an invalid text');
});

check('a repeat key repeats one or two characters back', () => {
	for (const depth of [0, 3])
		refuses(
			layout({ KeyA: on({ repeat: depth }) }),
			`context.KeyA repeats ${depth} characters back`
		);
});

check('a magic key names a table of the layout', () => {
	for (const magic of ['n', 'toString'])
		refuses(
			layout({ KeyA: on({ magic }) }, tables),
			`context.KeyA names the unknown magic table ${magic}`
		);
});

check('a level holding an action types no cell', () => {
	refuses(
		layout({ KeyA: [null, { repeat: 1 }, null, null] }, undefined, {
			KeyA: ['a', 'A', null, null]
		}),
		'context.KeyA level 1 also types its cell'
	);
});

check('a context holds at least one repeat or magic key', () => {
	for (const context of [{}, { KeyA: on(null) }])
		refuses(layout(context, tables), 'context holds no repeat or magic key');
});

check('a magic table needs its rules', () => {
	for (const table of [null, {}, { rules: 'a' }, []])
		refuses(layout(undefined, { m: table }), 'magic table m needs its rules');
});

check('a rule has a context', () => {
	for (const rule of [null, 'a', {}, { types: 'b' }, { after: '', types: 'b' }, { after: 3 }])
		refuses(
			layout(undefined, { m: { rules: [rule] } }),
			'magic table m has a rule without context'
		);
});

check('a context is at most context_max characters of one line', () => {
	for (const after of ['a'.repeat(CONTEXT_MAX + 1), '\n', 'a\t'])
		refuses(
			layout(undefined, { m: { rules: [{ after, types: 'b' }] } }),
			`magic table m: the context ${after} is longer than ${CONTEXT_MAX} characters`
		);
});

check('a table has each context once', () => {
	refuses(
		layout(undefined, { m: { rules: [RULE, { after: 'a', types: 'c' }] } }),
		'magic table m has the context a twice'
	);
});

check('a rule types a text of one to types_max characters', () => {
	for (const types of ['', 5, undefined, 'x'.repeat(TYPES_MAX + 1), 'a\n'])
		refuses(
			layout(undefined, { m: { rules: [{ after: 'a', types }] } }),
			`magic table m: after a types one to ${TYPES_MAX} characters`
		);
});

check('a fallback is a typed text or nothing', () => {
	for (const fallback of [undefined, '', 'x'])
		assert.ok(E.layoutFromRows(layout(undefined, { m: { rules: [], fallback } })));
	for (const fallback of ['x'.repeat(TYPES_MAX + 1), 5, null, 'a\nb'])
		refuses(
			layout(undefined, { m: { rules: [], fallback } }),
			`magic table m: its fallback is one to ${TYPES_MAX} characters or nothing`
		);
});

// =====================================
// ======= 4/ What a key types =========
// =====================================

check('a repeat key types the character that many places back', () => {
	const repeat = (depth, before) => E.contextOutput({ repeat: depth }, {}, before);
	assert.equal(repeat(1, 'abcd'), 'd');
	assert.equal(repeat(2, 'abcd'), 'c');
	assert.equal(repeat(1, 'a'), 'a');
	assert.equal(repeat(2, 'ab'), 'a');
	// Characters, not UTF-16 units.
	assert.equal(repeat(1, 'a😀'), '😀');
	assert.equal(repeat(2, '😀😁'), '😀');
});

check('a repeat key with nothing to repeat types its own text or nothing', () => {
	assert.equal(E.contextOutput({ repeat: 1 }, {}, ''), '');
	assert.equal(E.contextOutput({ repeat: 2 }, {}, 'a'), '');
	assert.equal(E.contextOutput({ repeat: 2, text: 'x' }, {}, 'a'), 'x');
	assert.equal(E.contextOutput({ repeat: 1, text: 'x' }, {}, 'a'), 'a');
});

check('a magic key types the longest rule ending the text, whatever their order', () => {
	const short = { after: 'b', types: 'S' };
	const long = { after: 'ab', types: 'L' };
	for (const rules of [
		[short, long],
		[long, short]
	]) {
		const magic = { m: { rules, fallback: 'F' } };
		const typed = (before) => E.contextOutput({ magic: 'm' }, magic, before);
		assert.equal(typed('xab'), 'L');
		assert.equal(typed('xb'), 'S');
		assert.equal(typed('abx'), 'F');
		assert.equal(typed(''), 'F');
	}
});

check('without a rule a magic key types its own text, the fallback or nothing', () => {
	const magic = { m: { rules: [RULE], fallback: 'F' }, n: { rules: [] } };
	assert.equal(E.contextOutput({ magic: 'm', text: 'own' }, magic, 'z'), 'own');
	assert.equal(E.contextOutput({ magic: 'm', text: 'own' }, magic, 'a'), 'b');
	assert.equal(E.contextOutput({ magic: 'n' }, magic, 'z'), '');
});

// ==============================
// ======= 5/ Key labels ========
// ==============================

check('a key shows its repeat or magic label on its level only', () => {
	const input = layout(
		{
			KeyA: [{ repeat: 1 }, { repeat: 2 }, { magic: 'm' }, null]
		},
		tables
	);
	assert.equal(E.contextLabel(input, 'KeyA', 0), LABELS.repeat_1);
	assert.equal(E.contextLabel(input, 'KeyA', 1), LABELS.repeat_2);
	assert.equal(E.contextLabel(input, 'KeyA', 2), LABELS.magic);
	assert.equal(E.contextLabel(input, 'KeyA', 3), '');
	assert.equal(E.contextLabel(input, 'KeyA', 9), '');
	assert.equal(E.contextLabel(input, 'KeyB', 0), '');
	assert.equal(E.contextLabel({ id: ID, rows: {} }, 'KeyA', 0), '');
});
