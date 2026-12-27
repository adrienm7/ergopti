// tools/test/test-mutation-action-picker-browse.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker Search, Folding and Contents
 * DESCRIPTION:
 * How the user finds an action: the search by name and by other names, the fold
 * of a heading and its keyboard focus, and the table of contents.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { loadPage } = require('./support/action-picker-page.cjs');

const DEEP = [
	{ type: 'heading', level: 1, text: 'A' },
	{ type: 'action', id: 'a1', label: 'alpha one' },
	{ type: 'heading', level: 2, text: 'B' },
	{ type: 'action', id: 'b1', label: 'beta' },
	{ type: 'heading', level: 3, text: 'C' },
	{ type: 'action', id: 'c1', label: 'gamma' },
	{ type: 'heading', level: 2, text: 'D' },
	{ type: 'action', id: 'd1', label: 'delta' },
	{ type: 'heading', level: 1, text: 'E' },
	{ type: 'action', id: 'e1', label: 'epsilon' },
	{ type: 'heading', level: 5, text: 'F' },
	{ type: 'action', id: 'f1', label: 'zeta' }
];

const deep = (extra = {}) => loadPage().init({ items: DEEP, current: 'none', ...extra });
const words = (page) => page.headings().map((h) => h.textContent);
const ids = (page) => page.rows().map((r) => r.dataset.id);
const fold = (page, word) => page.foldButton(word).click();
const tocItems = (page) => page.el('toc-inner').findAll((n) => n.tagName === 'BUTTON');
const tocItem = (page, word) => tocItems(page).find((n) => n.textContent === word);

// ============================================================
// 1/ Search
// ============================================================

test('a search keeps the matches and the headings leading to them', () => {
	const page = deep();
	page.typeInto('search', '  GAMMA ');
	assert.deepStrictEqual(ids(page), ['c1']);
	assert.deepStrictEqual(words(page), ['A', 'B', 'C']);
	page.typeInto('search', 'delta');
	assert.deepStrictEqual(words(page), ['A', 'D']);
	page.typeInto('search', 'epsilon');
	assert.deepStrictEqual(words(page), ['E']);
	page.typeInto('search', 'zeta');
	assert.deepStrictEqual(words(page), ['E', 'F']);
	page.typeInto('search', 'beta');
	assert.deepStrictEqual(words(page), ['A', 'B']);
});

test('a search result can be a special row, with its sibling headings left out', () => {
	const page = deep();
	page.typeInto('search', 'nothing');
	assert.deepStrictEqual(ids(page), ['none']);
	assert.deepStrictEqual(words(page), []);
});

test('while searching a heading is plain text in the outline, not a button', () => {
	const page = deep();
	page.typeInto('search', 'gamma');
	const headings = page.headings();
	assert.deepStrictEqual(
		headings.map((h) => [
			h.className,
			h.style.paddingInlineStart,
			h.children[0].tagName.toLowerCase()
		]),
		[
			['heading-row heading lvl1 static', '8px', 'bdi'],
			['heading-row heading lvl2 static', '24px', 'bdi'],
			['heading-row heading lvl3 static', '40px', 'bdi']
		]
	);
	assert.strictEqual(headings[0].getAttribute('aria-expanded'), null);
});

test('a search ignores how an accented letter is composed', () => {
	const page = loadPage().init({ items: [{ type: 'action', id: 'x', label: 'Écran' }] });
	page.typeInto('search', 'e\u0301cr');
	assert.deepStrictEqual(ids(page), ['x']);
});

test('Backspace is found by what it does, no other action is', () => {
	const page = loadPage();
	page.context._i18n_strings = { 'dialog.action_picker.also_backspace': 'Delete backwards' };
	page.init();
	page.typeInto('search', 'backwards');
	assert.deepStrictEqual(ids(page), ['backspace']);
	assert.deepStrictEqual(page.labels(), ['Erase']);
});

test('without the page words only the label is searched', () => {
	const page = loadPage().init({ items: [{ type: 'action', id: 'backspace', label: undefined }] });
	page.typeInto('search', 'mutated');
	assert.deepStrictEqual(ids(page), []);
});

test('a search opens the folded headings without losing the folds', () => {
	const page = deep();
	fold(page, 'A');
	page.typeInto('search', 'gamma');
	assert.deepStrictEqual(ids(page), ['c1']);
	page.typeInto('search', '');
	assert.deepStrictEqual(ids(page), ['none', 'e1', 'f1']);
});

// ============================================================
// 2/ Folding
// ============================================================

test('folding a heading hides all it holds and nothing beside it', () => {
	const page = deep();
	fold(page, 'B');
	assert.deepStrictEqual(ids(page), ['none', 'a1', 'd1', 'e1', 'f1']);
	assert.deepStrictEqual(words(page), ['A', 'B', 'D', 'E', 'F']);
	const face = page.foldButton('B');
	assert.strictEqual(face.getAttribute('aria-expanded'), 'false');
	assert.strictEqual(face.className, 'heading lvl2 collapsed');
	assert.strictEqual(page.foldButton('A').className, 'heading lvl1');
	fold(page, 'B');
	assert.deepStrictEqual(ids(page), ['none', 'a1', 'b1', 'c1', 'd1', 'e1', 'f1']);
	assert.strictEqual(page.foldButton('B').getAttribute('aria-expanded'), 'true');
});

