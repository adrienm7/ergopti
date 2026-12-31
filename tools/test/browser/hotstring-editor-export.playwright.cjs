// tools/test/browser/hotstring-editor-export.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Export
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * exports a section, then the ticked hotstrings: the host receives a name and a
 * file the import dialog of the same page reads back, and the page says where
 * the file went, or why not.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { checkEditor, sent } = require('../lib/hotstring-editor-browser.cjs');

/** The last file the page handed to its host. */
const lastFile = async (page) => (await sent(page, 'export_file')).at(-1);

checkEditor('export', async ({ openEditor, label }) => {
	const page = await openEditor();
	const note = page.locator('#export-note');
	await page.locator('.sec-more').first().click();
	await page.click('#row-menu .icon-export');
	const file = await lastFile(page);
	assert.equal(file.name, 'Signatures.json');
	assert.deepEqual(
		JSON.parse(file.content).sections.map((s) => [s.name, s.entries.map((e) => e.trigger)]),
		[['signatures', ['sig★', 'adr★']]],
		`${label}: the section is written whole`
	);
	await page.evaluate(() => window.exportResult({ ok: true, path: '/media/ada/$&.json' }));
	assert.equal(await note.textContent(), 'Exported to /media/ada/$&.json.');
	await page.evaluate(() => window.exportResult({ ok: false, reason: 'cancelled' }));
	assert.ok(await note.isHidden(), `${label}: a cancelled dialog says nothing`);
	await page.evaluate(() => window.exportResult({ ok: false, reason: 'save_failed' }));
	assert.match(await note.textContent(), /could not be written/);

	await page.locator('.entry-cb').nth(3).check();
	await page.click('#bulk-export');
	assert.equal((await lastFile(page)).name, 'fn★.json', `${label}: one entry names its file`);
	await page.locator('.entry-cb').nth(0).check();
	await page.click('#bulk-export');
	const both = await lastFile(page);
	assert.equal(both.name, 'personal-hotstrings.json');
	assert.deepEqual(
		JSON.parse(both.content).sections.map((s) => s.entries),
		[
			[{ trigger: 'sig★', output: 'Cordialement,\nCamille Martin', is_word: true }],
			[{ trigger: 'fn★', output: 'function () {}', final_result: true, priority: 80 }]
		],
		`${label}: only the options an entry has`
	);

	// The dialog of the same page recognizes the file it wrote.
	await page.click('#more-btn');
	await page.click('#import-btn');
	await page.setInputFiles('#import-files', [
		{ name: both.name, mimeType: 'application/json', buffer: Buffer.from(both.content) }
	]);
	await page.getByRole('region', { name: 'personal-hotstrings.json', exact: true }).waitFor();
	assert.equal(await page.locator('.import-group select').first().inputValue(), 'own_export');
	assert.equal(await page.locator('.import-row.duplicate').count(), 2);

	// An entry with several results keeps them, and the preview shows each of them.
	const other = await openEditor();
	const several = { alternatives: ['Hi {{you}}', 'Hey'], pick: 'random' };
	await other.evaluate((results) => {
		Object.assign(D.sections[0].entries[0], { output: 'Hello', template: true }, results);
	}, several);
	await other.locator('.sec-more').first().click();
	await other.click('#row-menu .icon-export');
	const { content } = await lastFile(other);
	const [first] = JSON.parse(content).sections[0].entries;
	assert.deepEqual([first.alternatives, first.pick], [several.alternatives, several.pick]);
	await page.setInputFiles('#import-files', [
		{ name: 'several.json', mimeType: 'application/json', buffer: Buffer.from(content) }
	]);
	const table = page.getByRole('region', { name: 'several.json', exact: true });
	await table.waitFor();
	assert.deepEqual(
		await table.locator('ol li').allTextContents(),
		several.alternatives,
		`${label}: no result arrives unseen`
	);
});
