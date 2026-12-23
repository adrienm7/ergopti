// tools/test/browser/hotstring-editor-turned-off.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Turned-Off Entries
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks the « On » state an entry now has: a duplicate trigger can be saved
 * turned off or can turn the other entry off, a turned-off row says « Off »
 * in the list, takes part in no conflict, and the save sends `enabled: false`
 * to the host only for the rows that are off.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { checkEditor, saveForm } = require('../lib/hotstring-editor-browser.cjs');

/** Types a new entry whose trigger the library already has and saves it. */
async function saveDuplicate(page) {
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	// The form puts the focus on the trigger a moment after it opens.
	await page.waitForFunction(
		() => document.activeElement && document.activeElement.id === 'e-trig'
	);
	await page.click('#e-trig');
	await page.keyboard.type('sig★');
	await page.click('#e-out');
	await page.keyboard.type('Autre');
	await saveForm(page);
	await page.locator('#confirm-modal.on').waitFor();
}

/** The last save's rows with their state, by trigger and output. */
const lastSave = (page) =>
	page.evaluate(() => {
		const saves = window.__hostMessages.filter((m) => m && m.action === 'save');
		const payload =
			saves[saves.length - 1].data || saves[saves.length - 1].payload || saves[saves.length - 1];
		const rows = [];
		Object.values(payload.sections).forEach((s) =>
			s.entries.forEach((e) =>
				rows.push([e.trigger, e.output, 'enabled' in e ? e.enabled : 'absent'])
			)
		);
		return rows.filter((r) => r[0] === 'sig★');
	});

checkEditor('turned-off entries', async ({ openEditor, label }) => {
	// « Save turned off »: the new row is off, the old one untouched.
	let page = await openEditor();
	await saveDuplicate(page);
	await page.click('#confirm-alt-1');
	await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
	let rows = (await lastSave(page)).sort();
	assert.deepEqual(
		rows,
		[
			['sig★', 'Autre', false],
			['sig★', 'Cordialement,\nCamille Martin', 'absent']
		].sort(),
		`${label}: saved turned off`
	);
	assert.equal(await page.locator('.entry-row.off').count(), 1, `${label}: one row is off`);
	assert.match(await page.textContent('.entry-row.off .e-tags'), /Off/);
	assert.equal(
		await page.locator('#conflicts-filter').isHidden(),
		true,
		`${label}: an off row loses nothing`
	);

	// « Turn the other off »: the new row is on, the old one off.
	page = await openEditor();
	await saveDuplicate(page);
	await page.click('#confirm-alt-2');
	await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
	rows = (await lastSave(page)).sort();
	assert.deepEqual(
		rows,
		[
			['sig★', 'Autre', 'absent'],
			['sig★', 'Cordialement,\nCamille Martin', false]
		].sort(),
		`${label}: the other one turned off`
	);

	// Unticking « On » in the form says so and asks nothing.
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	// The form puts the focus on the trigger a moment after it opens.
	await page.waitForFunction(
		() => document.activeElement && document.activeElement.id === 'e-trig'
	);
	await page.click('#e-trig');
	await page.keyboard.type('adr★x');
	await page.click('#cb-enabled');
	assert.equal(await page.getAttribute('#trig-verdict', 'data-verdict'), 'off');
	await page.click('#e-out');
	await page.keyboard.type('Ailleurs');
	await saveForm(page);
	await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
	assert.equal(
		await page.locator('#confirm-modal.on').count(),
		0,
		`${label}: no question for an off entry`
	);
});
