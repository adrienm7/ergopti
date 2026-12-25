// packages/layout/generator/tests/common/unit/klc-layout.test.cjs

/**
 * ==============================================================================
 * MODULE: KLC Reader Layout Tests
 * DESCRIPTION:
 * Reads the key rows of hand-written KLC texts: the LAYOUT section with its
 * cells, scan codes and SGCap rows, and the LIGATURE section, each refusal with
 * its reason and its line.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { fromKlc } = require('../../../src/common/kbd-dll/klc.cjs');
const {
	klcLines,
	keysOf,
	modelRefuses,
	read,
	refused,
	refusedRow,
	text
} = require('./lib/klc-fixtures.cjs');

// ===================================
// ======= 1/ Layout rows ============
// ===================================

test('a short row is filled with no character up to the last shift state', () => {
	assert.deepEqual(keysOf(['1e\tA\t0\ta'], ['0', '1', '2'])[0].cells, [{ char: 97 }, null, null]);
});

test('a cell is four hex digits, one character, -1 or a dead key', () => {
	const layout = ['1e\tA\t12\t00E9\té\t@\t^@\t-1'];
	const columns = ['0', '1', '2', '6', '8'];
	const extra = ['DEADKEY\t005e', '0061\t00e2'];
	const [key] = read({ columns, layout, extra }).keys;
	assert.equal(key.attributes, 12);
	assert.deepEqual(key.cells, [
		{ char: 0xe9 },
		{ char: 0xe9 },
		{ char: 0x40 },
		{ dead: 0x5e },
		null
	]);
});

test('an unreadable cell is refused', () => {
	for (const cell of ['ab', '00411', '10041', '041', 'ab@', '004g'])
		refusedRow(`1e\tA\t0\t${cell}`, `unreadable cell ${cell}`);
});

test('a scan code is one or two hex digits', () => {
	assert.deepEqual(read({ layout: ['2\tA\t0\ta'] }).scancodes, [{ sc: 2, vk: 0x41 }]);
	assert.deepEqual(read({ layout: ['7E\tA\t0\ta'] }).scancodes, [{ sc: 0x7e, vk: 0x41 }]);
	for (const sc of ['100', '01e', 'g1', '1g', '-1'])
		refusedRow(`${sc}\tA\t0\ta`, `scan code ${sc}`);
});

test('an unknown virtual key, a bad Cap column or a long row is refused', () => {
	for (const vk of ['a', 'OEM_99', 'toString', '-1'])
		refusedRow(`1e\t${vk}\t0\ta`, `unknown virtual key ${vk}`);
	for (const cap of ['x1', '1x', '-1', 'sgcap'])
		refusedRow(`1e\tA\t${cap}\ta`, `Cap column ${cap}`);
	refusedRow('1e\tA', 'Cap column undefined');
	refusedRow('1e\tA\t0\ta\tA\tb', 'more cells than shift states');
});

test('a row moves a character key only when the standard table differs', () => {
	const layout = [
		'1e\tQ\t0\tq',
		'1f\tS\t0\ts',
		'36\tRSHIFT\t0',
		'47\tNUMPAD7\t0\t7',
		'53\tDECIMAL\t0\t.'
	];
	assert.deepEqual(read({ layout }).scancodes, [{ sc: 0x1e, vk: 0x51 }]);
});

// ===================================
// ======= 2/ SGCap rows =============
// ===================================

const SG = '29\tOEM_3\tSGCap\ta\tb';

test('an SGCap key takes the -1 row below it, filled to the last shift state', () => {
	for (const columns of [['0'], ['0', '1', '2']]) {
		const sg = '29\tOEM_3\tSGCap\ta';
		const keys = keysOf([sg, '-1\t-1', '1e\tA\t0\ta'], columns);
		assert.equal(keys.length, 2);
		assert.equal(keys[0].attributes, 2);
		assert.deepEqual(
			keys[0].caps_cells,
			columns.map(() => null)
		);
		assert.equal(keys[1].caps_cells, undefined);
	}
});

test('the Caps row holds its characters after its Cap column', () => {
	// The Swiss German u diaeresis key: Caps Lock types a capital, not Shift's e grave.
	const swiss = ['1a\tOEM_1\tSGCap\t00fc\t00e8', '-1\t-1\t0\t00dc\t00c8'];
	const caps = (columns) => keysOf(swiss, columns)[0].caps_cells;
	assert.deepEqual(caps(['0', '1']), [{ char: 0xdc }, { char: 0xc8 }]);
	assert.deepEqual(caps(['0', '1', '2']), [{ char: 0xdc }, { char: 0xc8 }, null]);
});

test('an unreadable cell of a Caps row is refused at that row', () => {
	const row = '-1\t-1\t0\tab';
	refused(klcLines({ layout: [SG, row] }), row, 'unreadable cell ab');
});

test('a -1 row is a Caps row only right after its SGCap key', () => {
	const row = '-1\t-1\t0\tc';
	refused(klcLines({ layout: [row] }), row, 'scan code -1');
	refused(klcLines({ layout: ['1e\tA\t0\ta', row] }), row, 'scan code -1');
	const second = '-1\t-1\t0\td';
	refused(klcLines({ layout: [SG, row, second] }), second, 'scan code -1');
});

test('the Caps row starts with -1 twice', () => {
	const notScan = '1e\t-1\t0\ta';
	refused(klcLines({ layout: [SG, notScan] }), notScan, 'unknown virtual key -1');
	const notVk = '-1\tA\t0\ta';
	refused(klcLines({ layout: [SG, notVk] }), notVk, 'scan code -1');
});

test('an SGCap key without its Caps row refuses the model', () => {
	modelRefuses(klcLines({ layout: [SG] }), 'kbd_sgcaps_row', 'keys[0].caps_cells');
});

// ===================================
// ======= 3/ Ligatures ==============
// ===================================

const ligature = (rows, layout = ['1e\tA\t0\t%%\t-1', '1f\tS\t0\ts']) =>
	klcLines({ layout, extra: ['LIGATURE', ...rows] });

test('a LIGATURE row fills the %% cell of its key and column', () => {
	const rows = ['A\t1\t0063\t0064', 'A\t0\t0061\t0062'];
	const [key] = fromKlc(text(ligature(rows, ['1e\tA\t0\t%%\t%%']))).keys;
	assert.deepEqual(key.cells, [{ ligature: [0x61, 0x62] }, { ligature: [0x63, 0x64] }]);
});

test('a LIGATURE row without its %% cell is refused at that row', () => {
	const cases = {
		'no such key': 'B\t0\t0061\t0062',
		'column past the row': 'A\t9\t0061\t0062',
		'negative column': 'A\t-1\t0061\t0062',
		'empty cell': 'A\t1\t0061\t0062',
		'character cell': 'S\t0\t0061\t0062'
	};
	for (const row of Object.values(cases))
		refused(ligature([row, 'A\t0\t0061\t0062']), row, 'LIGATURE without a %% cell');
	const twice = 'A\t0\t0063\t0064';
	refused(ligature(['A\t0\t0061\t0062', twice]), twice, 'LIGATURE without a %% cell');
});

test('a LIGATURE row needs a key name, an integer column and code units', () => {
	const bad = (row, reason) => refused(ligature([row]), row, reason);
	bad('nope\t0\t0061\t0062', 'unknown virtual key nope');
	for (const row of ['A\tx\t0061\t0062', 'A\t0.5\t0061\t0062', 'A']) bad(row, 'ligature column');
	bad('A\t0\t0061\tb', 'not a code unit: b');
});

test('a %% cell without a LIGATURE row is refused at its row', () => {
	const row = '1e\tA\t0\ta\t%%';
	refused(klcLines({ layout: ['1f\tS\t0\ts', row] }), row, '%% cell without a LIGATURE row');
});
