// tools/test/browser/hotstring-import-dialog.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Dialog
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux), each behind its driver
 * family's bridge, and uses its « import from another application » dialog as
 * a keyboard user does:
 * 1. The host's import mode opens the dialog by itself, and the tools it found
 *    come first, each with the path to choose; without any, no empty list.
 * 2. One AutoHotkey script holding hotstrings and remaps gets both reports.
 * 3. Reading, removing a source and following an advice are announced, and the
 *    focus never falls back to the page: it stays on the control, or goes to
 *    the nearest one of its kind the redraw left. An opened list stays open.
 * 4. A path is copied where the page has no clipboard API (the macOS window),
 *    and a copy that fails says so.
 * 5. Escape closes the dialog and gives the focus back.
 * 6. Nothing is saved before the user confirms.
 *
 * USAGE: node tools/test/browser/hotstring-import-dialog.playwright.cjs [--engine=chromium]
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
// WebView2 posts through chrome.webview; both WebKit hosts through a handler.
const ENGINES = [
	{ engine: 'chromium', family: 'windows' },
	{ engine: 'webkit', family: 'macos' }
];
const SCRIPT = ['::sig★::Bien à vous', '::the::them', ':X:run::MsgBox "x"', 'CapsLock::Esc'].join(
	'\n'
);

const file = (name, text) => ({ name, mimeType: 'text/plain', buffer: Buffer.from(text) });
const focused = (page) => page.evaluate(() => document.activeElement.id);
const status = (page) => page.locator('#import-status').textContent();
const saves = (page) =>
	page.evaluate(
		() => window.__hostMessages.filter((message) => message && message.action === 'save').length
	);

/** Opens the filled editor; `data` overrides its init payload. */
async function openEditor(browser, origin, family, data) {
	const page = await browser.newPage({ viewport: { width: 900, height: 760 } });
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.addInitScript(installFakeHost, {
		bridge: TARGET.bridge,
		family,
		locale: 'fr',
		host: null
	});
	await page.goto(origin + PAGE);
	await TARGET.fill(page);
	await page.locator(TARGET.ready).first().waitFor();
	if (data)
		await page.evaluate(
			(extra) =>
				window.initData({
					trigger_char: '★',
					star: '★',
					platform: 'linux',
					sections: [],
					...extra
				}),
			data
		);
	return { page, errors };
}

