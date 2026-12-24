// tools/test/test-editor-mutation-composer-rows.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Number Row Tests
 * DESCRIPTION:
 * Holds composer_model.js to {editor}/docs/layout-option-emulation.md: which
 * number-row orderings a layout offers and what applying one changes.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written sources and key tables, so an expected layout can be
 *    checked against the documented rules by eye.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Composer,
	text,
	dead,
	DIGITS,
	DIGIT_CODES,
	EDGE_CODES,
	SYMBOLS,
	deadCell,
	source,
	cellsOf,
	tableOf,
	declare
} = require('./lib/editor-mutation-composer-build.cjs');

// ====================================
// ======= 1/ Number-row policy =======
// ====================================

const symbol = (index) => (index === 4 ? deadCell('s', 'x') : text(SYMBOLS[index]));
const digit = (index) => text(DIGITS[index]);
const nothing = () => null;
const row = (plain, shift) =>
	DIGITS.map((_, index) => ({ plain: plain(index), shift: shift(index) }));

for (const [plain, shift, digits, symbols] of [
	[symbol, digit, '', 'already_symbols_first'],
	[digit, symbol, 'already_digits_first', ''],
	[digit, digit, 'digits_on_both', 'digits_on_both'],
	[symbol, symbol, 'symbols_on_both', 'symbols_on_both'],
	[digit, nothing, 'incomplete', 'incomplete'],
	[digit, () => text(''), 'incomplete', 'incomplete'],
	[nothing, digit, 'incomplete', 'incomplete'],
	[() => ({}), digit, 'incomplete', 'incomplete'],
	[nothing, nothing, 'no_digits', 'no_digits'],
	[symbol, nothing, 'no_digits', 'no_digits'],
	[nothing, symbol, 'no_digits', 'no_digits'],
	// A digit on another digit's key is a character like any other.
	[digit, (index) => text(DIGITS[(index + 1) % 10]), 'already_digits_first', ''],
	[(index) => (index === 9 ? digit(9) : symbol(index)), digit, 'mixed', 'mixed']
])
	assert.deepEqual(Composer.rowAvailability(row(plain, shift)), { digits, symbols });

/** Asserts a refusal that names its reason. */
const throwsRow = (call, message) =>
	assert.throws(call, (error) => {
		assert.ok(error instanceof Composer.ComposerError, String(error));
		assert.equal(error.message, message);
		return true;
	});
for (const levels of [[], row(digit, symbol).slice(1), null, { length: 10 }])
	throwsRow(
		() => Composer.rowAvailability(levels),
		'The number-row availability needs the ten digit keys.'
	);

{
	const usable = { digits: '', symbols: 'already_symbols_first' };
	assert.deepEqual(Composer.rowEffective('digits', usable), { mode: 'digits', reason: '' });
	assert.deepEqual(Composer.rowEffective('symbols', usable), {
		mode: 'native',
		reason: 'already_symbols_first'
	});
	assert.deepEqual(Composer.rowEffective('native', usable), { mode: 'native', reason: '' });
	assert.deepEqual(Composer.rowEffective('unknown', usable), { mode: 'native', reason: '' });
	assert.deepEqual(Composer.rowEffective('symbols', { digits: 'x', symbols: '' }), {
		mode: 'symbols',
		reason: ''
	});
}

const edgePair = (plain, shift) => ({ plain, shift });
const GOOD_EDGE = edgePair(text('-'), text('_'));
const edgesWith = (pair) => [GOOD_EDGE, GOOD_EDGE, pair];
for (const edges of [[], [GOOD_EDGE], null, { length: 3 }])
	throwsRow(
		() => Composer.rowEdgesAvailability(edges, 'digits'),
		'The edge-key availability needs the three edge keys.'
	);
for (const [pair, expected] of [
	[GOOD_EDGE, ''],
	[edgePair(text('a'), text('a')), 'edges_same'],
	[edgePair(text('a'), null), 'edges_incomplete'],
	[edgePair(null, text('a')), 'edges_incomplete'],
	[edgePair(text(''), text('a')), 'edges_incomplete'],
	[edgePair(text('a'), {}), 'edges_incomplete'],
	[edgePair(deadCell('s', 'x'), deadCell('s', 'x')), 'edges_same'],
	[edgePair(deadCell('s', 'x'), deadCell('s', 'y')), ''],
	[edgePair(deadCell('s', 'x'), deadCell('t', 'x')), ''],
	[edgePair(deadCell('s', 'x'), text('a')), ''],
	[edgePair(text('a'), deadCell('s', 'x')), ''],
	// A dead key is not the character it also shows.
	[edgePair(text('^'), { ...deadCell('s', 'x'), text: '^' }), '']
])
	for (const ordering of ['digits', 'symbols'])
		assert.equal(
			Composer.rowEdgesAvailability(edgesWith(pair), ordering),
			expected,
			JSON.stringify(pair)
		);
for (const ordering of ['native', undefined])
	assert.equal(Composer.rowEdgesAvailability(edgesWith(GOOD_EDGE), ordering), 'no_ordering');

// =============================================
// ======= 2/ Number-row options applied =======
// =============================================

