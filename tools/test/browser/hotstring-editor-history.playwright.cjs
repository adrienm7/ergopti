// tools/test/browser/hotstring-editor-history.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Undo and Redo
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks that every saved change is one step: Undo brings a deleted entry back
 * and saves the library as it was, Redo deletes it again, both buttons are
 * named after the step, and Ctrl+Z (Cmd+Z) undoes outside the text fields.
 * Before, a deleted hotstring was gone for good.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { checkEditor, sent } = require('../lib/hotstring-editor-browser.cjs');

const triggers = (page) => page.evaluate(() => D.sections[0].entries.map((e) => e.trigger));
const saves = async (page) => (await sent(page, 'save')).length;

checkEditor('undo and redo', async ({ openEditor, label, modifier }) => {
	const page = await openEditor();
	const before = await triggers(page);
	assert.equal(
		await page.getAttribute('#hs-undo', 'aria-disabled'),
		'true',
		`${label}: nothing to undo`
	);

	// Delete the first entry of the first section.
	await page.locator('.trig-lbl').first().focus();
	const deleted = await page.evaluate(() => document.activeElement.textContent);
	await page.keyboard.press('Delete');
	await page.locator('#confirm-modal.on').waitFor();
	await page.click('#confirm-ok');
	await page.locator('#confirm-modal:not(.on)').waitFor({ state: 'attached' });
	assert.equal((await triggers(page)).length, before.length - 1);
	assert.equal(await page.getAttribute('#hs-undo', 'aria-disabled'), 'false');
	assert.match(await page.getAttribute('#hs-undo', 'aria-label'), new RegExp('delete'));

	// Undo brings it back and saves the library as it was.
	const savedBefore = await saves(page);
	await page.click('#more-btn');
	await page.click('#hs-undo');
	assert.deepEqual(await triggers(page), before, `${label}: Undo restores the entry`);
	assert.equal(await saves(page), savedBefore + 1, `${label}: and saves it`);
	assert.match(
		await page.textContent('.hs-history-status'),
		new RegExp(deleted.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
	);

	// The menu stays open for the next step. Redo deletes it again; Ctrl+Z (Cmd+Z) outside a field undoes once more.
	await page.click('#hs-redo');
	assert.equal((await triggers(page)).length, before.length - 1, `${label}: Redo replays it`);
	await page.locator('#search-input').blur();
	await page.locator('body').click({ position: { x: 2, y: 400 } });
	await page.keyboard.press(`${modifier}+z`);
	assert.deepEqual(await triggers(page), before, `${label}: the shortcut undoes`);
});
