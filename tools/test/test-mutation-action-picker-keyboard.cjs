// tools/test/test-mutation-action-picker-keyboard.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker Keyboard and Pointer
 * DESCRIPTION:
 * The highlight the arrows and the pointer move, what the search field names to
 * a screen reader, Enter and Escape, and the focus the page takes on opening.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { loadPage } = require('./support/action-picker-page.cjs');

const open = (extra) => loadPage().init(extra);
const active = (page) => page.active().map((row) => row.dataset.id);
const named = (page) => page.el('search').getAttribute('aria-activedescendant');
const selected = (page) =>
	page
		.rows()
		.filter((row) => row.getAttribute('aria-selected') === 'true')
		.map((row) => row.dataset.id);

// ============================================================
// 1/ Arrows
// ============================================================

test('the highlight starts on the current action and is not yet named', () => {
	const page = open();
	assert.deepStrictEqual(active(page), ['lock']);
	assert.strictEqual(named(page), '');
	assert.strictEqual(page.document.activeElement, page.el('search'));
});

test('the arrows move one row at a time and wrap, skipping grayed rows', () => {
	const page = open();
	page.sent();
	assert.strictEqual(page.press('ArrowDown').defaultPrevented, true);
	assert.deepStrictEqual(active(page), ['none']);
	assert.deepStrictEqual(selected(page), ['none']);
	assert.strictEqual(named(page), page.row('none').id);
	assert.strictEqual(page.row('lock').getAttribute('aria-selected'), 'false');
	page.press('ArrowDown');
	assert.deepStrictEqual(active(page), ['type_text']);
	assert.strictEqual(page.press('ArrowUp').defaultPrevented, true);
	assert.deepStrictEqual(active(page), ['none']);
	page.press('ArrowUp');
	assert.deepStrictEqual(active(page), ['lock']);
	assert.deepStrictEqual(selected(page), ['lock']);
	page.press('ArrowUp');
	assert.deepStrictEqual(active(page), ['press_chord']);
});

test('an arrow from the search field names the row, from the list it does not', () => {
	for (const key of ['ArrowDown', 'ArrowUp']) {
		const page = open();
		page.press(key, { target: page.el('list') });
		assert.strictEqual(named(page), '', key);
		page.press(key, { target: page.el('search') });
		assert.strictEqual(named(page), page.active()[0].id, key);
	}
});

test('typing names the highlighted row, taking the focus again forgets it', () => {
	const page = open();
	page.typeInto('search', 'lock');
	assert.strictEqual(named(page), page.row('lock').id);
	page.el('btn-cancel').focus();
	page.el('search').focus();
	assert.strictEqual(named(page), '');
	page.press('ArrowDown', { target: page.el('list') });
	assert.strictEqual(named(page), '');
});

test('the highlight scrolls into view', () => {
	const page = open();
	page.press('ArrowDown');
	assert.deepStrictEqual(page.row('none').scrolls, ['{"block":"nearest"}']);
});

test('the arrows do nothing when no row can be picked', () => {
	const page = open();
	page.typeInto('search', 'zzz');
	for (const key of ['ArrowDown', 'ArrowUp']) {
		assert.strictEqual(page.press(key).defaultPrevented, true);
		assert.strictEqual(named(page), '');
	}
	page.typeInto('search', 'sleep');
	page.press('ArrowDown');
	assert.deepStrictEqual(active(page), []);
});

// ============================================================
// 2/ Enter and Escape
// ============================================================

test('Enter confirms the highlighted row', () => {
	const page = open();
	page.sent();
	const event = page.press('Enter');
	assert.strictEqual(event.defaultPrevented, true);
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'lock' }]);
	page.press('ArrowDown');
	page.press('Enter');
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'none' }]);
});

test('Enter does nothing when nothing matches', () => {
	const page = open();
	page.sent();
	page.typeInto('search', 'zzz');
	assert.strictEqual(page.press('Enter').defaultPrevented, true);
	assert.deepStrictEqual(page.sent(), []);
});

test('Enter on a button is left to the button', () => {
	const page = open();
	page.sent();
	const event = page.press('Enter', { target: page.el('btn-cancel') });
	assert.strictEqual(event.defaultPrevented, false);
	assert.deepStrictEqual(page.sent(), []);
});

test('Escape cancels once, another key does nothing', () => {
	const page = open();
	page.sent();
	assert.strictEqual(page.press('a').defaultPrevented, false);
	assert.deepStrictEqual(page.sent(), []);
	assert.strictEqual(page.press('Escape').defaultPrevented, true);
	assert.deepStrictEqual(page.sent(), [{ action: 'cancel' }]);
});

test('a key of an input method composition is left to it', () => {
	const page = open();
	page.sent();
	page.press('Escape', { isComposing: true });
	page.press('Enter', { keyCode: 229 });
	assert.deepStrictEqual(page.sent(), []);
});

// ============================================================
// 3/ Pointer
// ============================================================

test('the pointer moves the highlight onto the row under it', () => {
	const page = open();
	page.row('press_key').querySelector('.row-label').dispatch('mousemove', {});
	assert.deepStrictEqual(active(page), ['press_key']);
	assert.deepStrictEqual(selected(page), ['press_key']);
	page.row('press_key').dispatch('mousemove', {});
	assert.strictEqual(page.row('press_key').scrolls.length, 1);
});

test('the pointer over a grayed row, a heading or nothing moves nothing', () => {
	const page = open();
	page.row('sleep').dispatch('mousemove', {});
	page.headings()[0].dispatch('mousemove', {});
	page.el('list').dispatch('mousemove', {});
	assert.deepStrictEqual(active(page), ['lock']);
	assert.deepStrictEqual(selected(page), ['lock']);
});

test('the arrows carry on from the row the pointer chose', () => {
	const page = open();
	page.row('type_text').dispatch('mousemove', {});
	page.press('ArrowDown');
	assert.deepStrictEqual(active(page), ['backspace']);
});

test('the pointer reaches the first row', () => {
	const page = open();
	page.row('none').dispatch('mousemove', {});
	assert.deepStrictEqual(active(page), ['none']);
});

// ============================================================
// 4/ Focus on opening
// ============================================================

test('the focus is asked again only if nothing holds it', () => {
	const page = open();
	assert.deepStrictEqual(
		page.timers.map((t) => t.delay),
		[60]
	);
	const retry = page.timers[0].run;
	const { document } = page;
	for (const lost of [document.body, null]) {
		document.activeElement = lost;
		retry();
		assert.strictEqual(document.activeElement, page.el('search'));
	}
	page.el('btn-cancel').focus();
	retry();
	assert.strictEqual(document.activeElement, page.el('btn-cancel'));
});
