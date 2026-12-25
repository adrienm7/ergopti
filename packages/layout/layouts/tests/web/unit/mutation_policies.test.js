// packages/layout/layouts/tests/web/unit/mutation_policies.test.js

/**
 * ==============================================================================
 * MODULE: Web Layout Policies Parity
 * DESCRIPTION:
 * Replays the shared policy corpora against the browser's number-row and rows
 * policies, the files the Lua and AutoHotkey owners replay
 * (number_row_policy.json, layout_rows.json), then holds the inputs those
 * corpora leave out: malformed descriptors, registries and settings, which the
 * Lua owners refuse or read as nothing.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import {
	NUMBER_ROW_MODES,
	edgesAvailability,
	effectiveNumberRow,
	numberRowAvailability,
	numberRowMode
} from '../../../src/web/number_row_policy.js';
import { ROW_IDS, emulatesRow, rowKeys } from '../../../src/web/rows_policy.js';

// A file every checkout holds: walking up to it finds the root at any depth.
const MARKER = path.join('manifest', 'paths.json');
let root = path.dirname(fileURLToPath(import.meta.url));
while (!fs.existsSync(path.join(root, MARKER))) {
	const parent = path.dirname(root);
	if (parent === root) throw new Error('no repository above this test');
	root = parent;
}
const SHARED = createRequire(path.join(root, 'package.json'))('#paths').abs('ergoptia.shared');
const readShared = (...parts) => JSON.parse(fs.readFileSync(path.join(SHARED, ...parts), 'utf8'));
const POLICY = readShared('tests/corpus/layouts/number_row_policy.json');
const ROWS = readShared('tests/corpus/layouts/layout_rows.json');

const text = (value) => ({ Kind: 'text', Text: value });
const dead = (fields = {}) => ({
	Kind: 'dead',
	Action: 'dead_circumflex',
	State: 'circumflex',
	Text: '^',
	...fields
});

/** A corpus cell: "dead:^" is a dead key showing ^, '' a level typing nothing. */
function cell(value) {
	if (value === '') return { Kind: 'none', Text: '' };
	return value.startsWith('dead:') ? dead({ Text: value.slice('dead:'.length) }) : text(value);
}
const keys = (row) =>
	row.plain.map((plain, index) => ({ plain: cell(plain), shift: cell(row.shift[index]) }));

const DIGITS = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];

/** Ten keys typing their digit with Shift and `plain` unshifted. */
const digitsOnShift = (plain) => DIGITS.map((digit) => ({ plain, shift: text(digit) }));

// Values no level can hold: each must read as a level typing nothing.
const MALFORMED = [
	null,
	undefined,
	'^',
	{},
	text(''),
	text(5),
	text(undefined),
	{ Kind: 'TEXT', Text: '&' },
	{ Kind: 'none', Text: '&' },
	dead({ Kind: 'action' }),
	dead({ Action: '' }),
	dead({ Action: 1 }),
	dead({ State: '' }),
	dead({ State: 1 }),
	dead({ Text: '' }),
	dead({ Text: 1 }),
	Object.assign(() => {}, text('&'))
];

// =======================================
// ======= 1/ Number-Row Policy ==========
// =======================================

test('reads the three stored orderings and nothing else', () => {
	assert.deepEqual([...NUMBER_ROW_MODES], ['native', 'digits', 'symbols']);
	for (const mode of ['native', 'digits', 'symbols']) assert.equal(numberRowMode(mode), mode);
	assert.ok(POLICY.invalid_modes.length >= 10);
	for (const value of [...POLICY.invalid_modes, null, undefined])
		assert.equal(numberRowMode(value), null, JSON.stringify(value));
});

test('every shared row has the shared availability', () => {
	assert.ok(POLICY.availability.length >= 10);
	for (const row of POLICY.availability)
		assert.deepEqual(
			numberRowAvailability(keys(row)),
			{ digits: row.digits, symbols: row.symbols },
			row.id
		);
});

test('every shared stored ordering takes the shared effect', () => {
	const rows = new Map(POLICY.availability.map((row) => [row.id, row]));
	assert.ok(POLICY.effective.length >= 8);
	for (const vector of POLICY.effective)
		assert.deepEqual(
			effectiveNumberRow(vector.mode, numberRowAvailability(keys(rows.get(vector.availability)))),
			{ mode: vector.effective, reason: vector.reason },
			`${vector.mode} on ${vector.availability}`
		);
	const usable = { digits: '', symbols: '' };
	for (const value of POLICY.invalid_modes)
		assert.deepEqual(effectiveNumberRow(value, usable), { mode: 'native', reason: '' });
});

test('every shared edge row has the shared availability', () => {
	assert.ok(POLICY.edges.length >= 6);
	for (const row of POLICY.edges)
		assert.equal(edgesAvailability(keys(row), row.ordering), row.expected, row.id);
});

