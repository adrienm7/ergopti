// tools/test/web-layout-editor-mutation/test-mutation-layout-board-shape.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Board Shape Tests
 * DESCRIPTION:
 * The boards the layout editor offers and draws: board_keys.js runs in a vm
 * context over a keyboard library that records what it is asked, so that each
 * key's place, size and words can be stated exactly.
 *
 * WHAT IS CHECKED:
 * 1. The keyboards offered and their names.
 * 2. The keys drawn of a registry board and of a shipped keyboard, their rank
 *    by row and column, the small and fixed ones and the board's width.
 * 3. The buttons of the keys a board does not show, and the words of a key.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

const context = vm.createContext({});
context.LayoutSource = { KEYBOARDS: ['jis', 'abnt'] };
const filename = shared('ui', 'layout_editor', 'board_keys.js');
vm.runInContext(
	`${fs.readFileSync(filename, 'utf8')}\nthis.Board = LayoutEditorBoardKeys;`,
	context,
	{ filename }
);
const Board = context.Board;
const plain = (value) => JSON.parse(JSON.stringify(value));
const say = (row, rank) => `row ${row} key ${rank}`;

const FUNCTION_ROW = ['Escape', ...Array.from({ length: 12 }, (_, i) => `F${i + 1}`)];

/** A keyboard library that answers with the given keys and records each question. */
function library(geometryKeys, legends = {}) {
	const asked = [];
	return {
		asked,
		labels: () => ({ legends }),
		shippedGeometry(form, options) {
			asked.push(['shipped', form, options && plain(options)]);
			return { name: `${form} by its maker`, keys: geometryKeys };
		},
		placesGeometry(id, places) {
			asked.push(['places', id, plain(places)]);
			return { geometry: { id, keys: geometryKeys }, remap: { Extra: 'Extra' } };
		}
	};
}

// ==========================================
// ======= 1/ The keyboards offered =========
// ==========================================

test('the registry boards are named by the page, the shipped ones by their maker', () => {
	const KEYS = library([]);
	assert.deepEqual(plain(Board.forms(KEYS, (form) => `the ${form} board`)), [
		['iso', 'the iso board'],
		['ansi', 'the ansi board'],
		['jis', 'the jis board'],
		['abnt', 'the abnt board'],
		['apple_iso', 'apple_iso by its maker'],
		['apple_ansi', 'apple_ansi by its maker'],
		['ergodox', 'ergodox by its maker']
	]);
});

// ======================================
// ======= 2/ The keys of a board =======
// ======================================

/** A data key of the registry placed on a form. */
const placed = (code, form, row, col, more = {}) => ({
	kind: 'key',
	code,
	geometry: { [form]: { row, col, width: 1, ...more } }
});

test('a registry board places each key of its size, the Esc and F row when asked', () => {
	const form = 'My-Form.X';
	const enter = { width: 1.5, height: 2, bottom_col: 0, bottom_width: 1.25 };
	const data = {
		keys: [
			placed('KeyB', form, 2, 1),
			placed('Enter', form, 2, 9, enter),
			placed('KeyA', form, 2, 0),
			placed('Digit1', form, 1, 0),
			...FUNCTION_ROW.map((code, col) => placed(code, form, 0, col)),
			placed('Gone', form, 2, 3),
			placed('Elsewhere', 'other', 2, 4),
			{ kind: 'key', code: 'NoPlace' },
			{ ...placed('Mouse', form, 2, 5), kind: 'button' }
		]
	};
	const drawn = [{ id: 'KeyA', x: 0 }];
	const shapeOf = (functionRow) => {
		const KEYS = library(drawn);
		const shape = Board.shape({ form, data, functionRow, hidden: new Set(['Gone']) }, KEYS, say);
		return { shape, asked: KEYS.asked };
	};

	const { shape, asked } = shapeOf(false);
	const [[, id, places]] = asked;
	assert.equal(id, 'le_my_form_x');
	assert.deepEqual(places, [
		{ code: 'KeyB', x: 1, y: 2, w: 1, h: 1 },
		{ code: 'Enter', x: 9, y: 2, w: 1.5, h: 2, bottom: { x: 0, w: 1.25 } },
		{ code: 'KeyA', x: 0, y: 2, w: 1, h: 1 },
		{ code: 'Digit1', x: 0, y: 1, w: 1, h: 1 }
	]);
	assert.deepEqual(plain(shape.remap), { Extra: 'Extra' });
	assert.equal(shape.geometry.id, 'le_my_form_x');
	assert.deepEqual(plain(shape.keys.map((key) => key.code)), ['Digit1', 'KeyA', 'KeyB', 'Enter']);
	assert.deepEqual(plain([...shape.positions]), [
		['Digit1', 'row 1 key 1'],
		['KeyA', 'row 2 key 1'],
		['KeyB', 'row 2 key 2'],
		['Enter', 'row 2 key 3']
	]);

	const all = shapeOf(true);
	assert.deepEqual(
		all.asked[0][2].map((place) => place.code),
		['KeyB', 'Enter', 'KeyA', 'Digit1', ...FUNCTION_ROW]
	);
});

