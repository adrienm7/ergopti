// tools/test/browser/hotstring-editor-store.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Drafts, Versions and Places
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks what it keeps beside the hotstrings: a draft goes to the editor's own
 * file and never to the hotstrings' save, an edited hotstring lists its earlier
 * versions and puts one back in the form, a renamed one keeps them, and a file
 * that cannot be read is never overwritten. Then the category chips, « #name »
 * in the search, and Back and Forward.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	checkEditor,
	sent,
	saveForm,
	FORM_FOCUS_SETTLE_MS
} = require('../lib/hotstring-editor-browser.cjs');

/** The data of the last message of an action, or null. */
const last = async (page, action) => (await sent(page, action)).at(-1) ?? null;

/** How many messages of an action the page sent. */
const count = async (page, action) => (await sent(page, action)).length;

/** The triggers the list shows, in order. */
const shown = (page) => page.locator('.trig-lbl').allTextContents();

/** Opens the row of a trigger, changes its replacement and saves. */
async function edit(page, trigger, output) {
	await page.locator('.trig-lbl', { hasText: trigger }).click();
	await page.locator('#entry-modal.on').waitFor();
	await page.evaluate(
		(text) => setEditorContent(document.getElementById('e-out'), text, false),
		output
	);
	await saveForm(page);
}

