// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-key-draft.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What Is Typed in the Key Editor Stays
 * DESCRIPTION:
 * A redraw of the same key of the same layout (a refused code point, a locate
 * with nothing to find, another palette block) keeps what was chosen and typed
 * but not applied. Another key starts from its own mapping.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { onKey } = require('../lib/mutation-layout-editor-keys.cjs');

const value = (page, selector) => page.get(selector).value;

/** KeyD chosen, a text typed in its field and not applied. */
async function typed() {
	const page = await onKey('KeyD');
	page.type('#le-text', 'draft');
	return page;
}

test('a refused code point keeps the typed text and the code point', async () => {
	const page = await typed();
	page.type('#le-codepoint', 'zz');
	const insert = page.t('layout_editor.palette.insert');
	page.click(page.$$('button').find((button) => button.textContent === insert));
	assert.equal(page.message().kind, 'error');
	assert.equal(value(page, '#le-text'), 'draft');
	assert.equal(value(page, '#le-codepoint'), 'zz');
});

test('a locate with nothing to search keeps the typed text', async () => {
	const page = await typed();
	page.click('#le-locate-run');
	assert.equal(page.message().kind, 'error');
	assert.equal(value(page, '#le-text'), 'draft');
});

test('another palette block keeps the typed text', async () => {
	const page = await typed();
	const block = page.get('#le-palette-block').options[1].value;
	page.choose('#le-palette-block', block);
	assert.equal(value(page, '#le-text'), 'draft');
});

test('a redraw keeps the kind chosen and its fields', async () => {
	const page = await onKey('KeyD');
	page.choose('#le-kind', 'key');
	page.choose('#le-send-key', 'F1');
	page.check('.le-checks input[value="shift"]', true);
	page.click('#le-copy');
	assert.equal(value(page, '#le-kind'), 'key');
	assert.equal(value(page, '#le-send-key'), 'F1');
	assert.equal(page.get('.le-checks input[value="shift"]').checked, true);
});

test('another key starts from its own mapping', async () => {
	const page = await typed();
	await page.selectKey('KeyF');
	assert.notEqual(value(page, '#le-text'), 'draft');
	await page.selectKey('KeyD');
	assert.equal(value(page, '#le-text'), 'e');
});

test('an applied change shows the mapping it made', async () => {
	const page = await typed();
	page.click('#le-apply');
	page.click('#le-undo');
	assert.equal(value(page, '#le-text'), 'e');
});
