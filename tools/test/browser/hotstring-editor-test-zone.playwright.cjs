// tools/test/browser/hotstring-editor-test-zone.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Test Zone, Spaces and List Keyboard
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks three things the editor lacked:
 * 1. the test zone fires the hotstring as the form stands, before saving: an
 *    « at once » trigger on its last character, any other one on an end
 *    character it keeps, never inside a word for a word entry;
 * 2. a non-breaking space and a narrow one are marked in the list and in the
 *    output field, and the field still saves the exact characters;
 * 3. the list moves with Up, Down, Home and End, deletes with Delete after the
 *    confirmation and duplicates with Ctrl+D into a form with an empty trigger.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { checkEditor, sent, saveForm } = require('../lib/hotstring-editor-browser.cjs');

const NBSP = '\u00A0';
const NNBSP = '\u202F';

/** Opens the editor on a small library of its own. */
async function openLibrary(openEditor) {
	const page = await openEditor();
	// This library takes the place of the fixture's own.
	await page.evaluate(
		({ nbsp, nnbsp }) => {
			const entry = (trigger, output, flags) => ({
				trigger,
				output,
				is_word: true,
				auto_expand: false,
				is_case_sensitive: false,
				final_result: false,
				...flags
			});
			window.initData({
				trigger_char: '★',
				star: '★',
				view: '',
				side_form: true,
				auto_close: false,
				default_priority: 50,
				open_mode: 'menu',
				platform: 'linux',
				sections: [
					{
						name: 'perso',
						description: 'Perso',
						_exp: true,
						entries: [
							entry('aa', 'Alpha'),
							entry('bb', 'Prix' + nbsp + ': 10' + nnbsp + '€'),
							entry('cc', 'Gamma')
						]
					}
				]
			});
		},
		{ nbsp: NBSP, nnbsp: NNBSP }
	);
	await page.locator('.entry-row').first().waitFor();
	return page;
}

const saves = (page) => sent(page, 'save');

/** The marks of the non-breaking spaces in the list, then its keyboard. */
async function checkList(page, label) {
	// The marks in the list.
	const marks = await page.evaluate(() =>
		Array.from(document.querySelectorAll('.e-out .ws'), (m) => [m.dataset.glyph, m.title])
	);
	assert.deepEqual(
		marks,
		[
			['␣', 'Non-breaking space'],
			['˽', 'Narrow non-breaking space']
		],
		`${label}: both spaces are marked in the list`
	);

	// The list keyboard.
	await page.locator('.trig-lbl').first().focus();
	await page.keyboard.press('ArrowDown');
	assert.equal(await page.evaluate(() => document.activeElement.textContent), 'bb');
	await page.keyboard.press('End');
	assert.equal(await page.evaluate(() => document.activeElement.textContent), 'cc');
	await page.keyboard.press('Home');
	assert.equal(await page.evaluate(() => document.activeElement.textContent), 'aa');
	await page.keyboard.press('Delete');
	await page.locator('#confirm-modal.on').waitFor();
	await page.click('#confirm-ok');
	await page.locator('#confirm-modal:not(.on)').waitFor({ state: 'attached' });
	assert.deepEqual(
		await page.locator('.trig-lbl').allTextContents(),
		['bb', 'cc'],
		`${label}: Delete removes the row after the confirmation`
	);
	assert.equal(
		await page.evaluate(() => document.activeElement.textContent),
		'bb',
		`${label}: the focus goes to the next row`
	);
}

/** A duplicate, whose non-breaking spaces are marked and saved as they were. */
async function checkDuplicate(page, label, modifier) {
	await page.keyboard.press(`${modifier}+d`);
	await page.locator('#entry-modal.on').waitFor();
	assert.equal(await page.textContent('#e-trig'), '', `${label}: a duplicate has no trigger`);
	assert.equal(await page.locator('#e-out .ws').count(), 2, `${label}: marks in the field`);
	assert.equal(await page.locator('#trig-suggestions:not([hidden])').count(), 1);
	await page.click('#e-trig');
	await page.keyboard.type('pp');
	await saveForm(page);
	await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
	const saved = await page.evaluate(() => D.sections[0].entries.find((e) => e.trigger === 'pp'));
	assert.equal(saved.output, 'Prix' + NBSP + ': 10' + NNBSP + '€', `${label}: exact spaces kept`);
	assert.equal((await saves(page)).length, 2, `${label}: one save per change`);
}

/** The test zone, before anything is saved. */
async function checkTestZone(page, label) {
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	// The form puts the focus on the trigger a moment after it opens.
	await page.waitForFunction(
		() => document.activeElement && document.activeElement.id === 'e-trig'
	);
	await page.click('#e-trig');
	await page.keyboard.type('zz');
	await page.click('#e-out');
	await page.keyboard.type('Zeta');
	await page.click('#cb-auto');
	await page.click('#test-zone summary');
	await page.click('#test-input');
	await page.keyboard.type('xzz ');
	assert.equal(await page.inputValue('#test-input'), 'xzz ', `${label}: not inside a word`);
	await page.keyboard.type('zz ');
	assert.equal(await page.inputValue('#test-input'), 'xzz Zeta ', `${label}: fires on space`);
	assert.equal(await page.textContent('#test-status'), 'Expanded.');
	// « Expand at once » fires on the last trigger character.
	await page.click('#cb-auto');
	await page.click('#test-input');
	await page.keyboard.type('zz');
	assert.equal(await page.inputValue('#test-input'), 'xzz Zeta Zeta');
	assert.equal((await saves(page)).length, 0, `${label}: the test zone saves nothing`);
}

checkEditor('test zone, spaces and list keyboard', async ({ openEditor, label, modifier }) => {
	const page = await openLibrary(openEditor);
	await checkList(page, label);
	await checkDuplicate(page, label, modifier);
	await checkTestZone(await openLibrary(openEditor), label);
});