const ROW_CODES = DIGIT_CODES.concat(EDGE_CODES, ['KeyA']);
const ROW_TABLE = tableOf(ROW_CODES);
/** An AZERTY-like row: symbols on the base level, one of them a dead key. */
function rowSource() {
	const cells = {};
	DIGIT_CODES.forEach((code, index) => {
		const plain = index === 4 ? dead('d') : text(SYMBOLS[index]);
		cells[code] = cellsOf(plain, text(DIGITS[index]), text(`g${index}`));
	});
	cells.Backquote = cellsOf(text('²'), text('³'));
	cells.Minus = cellsOf(text('é'), text('É'));
	cells.Equal = cellsOf(text('='), text('+'));
	cells.KeyA = cellsOf(text('a'), text('A'));
	return source(cells, { actions: { d: { none: { output: '', next: 'd' } } } });
}
function composeRow(rows, { cells = {}, overrides, codes = ROW_CODES } = {}) {
	const one = rowSource();
	Object.assign(one.cells, cells);
	const declaration = declare({
		layers: { base: { source: 'one' }, shift: { source: 'one' }, altgr: { source: 'one' } }
	});
	if (rows) declaration.rows = rows;
	if (overrides) declaration.overrides = overrides;
	return Composer.compose(declaration, { one }, tableOf(codes));
}
const levelText = (layout, code, level) => {
	const cell = layout.keys[code][level];
	return cell && (cell.output === undefined ? cell.action : cell.output);
};
const levelsText = (layout, code) =>
	['base', 'shift', 'caps'].map((level) => levelText(layout, code, level));
const state = (order, reason, stored, applies, edges) => ({
	order,
	reason,
	edges: { stored, applies, reason: edges }
});

{
	const layout = composeRow({ order: 'digits', edges: true });
	assert.deepEqual(layout.rows, state('digits', '', true, true, ''));
	DIGIT_CODES.forEach((code, index) => {
		const was = index === 4 ? 'one__d' : SYMBOLS[index];
		assert.deepEqual(levelsText(layout, code), [DIGITS[index], was, DIGITS[index]], code);
		assert.equal(levelText(layout, code, 'altgr'), `g${index}`);
		// The chords keep the key's own base level; a dead one types nothing.
		assert.equal(levelText(layout, code, 'ctrl'), index === 4 ? null : was);
	});
	assert.deepEqual(levelsText(layout, 'Backquote'), ['³', '²', '³']);
	assert.deepEqual(levelsText(layout, 'Minus'), ['É', 'é', 'é'], 'Caps follows the new cased base');
	assert.deepEqual(levelsText(layout, 'Equal'), ['+', '=', '+']);
	assert.deepEqual(levelsText(layout, 'KeyA'), ['a', 'A', 'A'], 'another key is untouched');
	assert.equal(layout.actions.one__d.none.next, 'one__d', 'the dead cell keeps its machine');
}
for (const [rows, options, expected] of [
	[undefined, {}, state('native', '', false, false, '')],
	[{}, {}, state('native', '', false, false, '')],
	[{ order: 'native', edges: true }, {}, state('native', '', true, false, 'no_ordering')],
	[
		{ order: 'symbols', edges: false },
		{},
		state('native', 'already_symbols_first', false, false, '')
	],
	[
		{ order: 'symbols', edges: true },
		{},
		state('native', 'already_symbols_first', true, false, 'no_ordering')
	],
	[
		{ order: 'digits', edges: true },
		{ overrides: { base: { Digit3: '3' } } },
		state('native', 'mixed', true, false, 'no_ordering')
	],
	// A table without the whole row cannot take an ordering.
	[
		{ order: 'digits', edges: true },
		{ codes: ROW_CODES.filter((code) => code !== 'Digit0') },
		state('native', 'no_digits', true, false, 'no_ordering')
	],
	[
		{ order: 'digits', edges: true },
		{ codes: ROW_CODES.filter((code) => code !== 'Equal') },
		state('native', 'no_digits', true, false, 'no_ordering')
	],
	[
		{ order: 'digits', edges: false },
		{ codes: ROW_CODES.filter((code) => code !== 'Equal') },
		state('native', 'no_digits', false, false, 'no_ordering')
	]
]) {
	const layout = composeRow(rows, options);
	assert.deepEqual(layout.rows, expected, JSON.stringify(rows));
	assert.deepEqual(
		levelsText(layout, 'Digit1'),
		['&', '1', '&'],
		'a refused choice changes nothing'
	);
	assert.deepEqual(levelsText(layout, 'Minus'), ['é', 'É', 'É']);
}
for (const [rows, cells, expected] of [
	[{ order: 'digits', edges: false }, {}, state('digits', '', false, false, '')],
	[{ order: 'digits' }, {}, state('digits', '', false, false, '')],
	[
		{ order: 'digits', edges: true },
		{ Equal: cellsOf(text('='), null) },
		state('digits', '', true, false, 'edges_incomplete')
	],
	[
		{ order: 'digits', edges: true },
		{ Equal: cellsOf(text('='), text('=')) },
		state('digits', '', true, false, 'edges_same')
	]
]) {
	const layout = composeRow(rows, { cells });
	assert.deepEqual(layout.rows, expected);
	assert.deepEqual(levelsText(layout, 'Digit1'), ['1', '&', '1']);
	assert.deepEqual(levelsText(layout, 'Minus'), ['é', 'É', 'É'], 'the edges stay together');
}
{
	// A hand-made Caps cell, even an empty one, survives the exchange.
	const layout = composeRow(
		{ order: 'digits', edges: false },
		{ overrides: { caps: { Digit1: 'x', Digit2: null } } }
	);
	assert.deepEqual(levelsText(layout, 'Digit1'), ['1', '&', 'x']);
	assert.deepEqual(levelsText(layout, 'Digit2'), ['2', '~', null]);
	assert.deepEqual(levelsText(layout, 'Digit3'), ['3', '"', '3']);
}

console.log('test-editor-mutation-composer-rows: OK');
