// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-key-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Named Keys in Accessible Names
 * DESCRIPTION:
 * A key that types no character and whose printed name is its code (Tab, F1)
 * still says that name: its cap shows only a sign, or nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

const spoken = (page, code) =>
	page.get(`#le-board [data-code="${code}"] .keyviz-button`).getAttribute('aria-label');

test('Tab and F1 say their printed name before their place', async () => {
	const page = await boot();
	assert.equal(spoken(page, 'Tab'), 'Tab, row 2, key 1');
	page.click('#le-function-row');
	assert.equal(spoken(page, 'F1'), 'F1, row 1, key 2');
});

test('a character key says its output alone, not its code', async () => {
	const page = await boot();
	assert.ok(spoken(page, 'KeyD').startsWith('e: row 3, key 4. '), spoken(page, 'KeyD'));
});
