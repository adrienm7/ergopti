// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-button-focus.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — The Focus on a Button That Changes the Layout
 * DESCRIPTION:
 * Undo, « Save this version », « Restore » and « Duplicate » pressed from the
 * keyboard: the focus stays on the button, or on its counterpart once redrawn.
 * Each first left whatever had the focus, to keep a text being typed, buttons
 * included: a keyboard user started again from the top of the page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');

test('a button that changes the layout keeps the focus', async () => {
	const page = await openSource(layer('base', [], 'KeyA = { text = "a" }'));
	await typeOnKey(page, 'KeyA', 'b');
	await typeOnKey(page, 'KeyA', 'c');
	await typeOnKey(page, 'KeyA', 'd');
	await page.openTool('versions');
	for (const button of [
		'#le-undo',
		'#le-undo',
		'#le-redo',
		'#le-version-save',
		'#le-version-restore-0',
		'[data-duplicate-tab="0"]'
	]) {
		page.click(button);
		await page.settle();
		assert.equal(page.active, page.get(button), button);
	}
});

test('a list or a box keeps the focus when a screen reader presses such a button', async () => {
	const page = await openSource(layer('base', [], 'KeyA = { text = "a" }'));
	await typeOnKey(page, 'KeyA', 'b');
	await page.openTool('versions');
	page.click('#le-version-save');
	for (const control of ['#le-scope', '#le-function-row'])
		for (const button of ['#le-version-save', '#le-version-restore-0', '#le-undo']) {
			page.get(control).focus();
			// Pressed without moving the focus to the button.
			page.fire(button, 'click');
			assert.equal(page.active, page.get(control), `${control} ${button}`);
		}
});