test('folding the first heading keeps its siblings and the special row', () => {
	const page = deep();
	fold(page, 'A');
	assert.deepStrictEqual(words(page), ['A', 'E', 'F']);
	assert.deepStrictEqual(ids(page), ['none', 'e1', 'f1']);
	fold(page, 'E');
	assert.deepStrictEqual(words(page), ['A', 'E']);
	assert.deepStrictEqual(ids(page), ['none']);
});

test('a folded heading stays folded inside a reopened one', () => {
	const page = deep();
	fold(page, 'C');
	fold(page, 'A');
	fold(page, 'A');
	assert.deepStrictEqual(ids(page), ['none', 'a1', 'b1', 'd1', 'e1', 'f1']);
});

test('the keyboard stays on the heading it folded', () => {
	const page = deep();
	const face = page.foldButton('B');
	face.focus();
	face.click();
	const after = page.foldButton('B');
	assert.notStrictEqual(after, face);
	assert.strictEqual(page.document.activeElement, after);
});

test('a fold made with the pointer does not move the keyboard', () => {
	const page = deep();
	page.el('search').focus();
	fold(page, 'B');
	assert.strictEqual(page.document.activeElement, page.el('search'));
});

// ============================================================
// 3/ Table of contents
// ============================================================

test('the contents button lists every heading by level and focuses the first', () => {
	const page = deep();
	page.el('toc-btn').click();
	assert.strictEqual(page.el('toc').hidden, false);
	assert.strictEqual(page.el('toc-btn').getAttribute('aria-expanded'), 'true');
	const items = page.el('toc-inner').children;
	assert.deepStrictEqual(
		items.map((li) => li.tagName),
		['LI', 'LI', 'LI', 'LI', 'LI', 'LI']
	);
	assert.deepStrictEqual(
		tocItems(page).map((a) => [a.textContent, a.type, a.className, a.style.paddingInlineStart]),
		[
			['A', 'button', 'toc-item lvl1', '10px'],
			['B', 'button', 'toc-item lvl2', '26px'],
			['C', 'button', 'toc-item lvl3', '42px'],
			['D', 'button', 'toc-item lvl2', '26px'],
			['E', 'button', 'toc-item lvl1', '10px'],
			['F', 'button', 'toc-item lvl4', '58px']
		]
	);
	assert.strictEqual(page.document.activeElement, tocItems(page)[0]);
});

test('the contents button closes the drawer and takes the focus back', () => {
	const page = deep();
	page.el('toc-btn').click();
	page.el('toc-btn').click();
	assert.strictEqual(page.el('toc').hidden, true);
	assert.strictEqual(page.el('toc-btn').getAttribute('aria-expanded'), 'false');
	assert.strictEqual(page.document.activeElement, page.el('toc-btn'));
	page.el('toc-btn').click();
	assert.strictEqual(tocItems(page).length, 6);
});

test('a catalogue without headings opens an empty drawer', () => {
	const page = loadPage().init({ items: [] });
	page.el('toc-btn').click();
	assert.strictEqual(page.el('toc').hidden, false);
	assert.strictEqual(tocItems(page).length, 0);
});

test('a contents entry opens the folds above it and goes to its heading', () => {
	const page = deep();
	fold(page, 'B');
	fold(page, 'A');
	page.typeInto('search', 'zeta');
	page.el('toc-btn').click();
	tocItem(page, 'C').click();
	assert.strictEqual(page.el('search').value, '');
	assert.strictEqual(page.el('toc').hidden, true);
	assert.strictEqual(page.el('toc-btn').getAttribute('aria-expanded'), 'false');
	assert.deepStrictEqual(ids(page), ['none', 'a1', 'b1', 'c1', 'd1', 'e1', 'f1']);
	const face = page.foldButton('C');
	assert.strictEqual(page.document.activeElement, face);
	assert.deepStrictEqual(face.parent.scrolls, ['{"block":"start"}']);
});

test('going to a folded heading keeps its own fold', () => {
	const page = deep();
	fold(page, 'A');
	page.el('toc-btn').click();
	tocItem(page, 'A').click();
	assert.deepStrictEqual(ids(page), ['none', 'e1', 'f1']);
	assert.strictEqual(page.document.activeElement, page.foldButton('A'));
});

test('going to a heading does not unfold its sibling', () => {
	const page = deep();
	fold(page, 'B');
	page.el('toc-btn').click();
	tocItem(page, 'D').click();
	assert.strictEqual(page.foldButton('B').getAttribute('aria-expanded'), 'false');
});

test('Escape closes the drawer before it cancels', () => {
	const page = deep();
	page.sent();
	page.el('toc-btn').click();
	const event = page.press('Escape');
	assert.strictEqual(event.defaultPrevented, true);
	assert.strictEqual(page.el('toc').hidden, true);
	assert.strictEqual(page.document.activeElement, page.el('toc-btn'));
	assert.deepStrictEqual(page.sent(), []);
	page.press('Escape');
	assert.deepStrictEqual(page.sent(), [{ action: 'cancel' }]);
});
