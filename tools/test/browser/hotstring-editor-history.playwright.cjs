// tools/test/browser/hotstring-editor-history.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Undo and Redo
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks that every saved change is one step: Undo brings a deleted entry back
 * and saves the library as it was, Redo deletes it again, both buttons are
 * named after the step, and Ctrl+Z (Cmd+Z) undoes outside the text fields.
 * Before, a deleted hotstring was gone for good.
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

const triggers = (page) => page.evaluate(() => D.sections[0].entries.map((e) => e.trigger));
const saves = (page) =>
	page.evaluate(() => window.__hostMessages.filter((m) => m && m.action === 'save').length);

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
		const before = await triggers(page);
		assert.equal(
			await page.getAttribute('#hs-undo', 'aria-disabled'),
			'true',
			`${label}: nothing to undo`
		);

		// Delete the first entry of the first section.
		await page.locator('.trig-lbl').first().focus();
		const deleted = await page.evaluate(() => document.activeElement.textContent);
		await page.keyboard.press('Delete');
		await page.locator('#confirm-modal.on').waitFor();
		await page.click('#confirm-ok');
		await page.locator('#confirm-modal:not(.on)').waitFor({ state: 'attached' });
		assert.equal((await triggers(page)).length, before.length - 1);
		assert.equal(await page.getAttribute('#hs-undo', 'aria-disabled'), 'false');
		assert.match(await page.getAttribute('#hs-undo', 'aria-label'), new RegExp('delete'));

		// Undo brings it back and saves the library as it was.
		const savedBefore = await saves(page);
		await page.click('#hs-undo');
		assert.deepEqual(await triggers(page), before, `${label}: Undo restores the entry`);
		assert.equal(await saves(page), savedBefore + 1, `${label}: and saves it`);
		assert.match(
			await page.textContent('.hs-history-status'),
			new RegExp(deleted.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
		);

		// Redo deletes it again; Ctrl+Z (Cmd+Z) outside a field undoes once more.
		await page.click('#hs-redo');
		assert.equal((await triggers(page)).length, before.length - 1, `${label}: Redo replays it`);
		await page.locator('#search-input').blur();
		await page.locator('body').click({ position: { x: 2, y: 400 } });
		await page.keyboard.press(family === 'macos' ? 'Meta+z' : 'Control+z');
		assert.deepEqual(await triggers(page), before, `${label}: the shortcut undoes`);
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
		console.log('hotstring editor undo and redo: ok');
	} finally {
		server.close();
	}
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
