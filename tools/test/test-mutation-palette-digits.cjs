// tools/test/test-mutation-palette-digits.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Digit Key Tests
 * DESCRIPTION:
 * The modifier with a digit on the shipped hotstring palette: the modifier the
 * host binds, the physical key or the character, the labels on the keycaps
 * (the host's, the browser's layout map, else digits), and the keycaps lit
 * while the modifier is held.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./support/mutation-palette-page.cjs');

const ELEVEN = Array.from({ length: 11 }, (_, at) => ({
	id: 'm' + at,
	trigger: 'm' + at,
	output: 'row ' + at,
	category: 'c',
	category_label: 'C'
}));
/** A page listing eleven results. */
function opened(keys, options) {
	const it = load(options);
	it.open({ entries: ELEVEN, ...(keys && { keys }) });
	return it;
}
/** The labels of the keycaps drawn, row by row. */
const caps = (it) => it.rows().flatMap((row) => row.children.slice(3).map((cap) => cap.text));
const PLAIN = ['1', '2', '3', '4', '5', '6', '7', '8', '9'].map((digit) => 'Ctrl+' + digit);
/** Lets the layout map answer. */
const settled = () => new Promise((resolve) => setImmediate(resolve));

/** A browser whose layout names its digit row with `labels`. */
const keyboardOf = (labels) => ({
	getLayoutMap: () => Promise.resolve(new Map(labels))
});

// ======================================
// ===== 1) Which key inserts what =====
// ======================================

/** Which key inserts which row. */
function checkKeys() {
	for (let digit = 1; digit <= 9; digit += 1) {
		const it = opened();
		assert.equal(it.pageKey({ key: String(digit), ctrlKey: true }), true, 'the key is taken');
		assert.equal(it.last().id, 'm' + (digit - 1), `Ctrl+${digit} by its character`);
		const pad = opened();
		pad.pageKey({ key: 'x', code: 'Numpad' + digit, ctrlKey: true });
		assert.equal(pad.last().id, 'm' + (digit - 1), 'and by its physical key');
	}
	{
		const it = opened();
		assert.equal(it.pageKey({ key: 'c', code: 'KeyC', ctrlKey: true }), false, 'Ctrl+C copies');
		assert.equal(it.pageKey({ key: '1', code: 'Digit1' }), false, 'a digit alone is typed');
		assert.deepEqual(it.sent(), ['ready']);
	}
	{
		const it = opened({ modifier: 'meta', modifier_label: '⌘' });
		it.pageKey({ key: '2', ctrlKey: true, metaKey: false });
		assert.deepEqual(it.sent(), ['ready'], 'Ctrl is not the key bound here');
		it.pageKey({ key: '2', ctrlKey: false, metaKey: true });
		assert.equal(it.last().id, 'm1');
	}
	{
		const early = load();
		early.pageKey({ key: '1', ctrlKey: true });
		assert.equal(early.body.classList.contains('modifier-held'), false, 'no results yet');
		assert.deepEqual(early.sent(), ['ready']);
	}
}

// ====================================
// ===== 2) The lit keycaps =====
// ====================================

/** The keycaps lit while the modifier is held. */
function checkKeycaps() {
	{
		const it = opened();
		it.pageKey({ key: 'Control', ctrlKey: true });
		it.fireDocument('keyup', { key: 'a', ctrlKey: true });
		assert.equal(it.body.classList.contains('modifier-held'), true, 'still held');
		it.fireDocument('keyup', { key: 'Control', ctrlKey: false });
		assert.equal(it.body.classList.contains('modifier-held'), false);
		it.pageKey({ key: 'Control', ctrlKey: true });
		it.fireWindow('blur');
		assert.equal(it.body.classList.contains('modifier-held'), false, 'released elsewhere');
		assert.equal(it.last().action, 'cancel', 'leaving the window closes the palette');
	}
	{
		const early = load();
		early.fireWindow('blur');
		assert.deepEqual(early.sent(), ['ready'], 'nothing to close before the first state');
	}
}

// ================================
// ===== 3) Keycap labels =====
// ================================

/** What the keycaps read. */
async function checkLabels() {
	assert.deepEqual(caps(opened()), PLAIN, 'digits without any layout, on nine rows only');
	const hosted = ['&', 'é', '"', "'", '(', '-', 'è', '_', 'ç'];
	const keys = (digits) => ({ modifier: 'ctrl', modifier_label: '', digits });
	assert.deepEqual(caps(opened(keys(hosted))), hosted, 'the host knows the layout');
	const browser = keyboardOf([
		['Digit1', 'a'],
		['Digit2', ''],
		['Digit9', 'ç']
	]);
	{
		const it = opened(undefined, { keyboard: browser });
		await settled();
		const labels = [...PLAIN];
		labels[0] = 'Ctrl+A';
		labels[8] = 'Ctrl+Ç';
		assert.deepEqual(caps(it), labels, 'the browser map, a digit where it names nothing');
	}
	{
		const it = opened(keys(['only', 'two']), { keyboard: browser });
		await settled();
		assert.equal(caps(it)[0], 'A', 'an incomplete list from the host is not used');
	}
	{
		const refused = { getLayoutMap: () => Promise.reject(new Error('policy')) };
		const it = opened(undefined, { keyboard: refused });
		await settled();
		assert.deepEqual(caps(it), PLAIN, 'a refused map leaves the digits');
	}
	assert.deepEqual(caps(opened(undefined, { keyboard: {} })), PLAIN, 'an engine without a map');
}

(async () => {
	checkKeys();
	checkKeycaps();
	await checkLabels();
	console.log('PASS hotstring palette digit keys (modifier, keys, keycaps, layouts)');
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
