// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-kind-fields.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, the Fields of a Repeat and a Magic Key
 * DESCRIPTION:
 * Each field of a repeat or magic key is named by its own label, and the button
 * that creates a table without a key says so and submits nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { onKey } = require('../lib/mutation-layout-editor-keys.cjs');

/** Asserts that the label of a field shows the given locale text. */
function labelled(page, id, key) {
	const label = page.get(`label[for="${id}"]`);
	const text = page.t(`layout_editor.${key}`);
	assert.ok(text.length > 0 && label.textContent.startsWith(text), `${id}: ${label.textContent}`);
	assert.ok(page.get(`#${id}`));
}

test('a repeat key names what it repeats and its own text', async () => {
	const page = await onKey('Tab');
	page.choose('#le-kind', 'repeat');
	labelled(page, 'le-repeat', 'context.repeat_label');
	labelled(page, 'le-repeat-own-text', 'context.repeat_own_text');
});

test('a magic key names its table and its own text, and offers a table without a key', async () => {
	const page = await onKey('Tab');
	page.choose('#le-kind', 'magic');
	labelled(page, 'le-magic-table', 'magic.table_label');
	labelled(page, 'le-magic-own-text', 'magic.own_text');
	const add = page.get('#le-magic-table-add');
	assert.equal(add.getAttribute('type'), 'button');
	assert.equal(add.getAttribute('class'), 'le-context-target');
	assert.equal(add.textContent, page.t('layout_editor.magic.table_add'));
});
