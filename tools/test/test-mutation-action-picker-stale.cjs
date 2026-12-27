// tools/test/test-mutation-action-picker-stale.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker State Left Behind
 * DESCRIPTION:
 * What the page does with what an earlier step left on screen: a catalogue the
 * init refused part way, then a corrected one, and catalogues or stored values
 * a host should not send.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { loadPage, payload } = require('./support/action-picker-page.cjs');

const action = (id, extra = {}) => ({ type: 'action', id, label: id, ...extra });
const heading = (text) => ({ type: 'heading', level: 1, text });

/**
 * A page whose first init was refused at a preset with no action, then showed
 * the rows read before it, as the search field's first input renders them.
 */
function refused(items, overrides) {
	const page = loadPage();
	const broken = payload({ items: [...items, { type: 'preset' }], ...overrides });
	assert.throws(() => page.context.init(broken), {
		message: 'action picker preset needs its action and value'
	});
	page.typeInto('search', '');
	page.sent();
	return page;
}

// ============================================================
// 1/ A corrected catalogue after a refused one
// ============================================================

test('a corrected catalogue closes the editor opened on the refused one', () => {
	const page = refused([action('write', { parameter: 'text' })]);
	page.edit('write');
	assert.strictEqual(page.el('param').hidden, false);
	page.init({ items: [action('lock')] });
	assert.strictEqual(page.el('param').hidden, true);
	assert.strictEqual(page.el('list').hidden, false);
	assert.strictEqual(page.el('search-bar').hidden, false);
	page.context.saveParameter();
	assert.deepStrictEqual(page.sent(), []);
});

test('a corrected catalogue starts unfolded', () => {
	const items = [heading('Old'), action('a')];
	const page = refused(items);
	page.foldButton('Old').click();
	assert.strictEqual(page.row('a'), undefined);
	page.init({ items });
	assert.strictEqual(page.row('a').dataset.id, 'a');
	assert.strictEqual(page.foldButton('Old').getAttribute('aria-expanded'), 'true');
});

test('a contents entry whose heading is gone only closes the drawer', () => {
	const page = refused([action('a'), heading('Old')]);
	page.el('toc-btn').click();
	const entry = page.el('toc-inner').findAll((node) => node.textContent === 'Old')[1];
	page.init({ items: [action('a'), action('b'), action('c')] });
	entry.click();
	assert.strictEqual(page.el('toc').hidden, true);
	assert.deepStrictEqual(
		page.rows().map((row) => row.dataset.id),
		['none', 'a', 'b', 'c']
	);
});

// ============================================================
// 2/ Catalogues and stored values a host should not send
// ============================================================

test('a label that is not text is still listed', () => {
	const page = loadPage().init({ items: [action('a', { label: 5 })] });
	assert.deepStrictEqual(page.labels(), ['Nothing', '5']);
});

test('a grayed twin of an action stays unclickable', () => {
	const page = loadPage().init({ items: [action('a'), action('a', { disabled: true })] });
	page.sent();
	page.rows()[2].click();
	assert.deepStrictEqual(page.sent(), []);
	page.rows()[1].click();
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'a' }]);
});

/** The count selected when a stored prompt value opens its editor. */
function storedCount(parameterValue) {
	const page = loadPage().init({
		items: [action('p', { parameter: 'llm_prompt', parameterValue })],
		promptChoices: [{ value: 'basic', label: 'Basic' }],
		defaultCount: 3
	});
	page.edit('p');
	return page.el('param-count').value;
}

test('a translation value is read only with a target', () => {
	assert.strictEqual(storedCount('translate|2|'), '');
	assert.strictEqual(storedCount('translate|2|mutated'), '2');
});

test('a typed shortcut is read without the spaces around it', () => {
	const page = loadPage().init({ items: [action('s', { parameter: 'shortcut' })] });
	page.edit('s');
	page.sent();
	page.el('param-input').type(' ctrl+a ');
	page.el('param-save').click();
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 's', parameter: ' ctrl+a ' }]);
});