test('a malformed level counts as typing nothing', () => {
	assert.deepEqual(numberRowAvailability(digitsOnShift(dead())), {
		digits: '',
		symbols: 'already_symbols_first'
	});
	const incomplete = { digits: 'incomplete', symbols: 'incomplete' };
	const edges = keys({ plain: ['`', '-', '='], shift: ['~', '_', '+'] });
	for (const [position, value] of MALFORMED.entries()) {
		const label = `malformed level ${position}`;
		assert.deepEqual(numberRowAvailability(digitsOnShift(value)), incomplete, label);
		const flipped = digitsOnShift(value).map(({ plain, shift }) => ({
			plain: shift,
			shift: plain
		}));
		assert.deepEqual(numberRowAvailability(flipped), incomplete, label);
		for (const level of ['plain', 'shift']) {
			const broken = [edges[0], edges[1], { ...edges[2], [level]: value }];
			assert.equal(edgesAvailability(broken, 'digits'), 'edges_incomplete', label);
		}
	}
	const nothing = { digits: 'no_digits', symbols: 'no_digits' };
	assert.deepEqual(numberRowAvailability(DIGITS.map(() => null)), nothing);
	assert.equal(edgesAvailability([null, null, null], 'digits'), 'edges_incomplete');
});

test('a dead key showing a digit is a symbol, and differs from the text it shows', () => {
	const shown = DIGITS.map((digit) => ({ plain: dead({ Text: digit }), shift: text(digit) }));
	assert.equal(numberRowAvailability(shown).digits, '');
	const edge = { plain: dead(), shift: text('^') };
	assert.equal(edgesAvailability([edge, edge, edge], 'digits'), '');
	const same = { plain: dead(), shift: dead() };
	assert.equal(edgesAvailability([edge, edge, same], 'digits'), 'edges_same');
});

test('one differing key is enough to mix the row, wherever it is', () => {
	for (const position of DIGITS.keys()) {
		const row = digitsOnShift(text('&'));
		row[position] = { plain: text(DIGITS[position]), shift: text('&') };
		assert.deepEqual(numberRowAvailability(row), { digits: 'mixed', symbols: 'mixed' });
	}
});

test('the policy needs the ten digit keys and the three edge keys', () => {
	const ten = digitsOnShift(text('&'));
	for (const levels of [ten.slice(1), [...ten, ten[0]], { length: 10 }, null])
		assert.throws(() => numberRowAvailability(levels), {
			message: 'The number-row availability needs the ten digit keys.'
		});
	const three = ten.slice(0, 3);
	for (const edges of [three.slice(1), [...three, three[0]], { length: 3 }, null])
		assert.throws(() => edgesAvailability(edges, 'digits'), {
			message: 'The edge-key availability needs the three edge keys.'
		});
	for (const ordering of [...POLICY.invalid_modes, 'native'])
		assert.equal(edgesAvailability(three, ordering), 'no_ordering');
});

// ================================
// ======= 2/ Rows Policy =========
// ================================

test('the registry gives the shared rows, left to right', () => {
	assert.deepEqual([...ROW_IDS], Object.keys(ROWS.rows));
	assert.deepEqual(rowKeys(readShared('layouts/data/keycodes/physical_keys.json')), ROWS.rows);
});

test('a row holds only the alphanumeric keys typing a character on the ISO board', () => {
	const key = (row, col, fields = {}) => ({
		kind: 'key',
		group: 'alphanumeric',
		geometry: { iso: { row, col } },
		...fields
	});
	const registry = {
		keys: {
			Third: key(1, 3),
			First: key(1, 1, { ahk_send: null }),
			Second: key(1, 2, { ahk_send: '' }),
			Last: key(4, 1),
			Named: key(1, 4, { ahk_send: 'Tab' }),
			Modifier: key(1, 5, { kind: 'modifier' }),
			Keypad: key(1, 6, { group: 'numpad' }),
			Function: key(0, 1),
			SpaceRow: key(5, 1),
			AnsiOnly: key(1, 7, { geometry: { ansi: { row: 1, col: 7 } } }),
			Nowhere: key(1, 8, { geometry: undefined }),
			TextRow: key('2', 1),
			Missing: null,
			Callable: Object.assign(() => {}, key(1, 9)),
			Word: 'KeyA'
		}
	};
	assert.deepEqual(rowKeys(registry), {
		number_row: ['First', 'Second', 'Third'],
		top_row: [],
		home_row: [],
		bottom_row: ['Last']
	});
	for (const broken of [null, undefined, {}, { keys: null }, { keys: 'KeyA' }])
		assert.throws(() => rowKeys(broken), {
			message: 'The layout rows need the physical-key registry.'
		});
});

test('every shared switch set emulates the shared rows, and bad ones are refused', () => {
	for (const { id, layout, emulated } of ROWS.switches)
		for (const row of ROW_IDS)
			assert.equal(emulatesRow(layout, row), emulated[row], `${id} ${row}`);
	const messages = {
		unknown_row: 'Unknown layout row: space_row',
		missing_switch: 'The layout row switch emulate_number_row is not a boolean.',
		string_switch: 'The layout row switch emulate_number_row is not a boolean.'
	};
	assert.deepEqual(ROWS.invalid.map((vector) => vector.id).sort(), Object.keys(messages).sort());
	for (const { id, layout, row } of ROWS.invalid)
		assert.throws(() => emulatesRow(layout, row), { message: messages[id] }, id);
	const settings = Object.assign(() => {}, { emulate_top_row: true });
	for (const layout of [null, undefined, 'all', settings])
		assert.throws(() => emulatesRow(layout, 'top_row'), {
			message: 'The layout row switch emulate_top_row is not a boolean.'
		});
});
