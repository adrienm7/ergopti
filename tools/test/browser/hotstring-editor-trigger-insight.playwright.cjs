// tools/test/browser/hotstring-editor-trigger-insight.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Trigger Insight
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks what _shared/ui/hotstring_editor/trigger_insight.js adds: the verdict
 * said while a trigger is typed (free, taken, the entry it replaces or gives way to), the
 * trigger suggestions built from the replacement, the « Conflicts » filter
 * shown only while some row can never fire, the row badge, the « N of M »
 * count of a filtered list, and a longer trigger saved without a question,
 * since it takes the shorter one's text back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	checkEditor,
	saveForm,
	FORM_FOCUS_SETTLE_MS
} = require('../lib/hotstring-editor-browser.cjs');

/** How long the form waits before it says a change (entry_form.js). */
const SPEECH_MS = 300;

/** Opens the add form of the first section and types a trigger. */
async function typeTrigger(page, trigger, output) {
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	// The dialog focuses the trigger as it opens and the form once more a moment
	// later: a text typed in between would continue in the trigger.
	await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
	if (output) {
		await page.click('#e-out');
		await page.keyboard.type(output);
	}
	await page.click('#e-trig');
	if (trigger) await page.keyboard.type(trigger);
}

const verdict = (page) =>
	page.evaluate(() => {
		const out = document.getElementById('trig-verdict');
		return { text: out.textContent, kind: out.dataset.verdict, title: out.title };
	});

checkEditor('trigger insight', async ({ openEditor, label }) => {
	// The fixture library has no conflict: no filter, a plain count.
	let page = await openEditor();
	const total = await page.locator('.entry-row').count();
	assert.equal(await page.locator('#conflicts-filter').isHidden(), true, `${label}: no filter`);
	assert.equal(await page.textContent('#list-count'), `Entries: ${total}`);

	// Taken, with the other entry's replacement on hover.
	await typeTrigger(page, 'sig★');
	let v = await verdict(page);
	assert.equal(v.kind, 'taken', `${label}: an existing trigger is taken`);
	assert.match(v.text, /sig★/);
	assert.match(v.title, /Cordialement/);

	// « adr★ » expands at once: it appears first in « adr★x », which replaces it.
	await page.keyboard.press('Backspace');
	await page.keyboard.press('Backspace');
	await page.keyboard.press('Backspace');
	await page.keyboard.press('Backspace');
	await page.keyboard.type('adr★x');
	v = await verdict(page);
	assert.equal(v.kind, 'over', `${label}: a longer trigger behind an « at once » one`);
	assert.match(v.title, /Lyon/);

	// Saving it asks nothing, and neither of the two is lost.
	await page.click('#e-out');
	await page.keyboard.type('Ailleurs');
	await saveForm(page);
	await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
	assert.equal(await page.locator('.tag-conflict').count(), 0, `${label}: nothing is lost`);
	assert.equal(await page.locator('#conflicts-filter').isHidden(), true, `${label}: still none`);

	// The trigger of the first one again, redefined: one of the two never fires.
	await typeTrigger(page, 'adr★', 'Encore');
	await saveForm(page);
	await page.locator('#confirm-modal.on').waitFor();
	await page.click('#confirm-ok');
	await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
	assert.equal(await page.locator('#conflicts-filter').isVisible(), true, `${label}: filter`);
	assert.equal(await page.textContent('#conflicts-filter'), 'Conflicts (1)');
	assert.equal(await page.locator('.tag-conflict').count(), 1, `${label}: one badge`);

	// The filter narrows the list and the count says so.
	await page.click('#conflicts-filter');
	assert.equal(await page.locator('.entry-row').count(), 1);
	assert.equal(await page.textContent('#list-count'), `1 of ${total + 2}`);
	assert.equal(await page.getAttribute('#conflicts-filter', 'aria-pressed'), 'true');
	await page.click('#conflicts-filter');
	assert.equal(await page.locator('.entry-row').count(), total + 2);

	// A reader hears the verdict of a typed trigger, from a region that was there
	// empty; a form that opens says nothing and describes its field instead.
	page = await openEditor();
	const said = () => page.textContent('#form-status');
	await page.locator('.trig-lbl').first().click();
	await page.locator('#entry-modal.on').waitFor();
	assert.equal(await said(), '', `${label}: the region is empty as the form opens`);
	await page.waitForTimeout(2 * SPEECH_MS);
	assert.equal(await said(), '', `${label}: opening says nothing`);
	assert.notEqual(await page.textContent('#trig-verdict'), '');
	assert.equal(await page.getAttribute('#e-trig', 'aria-describedby'), 'trig-verdict');
	assert.equal(await page.getAttribute('#trig-verdict', 'role'), null);
	await page.keyboard.type('zz');
	await page.waitForTimeout(2 * SPEECH_MS);
	assert.equal(await said(), await page.textContent('#trig-verdict'));
	assert.notEqual(await said(), '', `${label}: a typed trigger is judged aloud`);

	// Suggestions from the replacement while the trigger is empty.
	page = await openEditor();
	await typeTrigger(page, '', 'Merci beaucoup');
	await page.locator('#trig-suggestions:not([hidden])').waitFor();
	const first = page.locator('.trig-suggestion').first();
	const proposal = await first.textContent();
	assert.equal(await first.getAttribute('data-verdict'), 'free');
	await first.click();
	assert.equal(await page.textContent('#e-trig'), proposal, `${label}: a click fills it`);
	assert.equal((await verdict(page)).kind, 'free');
	assert.equal(await page.locator('#trig-suggestions').isHidden(), true);
});
