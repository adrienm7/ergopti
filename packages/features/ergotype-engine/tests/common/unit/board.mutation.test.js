// packages/features/ergotype-engine/tests/common/unit/board.mutation.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Board Mutation Tests
 * DESCRIPTION:
 * What board.js hands to keyviz, compared whole: the model of a layout with
 * chained, empty and malformed cells, the marks of each level with and without
 * the keys on the board, and the options of a drawing. The script runs in
 * Node's own context, where a mutation run can reach it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const FILE = path.join(__dirname, '../../../src/common/engine/board.js');
vm.runInThisContext(fs.readFileSync(FILE, 'utf8'), { filename: FILE });
const board = globalThis.TYPING_TRAINER_BOARD;

const IDS = new Set(['KeyD', 'KeyF', 'ShiftLeft', 'ShiftRight', 'AltRight', 'Space']);

/** A text cell and a dead cell of a keyviz model. */
const text = (value) => ({ kind: 'text', text: value });
const deadCell = (state, terminator) => ({ kind: 'dead', state, terminator });

// ============================
// ======= 1/ Model ===========
// ============================

test('the layers of a board follow the four levels', () => {
	assert.deepStrictEqual(board.LAYERS, [
		{ level: 'base', layer: 'base', modifiers: [] },
		{ level: 'shift', layer: 'shift', modifiers: ['shift'] },
		{ level: 'altgr', layer: 'option', modifiers: ['option'] },
		{ level: 'shift_altgr', layer: 'shift_option', modifiers: ['shift', 'option'] }
	]);
	assert.equal(board.NEXT_CLASS, 'tr-next-key');
	assert.deepStrictEqual(board.HIT_CLASSES, { right: 'tr-key-right', wrong: 'tr-key-wrong' });
});

test('a layout without dead keys gives its cells, layer by layer', () => {
	const model = board.keyvizModel({
		id: 'sample',
		name: 'Sample layout',
		rows: { KeyA: ['a', 'A', 'æ', 'Æ'], KeyB: ['', 'B', null], KeyC: ['', null, {}] }
	});
	assert.deepStrictEqual(model, {
		name: 'Sample layout',
		convention: 'iso',
		layers: [
			{ id: 'base', index: 0, modifiers: [] },
			{ id: 'shift', index: 1, modifiers: ['shift'] },
			{ id: 'option', index: 2, modifiers: ['option'] },
			{ id: 'shift_option', index: 3, modifiers: ['shift', 'option'] }
		],
		combinations: {
			base: 'base',
			shift: 'shift',
			option: 'option',
			shift_option: 'shift_option'
		},
		keys: {
			KeyA: { base: text('a'), shift: text('A'), option: text('æ'), shift_option: text('Æ') },
			KeyB: { shift: text('B') }
		},
		deadKeys: {},
		unmappedCodes: []
	});
	assert.equal(board.keyvizModel({ id: 'sample', rows: {} }).name, 'sample', 'the id names it');
});

test('dead keys give their outputs, chain, and are sorted', () => {
	const { keys, deadKeys } = board.keyvizModel({
		id: 'sample',
		rows: {
			KeyD: [{ dead: 'grave' }, { dead: 'acute' }],
			KeyE: ['e', 'E', 'o'],
			// Cells that type nothing, facing rules spelled like them.
			KeyN: [null, { dead: 5 }]
		},
		dead: {
			grave: {
				' ': '`',
				e: 'è',
				E: { dead: 'acute' },
				o: '',
				'dead:grave': '``',
				'dead:acute': { dead: 'grave' },
				'dead:5': 'five',
				null: 'null'
			},
			acute: { ' ': { dead: 'grave' }, e: 'é', E: { dead: 5 } }
		}
	});
	assert.deepStrictEqual(keys, {
		KeyD: { base: deadCell('grave', '`'), shift: deadCell('acute', '') },
		KeyE: { base: text('e'), shift: text('E'), option: text('o') }
	});
	assert.deepStrictEqual(Object.keys(deadKeys), ['acute', 'grave']);
	assert.deepStrictEqual(deadKeys, {
		acute: { state: 'acute', terminator: '', keys: { KeyE: { base: text('é') } } },
		grave: {
			state: 'grave',
			terminator: '`',
			keys: {
				KeyD: { base: text('``'), shift: deadCell('grave', '`') },
				KeyE: { base: text('è'), shift: deadCell('acute', '') }
			}
		}
	});
});

test('a rule is one the dead key declares, not one every object inherits', () => {
	const { deadKeys } = board.keyvizModel({
		id: 'sample',
		rows: { KeyA: ['a'] },
		dead: { circ: Object.create({ a: 'â' }) }
	});
	assert.deepStrictEqual(deadKeys.circ.keys, {});
});