test('rows are ranked by their number, keys by their column', () => {
	const data = {
		keys: [
			placed('C', 'iso', 2, 0),
			placed('D', 'iso', 10, 11),
			placed('E', 'iso', 10, 2),
			placed('A', 'iso', 1, 0),
			placed('F', 'iso', 10, 7)
		]
	};
	const { positions, keys } = Board.shape(
		{ form: 'iso', data, hidden: new Set() },
		library([{ id: 'A', x: 0 }]),
		say
	);
	assert.deepEqual(
		plain([...positions.keys()]),
		['A', 'C', 'E', 'F', 'D'],
		'row 10 comes after row 2, whatever the order given'
	);
	assert.equal(positions.get('D'), 'row 3 key 3');
	assert.equal(keys.length, 5);
});

test('a shipped keyboard keeps its own keys, rows split by less than a key', () => {
	const geometry = [
		{ id: 'KeyB', code: 'KeyB', x: 2, y: 1.4, w: 1.5, h: 1, legend: 'b' },
		{ id: 'KeyA', code: 'KeyA', x: 0, y: 1, legend: 'a' },
		{ id: 'fn', code: 'Fn', x: 1, y: 2, h: 0.5, legend: 'fn_legend' },
		{ id: 'Thumb', code: 'Thumb', x: 3, y: 2, h: 2, legend: 'unknown' },
		{ id: 'blank', x: 8, y: 3, w: 2 }
	];
	const data = {
		keys: [
			{ kind: 'key', code: 'KeyA' },
			{ kind: 'key', code: 'KeyB' },
			{ kind: 'button', code: 'Thumb' }
		]
	};
	for (const form of ['apple_iso', 'apple_ansi', 'ergodox']) {
		const KEYS = library(geometry, { fn_legend: 'Fn key' });
		const shape = Board.shape({ form, data, functionRow: true, hidden: new Set() }, KEYS, say);
		assert.deepEqual(KEYS.asked, [['shipped', form, { functionRow: true }]]);
		assert.deepEqual(plain(shape.remap), {});
		assert.deepEqual(plain(shape.keys.map((key) => key.code)), ['KeyA', 'KeyB']);
		assert.deepEqual(plain([...shape.positions]), [
			['KeyA', 'row 1 key 1'],
			['KeyB', 'row 1 key 2'],
			['fn', 'row 2 key 1'],
			['Thumb', 'row 2 key 2']
		]);
		assert.deepEqual(plain([...shape.small]), ['fn'], 'only a key under one unit high is small');
		assert.deepEqual(
			plain([...shape.fixed]),
			[
				['fn', 'Fn key'],
				['Thumb', 'Thumb']
			],
			'a key no layout maps goes by its legend, else its code'
		);
		assert.equal(shape.units, 10, 'as wide as the furthest right edge');
	}
});

test('a key without a width counts one unit in the width of the board', () => {
	const data = { keys: [placed('A', 'iso', 0, 0)] };
	const board = { form: 'iso', data, hidden: new Set() };
	assert.equal(
		Board.shape(
			board,
			library([
				{ id: 'A', x: 4 },
				{ id: 'B', x: 1, w: 2 }
			]),
			say
		).units,
		5
	);
});

// ==============================================
// ======= 3/ Buttons under the board ===========
// ==============================================

const el = (tag, attributes, children) => ({ tag, attributes, children });

test('each key no drawing shows is a button saying what it does', () => {
	const chosen = [];
	const row = Board.buttons(el, [{ code: 'Up' }, { code: 'Down' }], {
		sign: (code) => `sign ${code}`,
		says: (code) => `says ${code}`,
		selected: 'Down',
		choose: (code) => chosen.push(code)
	});
	assert.equal(row.tag, 'p');
	assert.deepEqual(plain(row.attributes), { class: 'le-media' });
	const [up, down] = row.children;
	assert.equal(row.children.length, 2);
	assert.equal(up.tag, 'button');
	const { onclick, ...attributes } = up.attributes;
	assert.deepEqual(plain(attributes), { type: 'button', class: 'le-chip', 'data-code': 'Up' });
	assert.equal(down.attributes.class, 'le-chip selected');
	assert.deepEqual(plain(up.children), [
		{ tag: 'b', attributes: { 'aria-hidden': 'true', text: 'sign Up' } },
		' says Up'
	]);
	onclick();
	down.attributes.onclick();
	assert.deepEqual(chosen, ['Up', 'Down']);
});

test('a word read whole has no place left to break', () => {
	assert.equal(Board.whole('main­te­nir'), 'maintenir');
	assert.equal(Board.whole('hold'), 'hold');
});
