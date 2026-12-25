// tools/test/analyzer-formats/keyviz_board.model.test.cjs

/**
 * ==============================================================================
 * MODULE: Lab Keyboard Model Tests
 * DESCRIPTION:
 * What board/keyviz_board.js promises of the keyviz layout model it writes from
 * a library layout: which cell each layer shows, directly and after each dead
 * key, and what it refuses.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const text = (value) => ({ kind: 'text', text: value });
const dead = (state, terminator) => ({ kind: 'dead', state, terminator });

/** The layers and constants. */
function assertConstants(board) {
	// =============================
	// ======= 1/ Constants ========
	// =============================

	assert.deepStrictEqual(
		board.LAYERS.map((entry) => [entry.level, entry.layer, [...entry.modifiers]]),
		[
			['base', 'base', []],
			['shift', 'shift', ['shift']],
			['altgr', 'option', ['option']],
			['shift_altgr', 'shift_option', ['shift', 'option']]
		]
	);
	assert.equal(board.HEAT_CLASS, 'la-heat');
	assert.equal(board.SPACE_UNITS, 6);
}

/** The model written from cells. */
function assertCellsModel(board) {
	// ==================================
	// ======= 2/ Model from cells ======
	// ==================================

	const layers = [
		{ id: 'base', index: 0, modifiers: [] },
		{ id: 'shift', index: 1, modifiers: ['shift'] },
		{ id: 'option', index: 2, modifiers: ['option'] },
		{ id: 'shift_option', index: 3, modifiers: ['shift', 'option'] }
	];
	const combinations = {
		base: 'base',
		shift: 'shift',
		option: 'option',
		shift_option: 'shift_option'
	};
	const bare = board.cellsModel('n', { KeyQ: { base: text('q') } });
	assert.deepStrictEqual(bare, {
		name: 'n',
		convention: 'iso',
		layers,
		combinations,
		keys: { KeyQ: { base: text('q') } },
		deadKeys: {},
		unmappedCodes: []
	});
	const table = { '^': { state: '^', terminator: '^', keys: {} } };
	assert.deepStrictEqual(board.cellsModel('n', {}, table).deadKeys, table);
	// A page that edits its model does not edit the next one.
	bare.layers[1].modifiers.push('command');
	assert.deepStrictEqual(board.cellsModel('n', {}).layers, layers);
}

/** The model written from a library layout, which keyviz draws. */
function assertLayoutModel(K, board) {
	// =====================================
	// ======= 3/ Model from a layout ======
	// =====================================

	const layout = {
		id: 'lay',
		name: 'Layout',
		rows: {
			KeyQ: ['q', 'Q', '', null],
			KeyW: [{ dead: 'b' }, 'W', { dead: 'a' }, 'e'],
			KeyE: ['', null, '', null],
			KeyR: ['x', 'y', 'z', 't']
		},
		// Declared out of order: the model sorts them.
		dead: {
			b: {
				' ': '¨',
				q: 'Q̈',
				W: '',
				x: { dead: 'a' },
				'dead:a': '‥',
				e: 'ë',
				y: 7,
				// Cells that type nothing are not looked up under these names.
				null: 'never'
			},
			a: { ' ': { dead: 'b' }, q: 'â', 'dead:b': { dead: 'a' } }
		}
	};
	const model = board.model(layout);
	assert.equal(model.name, 'Layout');
	assert.deepStrictEqual(model.keys, {
		KeyQ: { base: text('q'), shift: text('Q') },
		KeyW: {
			base: dead('b', '¨'),
			shift: text('W'),
			option: dead('a', ''),
			shift_option: text('e')
		},
		KeyR: { base: text('x'), shift: text('y'), option: text('z'), shift_option: text('t') }
	});
	assert.deepStrictEqual(Object.keys(model.deadKeys), ['a', 'b']);
	assert.deepStrictEqual(model.deadKeys, {
		a: {
			state: 'a',
			// Its Space rule opens a dead key: it has no text of its own.
			terminator: '',
			keys: {
				KeyQ: { base: text('â') },
				KeyW: { base: dead('a', '') }
			}
		},
		b: {
			state: 'b',
			terminator: '¨',
			keys: {
				KeyQ: { base: text('Q̈') },
				KeyW: { option: text('‥'), shift_option: text('ë') },
				KeyR: { base: dead('a', '') }
			}
		}
	});
	// A layout without a name is called by its id; without dead keys it has none.
	const plain = board.model({ id: 'lay', rows: { KeyQ: ['q'] } });
	assert.equal(plain.name, 'lay');
	assert.deepStrictEqual(plain.deadKeys, {});
	assert.deepStrictEqual(plain.keys, { KeyQ: { base: text('q') } });
	// An empty cell stays empty after a dead key, whatever its table holds.
	const quiet = board.model({
		id: 'lay',
		rows: { KeyQ: [null, undefined, {}] },
		dead: { a: { null: 'n', undefined: 'u' } }
	});
	assert.deepStrictEqual(quiet.deadKeys.a.keys, {});

	// What it writes, keyviz draws.
	const view = K.buildViewModel(model, K.getGeometry('iso'), { deadKey: 'b' });
	assert.equal(view.deadKey, 'b');
}

/** The layouts refused. */
function assertRefusals(board) {
	// ==============================
	// ======= 4/ Refusals ==========
	// ==============================

	for (const bad of [
		null,
		undefined,
		{ rows: {} },
		{ id: 3, rows: {} },
		{ id: 'lay' },
		{ id: 'lay', rows: 'KeyQ' }
	])
		assert.throws(() => board.model(bad), {
			message: 'layout keyboards: a layout needs an id and its rows'
		});
	for (const rows of [{ KeyQ: [{ dead: 'gone' }] }])
		assert.throws(() => board.model({ id: 'lay', rows }), {
			message: 'layout keyboards: lay names the undeclared dead key gone'
		});
}

module.exports = async () => {
	const K = load('../_generated/keyviz_bundle.js', 'KEYVIZ');
	const board = load('board/keyviz_board.js', 'LAYOUT_KEYVIZ', { window: { KEYVIZ: K } });
	assertConstants(board);
	assertCellsModel(board);
	assertLayoutModel(K, board);
	assertRefusals(board);
};