const CASES = {
	'the host opens the dialog on the tools it found': async (open) => {
		const { page } = await open({
			open_mode: 'import',
			import_detected: [
				{ id: 'espanso', path: '/srv/me/.config/espanso/match' },
				{ id: 'not_a_tool', path: '/srv/me/x' }
			]
		});
		await page.locator('#import-modal.on').waitFor();
		assert.deepEqual(await page.locator('#import-detected li strong').allTextContents(), [
			'Espanso'
		]);
		assert.equal(
			await page.locator('#import-detected code').textContent(),
			'/srv/me/.config/espanso/match'
		);
		return page;
	},
	'no tool found shows no empty list': async (open) => {
		const { page } = await open({ open_mode: 'import', import_detected: {} });
		await page.locator('#import-modal.on').waitFor();
		assert.equal(await page.locator('#import-detected').isVisible(), false);
		const folders = await page.locator('.import-where li').allTextContents();
		assert.ok(
			folders.some((text) => text.includes('\u2066$XDG_CONFIG_HOME/espanso/match\u2069')),
			'a folder is isolated: a right-to-left sentence reversed its parts'
		);
		return page;
	},
	'one script gets both reports and the focus is kept': async (open) => {
		const { page } = await open();
		await page.focus('#import-btn');
		await page.keyboard.press('Enter');
		await page.locator('#import-modal.on').waitFor();
		await page.setInputFiles('#import-files', [
			file('mine.ahk', SCRIPT),
			file('b.ahk', '::zq::zed')
		]);
		await page.locator('#import-title-2').waitFor();
		const titles = await page.locator('.import-group h3').allTextContents();
		assert.equal(titles.filter((title) => title.startsWith('mine.ahk')).length, 2, 'both reports');
		assert.ok((await status(page)).includes('2'), 'two sources are announced, not three reports');
		assert.equal(await saves(page), 0, 'reading saves nothing');

		await page.click('#import-skipped-0 > summary');
		await page.focus('#import-advice-0');
		await page.keyboard.press('Enter');
		assert.ok((await status(page)).length > 0, 'the advice is announced');
		assert.equal(await page.locator('#import-skipped-0').getAttribute('open'), '');
		assert.equal(
			await page.evaluate(() =>
				document.getElementById('import-modal').contains(document.activeElement)
			),
			true,
			'the focus stays in the dialog once the advice is gone'
		);

		await page.selectOption('#import-resolution-0-0', 'rename');
		await page.focus('#import-resolution-0-0');
		await page.keyboard.press('ArrowUp');
		assert.equal(await focused(page), 'import-resolution-0-0', 'a redraw keeps the focused list');

		await page.focus('#import-remove-2');
		await page.keyboard.press('Enter');
		assert.equal(await focused(page), 'import-remove-1', 'the nearest source left takes the focus');
		await page.keyboard.press('Enter');
		await page.keyboard.press('Enter');
		assert.equal(await focused(page), 'import-choose-files', 'none left: back to choosing');

		await page.keyboard.press('Escape');
		await page.locator('#import-modal:not(.on)').waitFor({ state: 'attached' });
		assert.equal(
			await focused(page),
			'import-btn',
			'the button that opened it gets the focus back'
		);
		assert.equal(await saves(page), 0);
		return page;
	},
	'a path is copied without a clipboard API, and a failure is said': async (open) => {
		const { page } = await open({
			open_mode: 'import',
			import_detected: [{ id: 'kanata', path: '/srv/me/.config/kanata' }]
		});
		await page.locator('#import-modal.on').waitFor();
		await page.evaluate(() => {
			Object.defineProperty(navigator, 'clipboard', { value: undefined, configurable: true });
			window.__copied = [];
			document.execCommand = (command) => {
				window.__copied.push([command, document.activeElement.value]);
				return window.__copied.length === 1;
			};
		});
		const button = page.locator('#import-detected button');
		await button.focus();
		await page.keyboard.press('Enter');
		await page.waitForFunction(() => document.getElementById('import-status').textContent);
		assert.deepEqual(await page.evaluate(() => window.__copied), [
			['copy', '/srv/me/.config/kanata']
		]);
		const copied = await status(page);
		assert.equal(await button.evaluate((node) => node === document.activeElement), true);
		await page.keyboard.press('Enter');
		await page.waitForFunction(
			(before) => document.getElementById('import-status').textContent !== before,
			copied
		);
		return page;
	}
};

async function main() {
	const only = (process.argv.find((flag) => flag.startsWith('--engine=')) || '').slice(9);
	const engines = ENGINES.filter(({ engine }) => !only || engine === only);
	assert.ok(engines.length, `Unknown engine ${only}`);
	const playwright = require('playwright');
	const server = await serveStatic(APP_SERVE_ROOT, 0);
	const origin = `http://127.0.0.1:${server.address().port}`;
	try {
		for (const { engine, family } of engines) {
			const browser = await playwright[engine].launch({
				headless: true,
				...(engine === 'chromium' && process.env.CHROMIUM_EXECUTABLE
					? { executablePath: process.env.CHROMIUM_EXECUTABLE }
					: {})
			});
			try {
				for (const [name, run] of Object.entries(CASES)) {
					let errors = [];
					const page = await run(async (data) => {
						const opened = await openEditor(browser, origin, family, data);
						errors = opened.errors;
						return opened;
					});
					assert.deepEqual(errors, [], `${engine}: ${name} raises no page error`);
					await page.close();
					console.log(`  ✓  ${engine}/${family}: ${name}`);
				}
			} finally {
				await browser.close();
			}
		}
	} finally {
		server.close();
	}
	console.log('hotstring-import-dialog: passed.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
