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
const {
	APP_FOLDER,
	APP_SERVE_ROOT,
	serveStatic,
	installFakeHost
} = require('../lib/app-window-host.cjs');
const editors = require('./app-windows-fixtures/editors.cjs');

const PAGE = `/${APP_FOLDER}/_shared/ui/hotstring_editor/index.html`;
const TARGET = editors.find((window) => window.id === 'hotstring_editor');
const ENGINES = [
	{ engine: 'chromium', family: 'windows' },
	{ engine: 'webkit', family: 'macos' }
];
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

const saves = (page) =>
	page.evaluate(
		() => window.__hostMessages.filter((message) => message && message.action === 'save').length
	);

async function checkEngine(playwright, origin, { engine, family }) {
	const browser = await playwright[engine].launch({
		headless: true,
		...(engine === 'chromium' && process.env.CHROMIUM_EXECUTABLE
			? { executablePath: process.env.CHROMIUM_EXECUTABLE }
			: {})
	});
	const label = `${engine}/${family}`;
	try {
		const page = await browser.newPage({ viewport: { width: 1000, height: 800 } });
		const errors = [];
		page.on('pageerror', (error) => errors.push(error.message));
		await page.addInitScript(installFakeHost, {
			bridge: TARGET.bridge,
			family,
			locale: 'en',
			host: null
		});
		await page.goto(origin + PAGE);
		await TARGET.fill(page);
		await page.locator(TARGET.ready).first().waitFor();
		const rows = await page.locator('.entry-row').count();

		await page.click('#import-btn');
		await page.locator('#import-modal.on').waitFor();
		await page.setInputFiles('#import-files', [
			{ name: 'base.yml', mimeType: 'text/yaml', buffer: Buffer.from(ESPANSO) },
			{ name: 'comboList.json', mimeType: 'application/json', buffer: Buffer.from(BEEFTEXT) },
			{ name: 'export.csv', mimeType: 'text/csv', buffer: Buffer.from(CSV) }
		]);
		const group = (name) => page.getByRole('region', { name, exact: true });
		await group('export.csv').waitFor();
		const preview = () =>
			page.evaluate(() =>
				Array.from(document.querySelectorAll('.import-row'), (row) => [
					row.querySelector('th code').textContent,
					row.querySelector('select').value
				])
			);
		assert.deepEqual(
			await preview(),
			[
				[':hi', 'add'],
				['!off', 'off'],
				['sig★', 'keep'],
				['tel', 'add'],
				[':hi there', 'add']
			],
			`${label}: the preview judges every entry`
		);
		assert.match(await group('base.yml').textContent(), /Not imported \(2\)/);
		assert.match(await group('export.csv').textContent(), /Unreadable lines \(1\)/);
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
			(await preview()).map((row) => row[1]),
			['add', 'off', 'keep', 'leave', 'off'],
			`${label}: the choices hold`
		);
		assert.equal(await page.textContent('#import-confirm'), 'Import 3 hotstrings');
		assert.equal(await saves(page), 0, `${label}: the preview writes nothing`);

		await page.click('#import-confirm');
		assert.equal(await saves(page), 1, `${label}: one save`);
		const imported = await page.evaluate(() => {
			const all = window.__hostMessages.filter((m) => m && m.action === 'save');
			const last = all[all.length - 1];
			const payload = last.data || last.payload || last;
			return Object.values(payload.sections)
				.flatMap((s) => s.entries.map((e) => [s.description, e.trigger, e.output, e.enabled]))
				.filter((row) => [':hi', '!off', ':hi there', 'tel'].includes(row[1]));
		});
		assert.deepEqual(
			imported.map((row) => row.map((cell) => (cell === undefined ? null : cell))).sort(),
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
		// A host whose web view opens no file input (macOS) picks and reads the files.
		await page.evaluate(() => {
			D.file_picker = true;
		});
		await page.locator('#import-drop button').first().click();
		assert.equal(
			await page.evaluate(
				() => window.__hostMessages.filter((m) => m && m.action === 'import_pick').length
			),
			1
		);
		await page.evaluate(
			(data) =>
				window.importFiles({ ok: true, files: [{ name: 'host.csv', data }], unread: ['b.zip'] }),
			Buffer.from('trigger,output\nhst,é ★\n').toString('base64')
		);
		assert.match(await group('host.csv').textContent(), /hst.*é ★/);
		assert.match(await page.textContent('#import-status'), /b\.zip/);
		assert.deepEqual(errors, [], `${label}: no page error`);
		await page.close();
		console.log(`  ✓  ${label}`);
	} finally {
		await browser.close();
	}
}

(async () => {
	const playwright = require('playwright');
	const server = await serveStatic(APP_SERVE_ROOT, 0);
	try {
		const origin = `http://127.0.0.1:${server.address().port}`;
		const only = process.env.ERGOPTI_HOTSTRING_EDITOR_BROWSERS;
		for (const target of ENGINES) {
			if (only && !only.split(',').includes(target.engine)) continue;
			await checkEngine(playwright, origin, target);
		}
		console.log('hotstring editor import: ok');
	} finally {
		server.close();
	}
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