test('an undeclared dead key throws, on a key as in a rule', () => {
	const message = 'typing trainer: sample names the undeclared dead key circ';
	for (const layout of [
		{ rows: { KeyD: [{ dead: 'circ' }] } },
		{ rows: { KeyD: [{ dead: 'circ' }] }, dead: {} },
		{ rows: { KeyE: ['e'] }, dead: { acute: { e: { dead: 'circ' } } } }
	])
		assert.throws(() => board.keyvizModel({ id: 'sample', ...layout }), { message });
});

test('a layout without an id or rows throws', () => {
	for (const layout of [
		undefined,
		null,
		{ rows: {} },
		{ id: 3, rows: {} },
		{ id: 'a' },
		{ id: 'a', rows: null },
		{ id: 'a', rows: 'KeyA' }
	])
		assert.throws(() => board.keyvizModel(layout), {
			message: 'typing trainer: a layout needs an id and its rows'
		});
});

// ============================
// ======= 2/ Marks ===========
// ============================

const NEXT = { classes: ['tr-next-key'] };
const HELD = { classes: ['keyviz-pressed'] };

for (const [level, held] of [
	['base', {}],
	['shift', { ShiftLeft: HELD, ShiftRight: HELD }],
	['altgr', { AltRight: HELD }],
	['shift_altgr', { ShiftLeft: HELD, ShiftRight: HELD, AltRight: HELD }]
])
	test(`a stroke on ${level} marks its key and the modifiers it holds`, () => {
		assert.deepStrictEqual(board.marks({ code: 'KeyD', level }, IDS), { KeyD: NEXT, ...held });
	});

test('a key the board does not draw gets no mark', () => {
	const ids = new Set(['ShiftRight']);
	const hit = { code: 'KeyF', right: true };
	assert.deepStrictEqual(board.marks({ code: 'KeyD', level: 'shift_altgr' }, ids, hit), {
		ShiftRight: HELD
	});
});

test('the key just pressed is right or wrong, with or without a next one', () => {
	assert.deepStrictEqual(board.marks(null, IDS, null), {});
	assert.deepStrictEqual(board.marks(null, IDS, { code: 'KeyF', right: true }), {
		KeyF: { classes: ['tr-key-right'] }
	});
	assert.deepStrictEqual(
		board.marks({ code: 'KeyD', level: 'base' }, IDS, { code: 'KeyD', right: false }),
		{ KeyD: { classes: ['tr-key-wrong', 'tr-next-key'] } }
	);
});

test('a stroke on an unknown level throws', () => {
	assert.throws(() => board.marks({ code: 'KeyD', level: 'control' }, IDS), {
		message: 'typing trainer: no level control'
	});
});

// ============================
// ======= 3/ Drawing =========
// ============================

test('the base and Shift draw keycaps, with the marks and the name on the space bar', () => {
	const hit = { code: 'KeyF', right: false };
	const options = { slots: ['base', 'shift'], keycap: true, single: undefined, deadKey: null };
	const next = { pending: null, name: 'Sample', ids: IDS };
	assert.deepStrictEqual(
		board.drawing({ ...next, stroke: { code: 'Space', level: 'base' }, hit }),
		{
			...options,
			keys: {
				KeyF: { classes: ['tr-key-wrong'] },
				Space: { classes: ['tr-next-key'], caption: 'Sample' }
			}
		}
	);
	assert.deepStrictEqual(board.drawing({ ...next, stroke: { code: 'KeyD', level: 'shift' } }), {
		...options,
		keys: { KeyD: NEXT, ShiftLeft: HELD, ShiftRight: HELD, Space: { caption: 'Sample' } }
	});
	assert.deepStrictEqual(board.drawing({ ...next, stroke: null }), {
		...options,
		keys: { Space: { caption: 'Sample' } }
	});
});

test('the AltGr levels draw their layer alone, and a waiting dead key its outputs', () => {
	const ids = new Set(['KeyD']);
	for (const [level, single] of [
		['altgr', 'option'],
		['shift_altgr', 'shift_option']
	])
		assert.deepStrictEqual(
			board.drawing({ stroke: { code: 'KeyD', level }, pending: 'circ', name: 'Sample', ids }),
			{ slots: undefined, keycap: false, single, deadKey: 'circ', keys: { KeyD: NEXT } }
		);
	const blank = board.drawing({ stroke: null, name: 'Sample', ids });
	assert.equal(blank.deadKey, null, 'no pending state is none');
});

test('a board needs its name', () => {
	for (const name of ['', undefined, 5])
		assert.throws(() => board.drawing({ stroke: null, pending: null, name, ids: IDS }), {
			message: 'typing trainer: a board needs its name'
		});
});
