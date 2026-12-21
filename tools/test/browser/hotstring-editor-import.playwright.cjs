// tools/test/browser/hotstring-editor-import.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Library Import
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host,
 * chooses an Espanso file and a CSV at once in the import dialog and checks the
 * preview before anything is written: each source is named with its format,
 * a new entry starts ticked, a trigger the library already has and an
 * untranslated variable start unticked, a skipped script and an unreadable line
 * are listed, and no save reaches the host. Import then adds the ticked rows,
 * the folders as sections, in one save.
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
const CSV = [
	'shortcut,phrase,folder',
	'sig★,Autre signature,Signatures',
	'tel,0601020304,Perso',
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

		await page.click('#import-open');
		await page.locator('#import-modal.on').waitFor();
		await page.setInputFiles('#import-files', [
			{ name: 'base.yml', mimeType: 'text/yaml', buffer: Buffer.from(ESPANSO) },
			{ name: 'export.csv', mimeType: 'text/csv', buffer: Buffer.from(CSV) }
		]);
		await page.locator('.imp-src').nth(1).waitFor();
		const preview = await page.evaluate(() =>
			Array.from(document.querySelectorAll('.imp-row'), (row) => ({
				trigger: row.querySelector('.imp-trig').textContent,
				status: row.dataset.status,
				picked: row.querySelector('.imp-pick').checked
			}))
		);
		assert.deepEqual(
			preview,
			[
				{ trigger: ':hi', status: 'new', picked: true },
				{ trigger: ':f', status: 'untranslated', picked: false },
				{ trigger: 'sig★', status: 'taken', picked: false },
				{ trigger: 'tel', status: 'new', picked: true }
			],
			`${label}: the preview judges every entry`
		);
		const headings = await page.locator('.imp-src h3').allTextContents();
		assert.deepEqual(headings, ['base.yml Espanso', 'export.csv CSV']);
		assert.match(await page.textContent('.imp-src:nth-child(1) .imp-notes'), /Skipped \(1\)/);
		assert.match(
			await page.textContent('.imp-src:nth-child(2) .imp-notes'),
			/Unreadable lines \(1\)/
		);
		assert.equal(await page.textContent('#import-go'), 'Import 2');
		assert.equal(await saves(page), 0, `${label}: the preview writes nothing`);

		await page.click('#import-go');
		await page.locator('#import-modal:not(.on)').waitFor({ state: 'attached' });
		assert.equal(await saves(page), 1, `${label}: one save`);
		const sections = await page.evaluate(() =>
			D.sections.map((s) => [s.description, s.entries.map((e) => e.trigger).join(' ')])
		);
		assert.ok(
			sections.some(([name, triggers]) => name === 'base' && triggers === ':hi'),
			`${label}: the Espanso file is a section: ${JSON.stringify(sections)}`
		);
		assert.ok(
			sections.some(([name, triggers]) => name === 'Perso' && triggers === 'tel'),
			`${label}: the CSV folder is a section`
		);
		const hi = await page.evaluate(() =>
			D.sections.flatMap((s) => s.entries).find((e) => e.trigger === ':hi')
		);
		assert.equal(hi.template, true, `${label}: a translated variable makes a template`);
		assert.equal(hi.output, 'Hello {clipboard}');
		assert.equal(await page.locator('.entry-row').count(), rows + 2);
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
