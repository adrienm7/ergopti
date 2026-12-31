// tools/test/browser/hotstring-editor-confirm-cancel.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Confirmation Cancel
 * DESCRIPTION:
 * Opens the real personal hotstring editor (static/ as the hosts serve it) in
 * Chromium (WebView2, Windows) and WebKit (WKWebView and WebKitGTK, macOS and
 * Linux), each behind its driver family's bridge, and declines the warning a
 * duplicate trigger raises in every way a user can: a click on Cancel, Enter
 * and Space on the focused Cancel, Escape, and a click beside the dialog.
 * Each must close the warning, keep the entry form open with what the user
 * typed, add no row, and post no `save` to the host. Enter on the focused
 * Cancel used to run Redefine, saving the duplicate and closing the form.
 * The confirmation's OK path and the section form's Cancel are held too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { checkEditor, saveForm } = require('../lib/hotstring-editor-browser.cjs');

const DECLINES = {
	'click Cancel': (page) => page.click('#confirm-cancel'),
	'Enter on Cancel': (page) => page.keyboard.press('Enter'),
	'Space on Cancel': (page) => page.keyboard.press('Space'),
	Escape: (page) => page.keyboard.press('Escape'),
	'click beside': (page) => page.mouse.click(4, 4)
};

/** Types an entry whose trigger already exists and asks to save it. */
async function raiseDuplicateWarning(page) {
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	await page.click('#e-trig');
	await page.keyboard.type('sig★');
	await page.click('#e-out');
	await page.keyboard.type('Autre texte');
	await saveForm(page);
	await page.locator('#confirm-modal.on').waitFor();
	assert.equal(
		await page.evaluate(() => document.activeElement.id),
		'confirm-cancel',
		'the warning opens on its least destructive button'
	);
}

/** The state a decline must leave and the host messages it caused. */
function pageState(page) {
	return page.evaluate(() => ({
		confirm: document.getElementById('confirm-modal').classList.contains('on'),
		entry: document.getElementById('entry-modal').classList.contains('on'),
		rows: document.querySelectorAll('.entry-row').length,
		output: document.getElementById('e-out').textContent,
		trigger: document.getElementById('e-trig').textContent,
		saves: window.__hostMessages.filter((message) => message && message.action === 'save').length
	}));
}

/** Declines the warning in every way: nothing is saved and the form stays. */
async function checkDeclines({ openEditor, label: engine }) {
	for (const [name, decline] of Object.entries(DECLINES)) {
		const page = await openEditor();
		const rows = await page.locator('.entry-row').count();
		await raiseDuplicateWarning(page);
		await decline(page);
		await page.locator('#confirm-modal:not(.on)').waitFor({ state: 'attached' });
		const state = await pageState(page);
		const label = `${engine}: ${name}`;
		assert.equal(state.confirm, false, `${label} closes the warning`);
		assert.equal(state.entry, true, `${label} returns to the entry form`);
		assert.equal(state.rows, rows, `${label} adds no row`);
		assert.equal(state.saves, 0, `${label} sends no save to the host`);
		assert.equal(state.trigger, 'sig★', `${label} keeps the typed trigger`);
		assert.equal(state.output, 'Autre texte', `${label} keeps the typed output`);
		// The pending action is gone: a later Enter in the form saves nothing.
		await page.evaluate(() => runConfirm());
		assert.equal((await pageState(page)).saves, 0, `${label} drops the pending action`);
		await page.close();
	}
}

/** Redefine still saves, by click and by Enter on the focused button. */
async function checkRedefine({ openEditor, label }) {
	for (const how of ['click', 'Enter']) {
		const page = await openEditor();
		const rows = await page.locator('.entry-row').count();
		await raiseDuplicateWarning(page);
		if (how === 'click') await page.click('#confirm-ok');
		else {
			await page.focus('#confirm-ok');
			await page.keyboard.press('Enter');
		}
		await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
		const state = await pageState(page);
		assert.equal(state.rows, rows + 1, `${label}: Redefine by ${how} adds the entry`);
		assert.equal(state.saves, 1, `${label}: Redefine by ${how} saves once`);
		await page.close();
	}
}

/** Enter on the section form's focused Cancel creates no section. */
async function checkSectionCancel({ openEditor, label }) {
	const page = await openEditor();
	await page.click('#more-btn');
	await page.click('#more-menu button[onclick="showAddSec()"]');
	await page.locator('#sec-modal.on').waitFor();
	await page.fill('#sec-id', 'brouillon');
	await page.focus('#sec-modal button[onclick="closeModal(\'sec-modal\')"]');
	await page.keyboard.press('Enter');
	await page.locator('#sec-modal:not(.on)').waitFor({ state: 'attached' });
	const sections = await page.evaluate(() => D.sections.map((section) => section.name));
	assert.ok(!sections.includes('brouillon'), `${label}: section Cancel by Enter saves nothing`);
	assert.equal((await pageState(page)).saves, 0, `${label}: section Cancel sends no save`);
	await page.close();
}

/**
 * A field clicked as a form opens keeps the focus. The form gave it to its
 * first field shortly after: the replacement being typed landed in the
 * trigger, which was no duplicate any more, and no warning came.
 */
async function checkClickedFieldKeepsFocus({ openEditor, label }) {
	for (const [form, open, first, clicked] of [
		['new entry', () => showAddEntry(0), 'e-trig', 'e-out'],
		['entry edit', () => showEditEntry(0, 0), 'e-trig', 'e-out'],
		['edit from the replacement', () => showEditEntry(0, 0, 'out'), 'e-out', 'e-prio'],
		['edit from the priority', () => showEditEntry(0, 0, 'prio'), 'e-prio', 'e-out'],
		['edit from an option', () => showEditEntry(0, 0, 'cb-word'), 'cb-word', 'e-out'],
		['next entry', () => (showAddEntry(0), nextEntry()), 'e-trig', 'e-out'],
		['new section', () => showAddSec(), 'sec-id', 'sec-desc']
	])
		for (const field of [null, clicked]) {
			const page = await openEditor();
			const focused = await page.evaluate(
				async ({ source, target }) => {
					new Function('return ' + source)()();
					if (target) document.getElementById(target).focus();
					// Set after the form's own timer and longer: it fires after it.
					await new Promise((resolve) => setTimeout(resolve, 2 * FOCUS_DELAY_MS));
					return document.activeElement.id;
				},
				{ source: open.toString(), target: field }
			);
			assert.equal(focused, field || first, `${label}: ${form}, ${field || 'nothing'} clicked`);
			await page.close();
		}
}

checkEditor('confirmation cancel', async (editor) => {
	await checkDeclines(editor);
	await checkRedefine(editor);
	await checkSectionCancel(editor);
	await checkClickedFieldKeepsFocus(editor);
});