/** Checks the drafts and the earlier versions. */
async function checkStore(page, label) {
	assert.equal(await count(page, 'store_read'), 1, `${label}: the file is asked once`);
	// Before the host answers, nothing is offered and nothing is written.
	await page.locator('.btn-add').first().click();
	await page.click('#e-out');
	await page.keyboard.type('later');
	assert.ok(await page.locator('#save-draft-item').isHidden());
	await page.evaluate(() => window.editorStore({ ok: true, content: '' }));
	await page.keyboard.type('!');
	const saves = await count(page, 'save');
	await page.click('#save-draft');
	assert.equal(await count(page, 'save'), saves, `${label}: a draft never reaches the hotstrings`);
	const kept = JSON.parse((await last(page, 'store_write')).content);
	assert.equal(kept.drafts[0].entry.output, 'later!');
	assert.equal(kept.drafts[0].entry.trigger, '');
	assert.match(await page.textContent('#drafts-title'), /Drafts \(1\)/);

	// A draft opens in the form; giving it a trigger ends it.
	await page.click('.draft-open');
	await page.locator('#entry-modal.on').waitFor();
	assert.ok(await page.locator('#save-draft-item').isVisible());
	await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
	await page.click('#e-trig');
	await page.keyboard.type('ltr');
	assert.ok(await page.locator('#save-draft-item').isHidden(), `${label}: it has a trigger now`);
	await saveForm(page);
	assert.equal(await count(page, 'save'), saves + 1);
	assert.deepEqual(JSON.parse((await last(page, 'store_write')).content).drafts, []);
	assert.ok(await page.locator('#drafts').isHidden());

	// Each save keeps what it replaced; the form puts a version back unsaved.
	await edit(page, 'adr', 'First');
	await edit(page, 'adr', 'Second');
	await page.locator('.trig-lbl', { hasText: 'adr' }).click();
	assert.match(await page.textContent('#versions-title'), /Earlier versions \(2\)/);
	await page.click('#versions-title');
	assert.deepEqual(
		await page.locator('#versions-list samp').allTextContents(),
		['adr★ → First', 'adr★ → 12 rue des Lilas, 69003 Lyon'],
		`${label}: the latest first`
	);
	const before = await count(page, 'save');
	await page.locator('#versions-list button').nth(1).click();
	assert.equal(await page.textContent('#e-out'), '12 rue des Lilas, 69003 Lyon');
	assert.equal(await count(page, 'save'), before, `${label}: nothing is written yet`);

	// A new trigger takes the versions with it.
	await page.evaluate(() => setTrigContent(document.getElementById('e-trig'), 'home★'));
	await saveForm(page);
	const versions = JSON.parse((await last(page, 'store_write')).content).versions;
	assert.ok(!('adr★' in versions));
	assert.deepEqual(
		versions['home★'].map((version) => version.entry.output),
		['Second', 'First', '12 rue des Lilas, 69003 Lyon']
	);
	assert.ok(!/origin_id|_exp"/.test(JSON.stringify(versions)), 'the page keeps its own fields');

	// A file that cannot be read is said, and never overwritten.
	const writes = await count(page, 'store_write');
	await page.evaluate(() => window.editorStore({ ok: true, content: '{ broken' }));
	await page.locator('#msg-modal.on').waitFor();
	await page.keyboard.press('Escape');
	await edit(page, 'home', 'Third');
	assert.equal(await count(page, 'store_write'), writes, `${label}: the file stays as it is`);
}

/**
 * A host that answers its saves: the draft a save completes stays until the save
 * is written, and a drafts file that cannot be written is said.
 */
async function checkAnsweredSaves(page, label) {
	await page.evaluate(() => {
		D.answers_saves = true;
		window.editorStore({ ok: true, content: '' });
	});
	await page.locator('.btn-add').first().click();
	await page.click('#e-out');
	await page.keyboard.type('later');
	await page.click('#save-draft');
	// A save still unanswered when the draft is completed: its « ok » is not the draft's.
	await edit(page, 'adr', 'Before');
	await page.click('.draft-open');
	await page.locator('#entry-modal.on').waitFor();
	await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
	await page.click('#e-trig');
	await page.keyboard.type('ltr');
	await saveForm(page);
	await page.evaluate(() => window.hotstringsSaved({ ok: true }));
	assert.equal(await page.locator('.draft-open').count(), 1, `${label}: its save is unanswered`);
	await page.evaluate(() => window.hotstringsSaved({ ok: false }));
	assert.equal(await page.locator('.draft-open').count(), 1, `${label}: a refused save keeps it`);
	await edit(page, 'adr', 'Again');
	await page.evaluate(() => window.hotstringsSaved({ ok: true }));
	assert.ok(await page.locator('#drafts').isHidden(), `${label}: a written save ends it`);
	assert.deepEqual(JSON.parse((await last(page, 'store_write')).content).drafts, []);
	await page.evaluate(() => window.editorStoreRefused({ ok: false, reason: 'save_failed' }));
	await page.locator('#msg-modal.on').waitFor();
}

/** Checks the categories and Back and Forward. */
async function checkPlaces(page, label) {
	const chips = page.locator('#category-chips .chip');
	assert.deepEqual(await chips.allTextContents(), ['#Signatures', '#Code']);
	await chips.nth(1).click();
	assert.deepEqual(await shown(page), ['cl★', 'fn★'], `${label}: one category`);
	assert.equal(await page.textContent('#list-count'), '2 of 4');
	assert.equal(await chips.nth(1).getAttribute('aria-pressed'), 'true');
	assert.ok(await chips.nth(1).evaluate((chip) => chip === document.activeElement));
	await chips.nth(1).click();
	assert.equal((await shown(page)).length, 4);
	await page.fill('#search-input', '#sign lyon');
	assert.deepEqual(await shown(page), ['adr★'], `${label}: a category and a text`);
	await page.click('#search-clear');
	assert.equal((await shown(page)).length, 4);

	const back = page.locator('#nav-back');
	const forward = page.locator('#nav-forward');
	assert.ok((await back.isDisabled()) && (await forward.isDisabled()));
	const visit = async (trigger) => {
		await page.locator('.trig-lbl', { hasText: trigger }).click();
		await page.locator('#entry-modal.on').waitFor();
		await page.keyboard.press('Escape');
	};
	const focused = () => page.evaluate(() => document.activeElement.textContent);
	await visit('sig');
	await page.fill('#search-input', 'console');
	await visit('cl');
	await page.click('#search-clear');
	await visit('fn');
	await back.click();
	assert.equal(await focused(), 'cl★', `${label}: Back focuses the row`);
	assert.equal(await page.inputValue('#search-input'), 'console', 'with the search it had');
	await page.keyboard.press('Alt+ArrowLeft');
	assert.equal(await focused(), 'sig★');
	assert.ok(await back.isDisabled());
	assert.equal(await page.locator('.overlay.on').count(), 0, 'no form opens');
	// A deleted hotstring is passed over.
	await page.evaluate(() => {
		D.sections[1].entries.splice(0, 1);
		persist();
	});
	await page.locator('.trig-lbl', { hasText: 'sig' }).focus();
	await page.keyboard.press('Alt+ArrowRight');
	assert.equal(await focused(), 'fn★');
	// In a text field the chord stays the field's.
	await page.focus('#search-input');
	await page.keyboard.press('Alt+ArrowLeft');
	assert.equal(await page.evaluate(() => document.activeElement.id), 'search-input');
}

checkEditor('drafts, versions and places', async ({ openEditor, label }) => {
	const page = await openEditor();
	await checkStore(page, label);
	const second = await openEditor();
	await checkPlaces(second, label);
	await checkAnsweredSaves(await openEditor(), label);
});
