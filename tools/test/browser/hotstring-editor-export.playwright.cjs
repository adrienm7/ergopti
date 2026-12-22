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

/** Opens the filled editor in English. */
async function openEditor(browser, origin, family) {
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
	return { page, errors };
}

/** The last file the page handed to its host. */
const lastFile = (page) =>
	page.evaluate(() => {
		const sent = window.__hostMessages.filter((m) => m && m.action === 'export_file');
		return sent.length ? sent[sent.length - 1].data : null;
	});

async function checkEngine(playwright, origin, { engine, family }) {
	const browser = await playwright[engine].launch({
		headless: true,
		...(engine === 'chromium' && process.env.CHROMIUM_EXECUTABLE
			? { executablePath: process.env.CHROMIUM_EXECUTABLE }
			: {})
	});
	const label = `${engine}/${family}`;
	try {
		const { page, errors } = await openEditor(browser, origin, family);
		const note = page.locator('#export-note');
		await page.locator('.sec-export').first().click();
		const file = await lastFile(page);
		assert.equal(file.name, 'Signatures.json');
		assert.deepEqual(
			JSON.parse(file.content).sections.map((s) => [s.name, s.entries.map((e) => e.trigger)]),
			[['signatures', ['sig★', 'adr★']]],
			`${label}: the section is written whole`
		);
		await page.evaluate(() => window.exportResult({ ok: true, path: '/home/ada/$&.json' }));
		assert.equal(await note.textContent(), 'Exported to /home/ada/$&.json.');
		await page.evaluate(() => window.exportResult({ ok: false, reason: 'cancelled' }));
		assert.ok(await note.isHidden(), `${label}: a cancelled dialog says nothing`);
		await page.evaluate(() => window.exportResult({ ok: false, reason: 'write_failed' }));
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
		await page.click('#import-btn');
		await page.setInputFiles('#import-files', [
			{ name: both.name, mimeType: 'application/json', buffer: Buffer.from(both.content) }
		]);
		await page.locator('.import-group[aria-label="personal-hotstrings.json"]').waitFor();
		assert.equal(await page.locator('.import-group select').first().inputValue(), 'own_export');
		assert.equal(await page.locator('.import-row.duplicate').count(), 2);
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
		console.log('hotstring editor export: ok');
	} finally {
		server.close();
	}
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
