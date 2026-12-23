// tools/test/browser/hotstring-editor-selection.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Selected Text
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * hands it the text that was selected when the shortcut was pressed: all of it
 * is in the replacement of a new hotstring, as literal text, with the caret in
 * the trigger; a form in progress and a library without a section keep the text
 * as a draft; a text over the limit is refused in words. The word at the caret,
 * or else the last word typed, which takes its place when nothing was selected,
 * only fills a free form. The limit is the one the drivers read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { checkEditor, sent, FORM_FOCUS_SETTLE_MS } = require('../lib/hotstring-editor-browser.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const TEXT = 'Dear {name},\r\n\n\tyes\n';
const SPELLED = 'Dear {{}name{}},{Enter}{Enter}{Tab}yes{Enter}';

/** Opens the editor on a selected text, as every driver does. */
const select = (page, fields) =>
	page.evaluate(
		(intent) => window.openIntent(intent),
		Object.assign({ kind: 'create', trigger: '', output: '', source: 'selection' }, fields)
	);

const output = (page) =>
	page.evaluate(() => serializeEditor(document.getElementById('e-out'), false));
const focused = (page) => page.evaluate(() => document.activeElement.id);
const answerStore = (page, result) => page.evaluate((value) => window.editorStore(value), result);
const message = (page) => page.locator('#msg-modal.on #msg-text').textContent();
const drafts = (page) => page.locator('#drafts-list .draft-open').allTextContents();

/** A form with another result, or a ticked Template box: the selection stays text. */
async function checkTemplateForm(page, label) {
	// Another result makes the form a template: the braces of the selection stay text.
	await select(page, { output: TEXT });
	await page.click('#results-add');
	assert.equal(
		await page.evaluate(() => readEntryForm().output),
		'Dear {{name}},{enter}{enter}{tab}yes{enter}',
		`${label}: literal in a template too`
	);
	await page.fill('#result-0', 'Hi');
	assert.deepEqual(
		await page.evaluate(() => readEntryForm().alternatives),
		['Hi'],
		'the selection is the first result only'
	);
	await page.click('#result-remove-0');

	// A template begun by hand is not free: a word is not proposed there, and
	// the selection waits as a draft.
	assert.ok(await page.locator('#cb-template').isChecked());
	const before = await page.evaluate(() => readEntryForm());
	assert.equal(await select(page, { output: 'word', source: 'word' }), false);
	assert.deepEqual(await page.evaluate(() => readEntryForm()), before, `${label}: left as it was`);
	await select(page, { output: '{date}' });
	assert.match(await message(page), /kept as a draft/);
	assert.equal((await drafts(page)).length, 2);
	await page.click('#msg-modal button');
	await page.click('#entry-modal .modal-foot .btn-s');
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	await select(page, { output: 'selected' });
}

/** The selected text in a free form, over a form in progress, and over the limit. */
async function checkSelection(page, label) {
	assert.equal(await select(page, { output: TEXT }), true);
	await page.locator('#entry-modal.on').waitFor();
	assert.equal(await output(page), SPELLED, `${label}: the whole text, literal`);
	await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
	assert.equal(await focused(page), 'e-trig', `${label}: the caret is in the trigger`);
	assert.equal(await page.locator('#clip-source').textContent(), 'Filled with the selected text.');
	assert.equal(await page.textContent('#form-status'), 'Filled with the selected text.');
	assert.deepEqual(await sent(page, 'new_clipboard'), [], 'the clipboard is not asked');

	// A form in progress stays as it is.
	await page.keyboard.type('sig');
	await select(page, { output: 'another text' });
	assert.match(await message(page), /kept as a draft/);
	assert.equal(await output(page), SPELLED, `${label}: the form in progress is untouched`);
	assert.deepEqual(await drafts(page), ['another text']);
	assert.match((await sent(page, 'store_write')).at(-1).content, /another text/);
	await page.click('#msg-modal button');
	await page.click('#entry-modal .modal-foot .btn-s');

	// What the clipboard filled is not the user's: the selection takes its place.
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	await page.evaluate(() => window.newEntryClipboard({ ok: true, text: 'copied' }));
	await select(page, { output: 'selected' });
	assert.equal(await output(page), 'selected', `${label}: the selection wins over the clipboard`);
	assert.equal((await drafts(page)).length, 1, 'no draft for a form nobody began');

	await checkTemplateForm(page, label);

	// Over the limit: said, and nothing is cut.
	await page.click('#clip-clear');
	await select(page, { too_long: true });
	assert.match(await page.locator('#clip-source').textContent(), /longer than 20,000 characters/);
	assert.equal(await output(page), '', `${label}: nothing is added`);
	assert.ok(await page.locator('#clip-clear').isHidden(), 'there is nothing to empty');
	await page.click('#entry-modal .modal-foot .btn-s');
}

/** The word at the caret or the last one typed, and what it leaves alone. */
async function checkWord(page, label, source, filled) {
	// A proposal that one key removes and nothing keeps.
	const word = { source, output: 'aujourd’hui' };
	const kept = (await drafts(page)).length;
	const saves = (await sent(page, 'save')).length;
	assert.equal(await select(page, word), true);
	await page.locator('#entry-modal.on').waitFor();
	assert.equal(await output(page), 'aujourd’hui');
	assert.equal(await page.locator('#clip-source').textContent(), filled);
	await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
	assert.equal(await focused(page), 'e-trig');
	await page.keyboard.press('Escape');
	assert.equal(await page.locator('.overlay.on').count(), 0, `${label}: Escape, no question asked`);
	assert.equal((await drafts(page)).length, kept, 'no draft');
	assert.equal((await sent(page, 'save')).length, saves, 'nothing saved');

	// It never disturbs a form in progress.
	await page.click('.btn-add');
	await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
	await page.keyboard.type('sig');
	assert.equal(await select(page, word), false);
	assert.equal(await output(page), '', `${label}: the form in progress is untouched`);
	assert.equal(await page.locator('.overlay.on').count(), 1, 'no message');
	assert.equal((await drafts(page)).length, kept);
}

/** Nothing to propose: an empty form, ready to type in. */
async function checkEmpty(page, label) {
	assert.equal(await select(page, { source: 'none' }), true);
	await page.locator('#entry-modal.on').waitFor();
	await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
	assert.equal(await focused(page), 'e-trig', `${label}: the caret is in the trigger`);
	assert.equal(await output(page), '', `${label}: nothing in the replacement`);
	assert.ok(await page.locator('#clip-note').isHidden(), 'no source is named');
	assert.deepEqual(await sent(page, 'new_clipboard'), [], 'the clipboard is not asked');
}

/** A text no form can take. */
async function checkKeptAside(openEditor, label) {
	// Without a section, and before the host has read the drafts' file.
	const empty = await openEditor();
	await empty.evaluate(() => {
		D.sections = [];
	});
	await select(empty, { output: 'kept for later' });
	assert.deepEqual(await drafts(empty), [], 'the file is not read yet');
	await answerStore(empty, { ok: true, content: '' });
	assert.match(await message(empty), /kept as a draft/);
	assert.deepEqual(await drafts(empty), ['kept for later']);

	// A drafts' file that cannot be read: the page says the text is not kept.
	const unreadable = await openEditor();
	await answerStore(unreadable, { ok: false, content: '' });
	await unreadable.click('#msg-modal button');
	await unreadable.evaluate(() => {
		D.sections = [];
	});
	await select(unreadable, { output: 'lost' });
	assert.match(await message(unreadable), /could not be added/);
	assert.deepEqual(await sent(unreadable, 'store_write'), [], `${label}: the file is left alone`);
}

/** The limits and the help. */
async function checkLimits(page) {
	// The drivers refuse at the limit the page names, and the help says both limits.
	const constants = fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'core/timing/data/constants.toml'),
		'utf8'
	);
	const limit = Number(/^editor_selection_max_chars = (\d+)$/m.exec(constants)[1]);
	assert.equal(await page.evaluate(() => SELECTED_TEXT.MAX_CHARS), limit);
	const help = await page.locator('#new-entry-text').textContent();
	assert.match(help, /20,000.*5,000/s);
	assert.match(
		await page.locator('#new-entry-word').textContent(),
		/word at the cursor.*last word typed/
	);
}

checkEditor('selected text', async ({ openEditor, label }) => {
	const page = await openEditor();
	await answerStore(page, { ok: true, content: '' });
	await checkSelection(page, label);
	await checkWord(page, label, 'word', 'Filled with the word at the cursor.');
	const typed = await openEditor();
	await answerStore(typed, { ok: true, content: '' });
	await checkWord(typed, label, 'typed', 'Filled with the last word typed.');
	const blank = await openEditor();
	await answerStore(blank, { ok: true, content: '' });
	await checkEmpty(blank, label);
	await checkKeptAside(openEditor, label);
	await checkLimits(page);
});
