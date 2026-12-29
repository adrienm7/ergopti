// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-paste-bar.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, the File Buttons and What a Paste Keeps
 * DESCRIPTION:
 * What the save state and the file buttons beside the tabs say, how the paste
 * dialog is laid out, and what the tab left behind keeps when a text or a
 * single file is dropped.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { SAMPLES, blankPage, typeOnKey } = require('../lib/mutation-layout-editor-open-save.cjs');

const names = (page) => page.tabs().map((tab) => tab.name);

// ====================================
// ======= 1/ Beside the tabs =========
// ====================================

test('the save state is announced, and each file button says what it does', async () => {
	const page = await boot();
	assert.equal(page.get('#le-autosave').getAttribute('role'), 'status');
	const buttons = ['#le-tabs-export', '#le-tabs-import', '#le-tabs-paste'].map((selector) => [
		page.get(selector).getAttribute('type'),
		page.text(selector)
	]);
	assert.deepEqual(buttons, [
		['button', 'Export all'],
		['button', 'Import…'],
		['button', 'Paste a layout…']
	]);
});

// ====================================
// ======= 2/ The paste dialog ========
// ====================================

test('the paste dialog is styled, its label names the field and no button submits', async () => {
	const page = await blankPage();
	page.click('#le-tabs-paste');
	const classes = [
		'#le-paste-dialog',
		'#le-paste-help',
		'#le-paste-text',
		'#le-paste-refusal',
		'#le-paste-open'
	].map((selector) => page.get(selector).getAttribute('class'));
	assert.deepEqual(classes, [
		'le-paste-dialog',
		'le-paste-help',
		'le-paste-text',
		'le-paste-refusal',
		'le-primary'
	]);
	const dialog = page.get('#le-paste-dialog');
	assert.equal(dialog.querySelector('label').getAttribute('for'), 'le-paste-text');
	assert.equal(page.get('#le-paste-cancel').parentNode.getAttribute('class'), 'le-paste-actions');
	assert.equal(page.get('#le-paste-cancel').getAttribute('type'), 'button');
	assert.equal(page.get('#le-paste-open').getAttribute('type'), 'button');
});

// ====================================
// ======= 3/ What a drop keeps =======
// ====================================

test('the tab left by a dropped text keeps its unsaved mark', async () => {
	const page = await blankPage();
	await typeOnKey(page, 'KeyA', 'é');
	await page.drop(SAMPLES.rows);
	assert.deepEqual(names(page), ['My layout •', 'pasted']);
});

test('a name still being typed when a text is dropped stays with its layout', async () => {
	const page = await blankPage();
	await page.openTool('details');
	page.type('#le-name', 'Half typed', { change: false });
	// As a browser does: a changed field that loses the focus commits its value.
	const field = page.get('#le-name');
	field.addEventListener('blur', () => page.fire(field, 'change'));
	await page.drop(SAMPLES.rows);
	assert.deepEqual(names(page), ['Half typed •', 'pasted']);
});

test('a single dropped file opens in its own tab', async () => {
	const page = await blankPage();
	await page.drop([{ name: 'a.kb', content: SAMPLES.rows }]);
	assert.deepEqual(names(page), ['My layout', 'a']);
});

test('a drop that carries no text says nothing', async () => {
	const page = await blankPage();
	await page.drop('');
	assert.equal(page.message(), null);
	assert.deepEqual(names(page), ['My layout']);
});
