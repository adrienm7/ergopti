// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-keys-history.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Undo and Redo
 * DESCRIPTION:
 * The two buttons of the editor's history: the step each one names, what they
 * give back, the sentence said after it and their keyboard shortcuts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const {
	onKey,
	mapping,
	applyMapping,
	undoStep
} = require('../lib/mutation-layout-editor-keys.cjs');

const name = (page, id) => page.get(`#${id}`).getAttribute('aria-label');

/** A page where Tab was just given « é ». */
async function edited(options) {
	const page = await onKey('Tab', options);
	page.check('#le-auto-case', false);
	applyMapping(page, 'text', { '#le-text': 'é' });
	return page;
}

// ===============================
// ======= 1/ The buttons ========
// ===============================

test('a fresh layout has nothing to take back or to redo', async () => {
	const page = await boot();
	assert.equal(page.get('#le-undo').disabled, true);
	assert.equal(page.get('#le-redo').disabled, true);
	assert.equal(name(page, 'le-undo'), 'Undo (Ctrl+Z, ⌘Z)');
	assert.equal(name(page, 'le-redo'), 'Redo (Ctrl+Y, Ctrl+Shift+Z, ⌘Y, ⇧⌘Z)');
	assert.equal(page.get('#le-undo').getAttribute('title'), name(page, 'le-undo'));
	assert.equal(page.get('#le-undo').getAttribute('aria-keyshortcuts'), 'Control+Z Meta+Z');
	assert.equal(page.text('#le-history-status'), '');
});

test('a host that names its system shows that system’s shortcuts alone', async () => {
	for (const [platform, keys] of [
		['windows', 'Ctrl+Z'],
		['linux', 'Ctrl+Z'],
		['macos', '⌘Z']
	]) {
		const page = await boot({ host: { platform } });
		assert.equal(name(page, 'le-undo'), `Undo (${keys})`, platform);
	}
});

test('each button names the step it takes and says what it did', async () => {
	const page = await edited();
	assert.equal(undoStep(page), 'change key Tab');
	assert.equal(page.get('#le-redo').disabled, true);
	assert.equal(page.text('#le-doc-state'), 'My layout (based on Ergopti) •');
	page.click('#le-undo');
	assert.equal(mapping(page, 'Tab'), undefined);
	assert.equal(page.text('#le-history-status'), 'Undone: change key Tab');
	assert.equal(page.get('#le-undo').disabled, true);
	assert.match(name(page, 'le-redo'), /^Redo: change key Tab \(/);
	page.click('#le-redo');
	assert.deepEqual(mapping(page, 'Tab'), { text: 'é' });
	assert.equal(page.text('#le-history-status'), 'Redone: change key Tab');
});

test('a new edit drops the sentence of the last undo', async () => {
	const page = await edited();
	page.click('#le-undo');
	applyMapping(page, 'text', { '#le-text': 'à' });
	assert.equal(page.text('#le-history-status'), '');
});

test('an undo after a save leaves the layout marked as changed', async () => {
	const page = await edited();
	page.click('#le-save');
	await page.settle();
	assert.equal(page.text('#le-doc-state'), 'My layout (based on Ergopti)');
	page.click('#le-undo');
	assert.equal(page.text('#le-doc-state'), 'My layout (based on Ergopti) •');
});

test('undo removing the layer shown falls back on the base layer', async () => {
	const page = await boot();
	await page.startFrom('blank');
	await page.selectKey('Tab');
	page.click('#le-layerbar [data-level="shift"]');
	assert.equal(page.text('#le-inspector h3'), 'On the layer shift (Every OS)');
	page.click('#le-undo');
	assert.equal(page.text('#le-inspector h3'), 'On the layer base (Every OS)');
});

// ===============================
// ======= 2/ Shortcuts ==========
// ===============================

test('Ctrl or Cmd with Z, Y and Shift+Z walk the history from anywhere', async () => {
	const page = await edited();
	for (const [undo, redo] of [
		[
			['z', { ctrl: true }],
			['y', { ctrl: true }]
		],
		[
			['z', { meta: true }],
			['z', { meta: true, shift: true }]
		]
	]) {
		page.document.activeElement.blur();
		assert.equal(page.press(null, ...undo).defaultPrevented, true);
		assert.equal(mapping(page, 'Tab'), undefined);
		assert.equal(page.press(page.key('Tab'), ...redo).defaultPrevented, true);
		assert.deepEqual(mapping(page, 'Tab'), { text: 'é' });
	}
});

test('a text field and a page outside the editor keep their own Ctrl+Z', async () => {
	const page = await edited();
	assert.equal(page.press('#le-text', 'z', { ctrl: true }).defaultPrevented, false);
	assert.deepEqual(mapping(page, 'Tab'), { text: 'é' });
	const outside = page.document.createElement('button');
	page.document.body.append(outside);
	outside.focus();
	assert.equal(page.press(null, 'z', { ctrl: true }).defaultPrevented, false);
	assert.deepEqual(mapping(page, 'Tab'), { text: 'é' });
});

test('a redo with nothing to redo changes nothing and says nothing', async () => {
	const page = await edited();
	page.document.activeElement.blur();
	page.press(null, 'y', { ctrl: true });
	assert.equal(page.text('#le-history-status'), '');
	assert.deepEqual(mapping(page, 'Tab'), { text: 'é' });
	page.press(null, 'z', { ctrl: true });
	page.press(null, 'z', { ctrl: true });
	assert.equal(page.text('#le-history-status'), 'Undone: change key Tab');
});
