// tools/test/browser/hotstring-editor-import.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Library Import
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host,
 * picks an Espanso file, a Beeftext one and a CSV at once in the import dialog
 * and checks the preview before anything is written: each source is a group, a
 * new trigger is imported by default, one the library has is kept, a snippet its
 * source had off is turned off, a skipped script and an unreadable line are
 * listed, a trigger another one fires before is named with a button that turns
 * it off, and no save reaches the host. The user leaves one row out by
 * keyboard; Import then adds the rest in one save, the off rows with
 * `enabled: false`, and Undo takes the whole import back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { checkEditor, sent } = require('../lib/hotstring-editor-browser.cjs');

const ESPANSO = [
	'matches:',
	'  - trigger: ":hi"',
	'    replace: "Hello {{clipboard}}"',
	'  - trigger: ":ip"',
	'    replace: "{{ip}}"',
	'    vars:',
	'      - name: ip',
	'        type: shell',
	'  - trigger: ":f"',
	'    replace: "{{form1.name}}"'
].join('\n');
const BEEFTEXT = JSON.stringify({
	fileFormatVersion: 9,
	groups: [],
	combos: [{ keyword: '!off', snippet: 'never', enabled: false }]
});
const CSV = [
	'shortcut,phrase,folder',
	'sig★,Autre signature,Signatures',
	'tel,0601020304,Perso',
	':hi there,shadowed,Perso',
	'oops'
].join('\n');

/** How many times the page saved the library. */
const saves = async (page) => (await sent(page, 'save')).length;

/** One imported file's report. */
const group = (page, name) => page.getByRole('region', { name, exact: true });

/** Each row's trigger and choice. */
const preview = (page) =>
	page.evaluate(() =>
		Array.from(document.querySelectorAll('.import-row'), (row) => [
			row.querySelector('th code').textContent,
			row.querySelector('select').value
		])
	);

/** Drops three exports and reads what the dialog makes of them. */
async function checkPreview(page, label) {
	await page.click('#import-btn');
	await page.locator('#import-modal.on').waitFor();
	await page.setInputFiles('#import-files', [
		{ name: 'base.yml', mimeType: 'text/yaml', buffer: Buffer.from(ESPANSO) },
		{ name: 'comboList.json', mimeType: 'application/json', buffer: Buffer.from(BEEFTEXT) },
		{ name: 'export.csv', mimeType: 'text/csv', buffer: Buffer.from(CSV) }
	]);
	await group(page, 'export.csv').waitFor();
	assert.deepEqual(
		await preview(page),
		[
			[':hi', 'add'],
			['!off', 'off'],
			['sig★', 'keep'],
			['tel', 'add'],
			[':hi there', 'add']
		],
		`${label}: the preview judges every entry`
	);
	assert.match(await group(page, 'base.yml').textContent(), /Not imported \(2\)/);
	assert.match(await group(page, 'export.csv').textContent(), /Unreadable lines \(1\)/);
	await page
		.locator('.import-advice li', { hasText: '« :hi there » would never fire: « :hi »' })
		.locator('button')
		.click();
	// The keyboard alone changes a row, and stays on it.
	const phone = page.locator('.import-row', { hasText: '0601020304' }).locator('select');
	await phone.focus();
	await phone.selectOption('leave');
	assert.equal(
		await phone.evaluate((select) => document.activeElement === select && select.value),
		'leave',
		`${label}: the focus stays on the row`
	);
	assert.deepEqual(
		(await preview(page)).map((row) => row[1]),
		['add', 'off', 'keep', 'leave', 'off'],
		`${label}: the choices hold`
	);
	assert.equal(await page.textContent('#import-confirm'), 'Import 3 hotstrings');
	assert.equal(await saves(page), 0, `${label}: the preview writes nothing`);
}

/** Imports the choices in one save and takes them back. */
async function checkImport(page, label, rows) {
	await page.click('#import-confirm');
	assert.equal(await saves(page), 1, `${label}: one save`);
	const imported = Object.values((await sent(page, 'save')).at(-1).sections)
		.flatMap((s) => s.entries.map((e) => [s.description, e.trigger, e.output, e.enabled ?? null]))
		.filter((row) => [':hi', '!off', ':hi there', 'tel'].includes(row[1]));
	assert.deepEqual(
		imported.sort(),
		[
			['Imported', '!off', 'never', false],
			['Imported', ':hi', 'Hello {clipboard}', null],
			['Perso', ':hi there', 'shadowed', false]
		],
		`${label}: the rows arrive in their categories, on or off`
	);
	await page.click('#import-undo');
	assert.equal(await saves(page), 2);
	assert.equal(
		await page.locator('.entry-row').count(),
		rows,
		`${label}: undo takes the whole import back`
	);
}

/** The host picks and reads the files where the web view opens no file input (macOS). */
async function checkHostPick(page) {
	await page.evaluate(() => {
		D.file_picker = true;
	});
	await page.locator('#import-drop button').first().click();
	assert.equal((await sent(page, 'import_pick')).length, 1);
	await page.evaluate(
		(data) =>
			window.importFiles({ ok: true, files: [{ name: 'host.csv', data }], unread: ['b.zip'] }),
		Buffer.from('trigger,output\nhst,é ★\n').toString('base64')
	);
	assert.match(await group(page, 'host.csv').textContent(), /hst.*é ★/);
	assert.match(await page.textContent('#import-status'), /b\.zip/);
}

checkEditor('import', async ({ openEditor, label }) => {
	const page = await openEditor();
	const rows = await page.locator('.entry-row').count();
	await checkPreview(page, label);
	await checkImport(page, label, rows);
	await checkHostPick(page);
});
