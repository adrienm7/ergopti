// tools/test/browser/hotstring-editor-clipboard.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Clipboard Prefill
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks the form of a new hotstring: it asks the host for the clipboard only
 * when the user opens it, takes the text literally, says where it came from,
 * empties in one click, and never replaces what was typed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { checkEditor, sent, FORM_FOCUS_SETTLE_MS } = require('../lib/hotstring-editor-browser.cjs');

/** The host's clipboard answer. */
const answer = (page, result) => page.evaluate((value) => window.newEntryClipboard(value), result);

const output = (page) =>
	page.evaluate(() => serializeEditor(document.getElementById('e-out'), false));

checkEditor('clipboard prefill', async ({ openEditor, label }) => {
	const page = await openEditor();
	assert.deepEqual(await sent(page, 'new_clipboard'), [], `${label}: opening asks nothing`);

	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	assert.deepEqual(await sent(page, 'new_clipboard'), [{ max_chars: 5000 }]);
	assert.equal(await answer(page, { ok: true, text: 'Dear {name},\r\n\tyes\n' }), true);
	assert.equal(await output(page), 'Dear {{}name{}},{Enter}{Tab}yes', `${label}: literal text`);
	assert.ok(await page.locator('#clip-note').isVisible(), `${label}: the source is said`);
	assert.equal(await answer(page, { ok: true, text: 'again' }), false, 'one answer per form');

	await page.click('#clip-clear');
	assert.equal(await output(page), '', `${label}: one click empties the field`);
	assert.ok(await page.locator('#clip-note').isHidden());
	assert.equal(
		await page.evaluate(() => document.activeElement.id),
		'e-out',
		`${label}: the focus goes to the emptied field`
	);
	await page.click('#entry-modal .modal-foot .btn-s');

	// A concealed or refused clipboard leaves the form as it always was.
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	assert.equal(await answer(page, { ok: false, reason: 'concealed' }), false);
	assert.equal(await output(page), '');
	assert.ok(await page.locator('#clip-note').isHidden());
	await page.click('#entry-modal .modal-foot .btn-s');

	// A late answer never replaces what was typed.
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	// The form moves the focus to the trigger once more, 80 ms after it opens.
	await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
	await page.click('#e-out');
	await page.keyboard.type('mine');
	assert.equal(await answer(page, { ok: true, text: 'clipboard' }), false);
	assert.equal(await output(page), 'mine', `${label}: typed text stays`);
	await page.click('#entry-modal .modal-foot .btn-s');

	// A duplicate brings its own text and an edit asks nothing.
	const before = (await sent(page, 'new_clipboard')).length;
	await page.locator('.trig-lbl').first().focus();
	await page.keyboard.press('Control+d');
	await page.locator('#entry-modal.on').waitFor();
	assert.equal((await sent(page, 'new_clipboard')).length, before);
});
