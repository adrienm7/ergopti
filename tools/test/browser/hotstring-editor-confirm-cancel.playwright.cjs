// tools/test/browser/hotstring-editor-confirm-cancel.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Confirmation Cancel
 * DESCRIPTION:
 * Opens the real personal hotstring editor (static/ as the hosts serve it) in
 * Chromium (WebView2, Windows) and WebKit (WKWebView and WebKitGTK, macOS and
 * Linux), each behind its driver family's bridge, and declines the warning a
 * duplicate trigger raises in every way a user can: a click on Cancel, Enter
 * and Space on the focused Cancel, Escape, and a click beside the dialog.
 * Each must close the warning, keep the entry form open with what the user
 * typed, add no row, and post no `save` to the host. Enter on the focused
 * Cancel used to run Redefine, saving the duplicate and closing the form.
 * The confirmation's OK path and the section form's Cancel are held too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const {
	APP_FOLDER,
	APP_SERVE_ROOT,
	serveStatic,
	installFakeHost
} = require('../lib/app-window-host.cjs');
const editors = require('./app-windows-fixtures/editors.cjs');

const STATIC_ROOT = APP_SERVE_ROOT;
const PAGE = `/${APP_FOLDER}/_shared/ui/hotstring_editor/index.html`;
const TARGET = editors.find((window) => window.id === 'hotstring_editor');
// WebView2 posts through chrome.webview; both WebKit hosts through a handler.
const ENGINES = [
	{ engine: 'chromium', family: 'windows' },
	{ engine: 'webkit', family: 'macos' }
];
const DECLINES = {
	'click Cancel': (page) => page.click('#confirm-cancel'),
	'Enter on Cancel': (page) => page.keyboard.press('Enter'),
	'Space on Cancel': (page) => page.keyboard.press('Space'),
	Escape: (page) => page.keyboard.press('Escape'),
	'click beside': (page) => page.mouse.click(4, 4)
};

/** Opens the filled editor and returns the page. */
async function openEditor(browser, origin, family) {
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
	return { page, errors };
}

/** Types an entry whose trigger already exists and asks to save it. */
async function raiseDuplicateWarning(page) {
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	await page.click('#e-trig');
	await page.keyboard.type('sig★');
	await page.click('#e-out');
	await page.keyboard.type('Autre texte');
	await page.click('#entry-modal button[onclick="saveEntry(false)"]');
	await page.locator('#confirm-modal.on').waitFor();
	assert.equal(
		await page.evaluate(() => document.activeElement.id),
		'confirm-cancel',
		'the warning opens on its least destructive button'
	);
}

/** The state a decline must leave and the host messages it caused. */
function pageState(page) {
	return page.evaluate(() => ({
		confirm: document.getElementById('confirm-modal').classList.contains('on'),
		entry: document.getElementById('entry-modal').classList.contains('on'),
		rows: document.querySelectorAll('.entry-row').length,
		output: document.getElementById('e-out').textContent,
		trigger: document.getElementById('e-trig').textContent,
		saves: window.__hostMessages.filter((message) => message && message.action === 'save').length
	}));
}

async function checkEngine(playwright, origin, { engine, family }) {
	const browser = await playwright[engine].launch({
		headless: true,
		...(engine === 'chromium' && process.env.CHROMIUM_EXECUTABLE
			? { executablePath: process.env.CHROMIUM_EXECUTABLE }
			: {})
	});
	try {
		for (const [name, decline] of Object.entries(DECLINES)) {
			const { page, errors } = await openEditor(browser, origin, family);
			const rows = await page.locator('.entry-row').count();
			await raiseDuplicateWarning(page);
			await decline(page);
			await page.locator('#confirm-modal:not(.on)').waitFor({ state: 'attached' });
			const state = await pageState(page);
			const label = `${engine}/${family}: ${name}`;
			assert.equal(state.confirm, false, `${label} closes the warning`);
			assert.equal(state.entry, true, `${label} returns to the entry form`);
			assert.equal(state.rows, rows, `${label} adds no row`);
			assert.equal(state.saves, 0, `${label} sends no save to the host`);
			assert.equal(state.trigger, 'sig★', `${label} keeps the typed trigger`);
			assert.equal(state.output, 'Autre texte', `${label} keeps the typed output`);
			// The pending action is gone: a later Enter in the form saves nothing.
			await page.evaluate(() => runConfirm());
			assert.equal((await pageState(page)).saves, 0, `${label} drops the pending action`);
			assert.deepEqual(errors, [], `${label} raises no page error`);
			await page.close();
			console.log(`  ✓  ${label}`);
		}

		// Redefine still saves, by click and by Enter on the focused button.
		for (const how of ['click', 'Enter']) {
			const { page } = await openEditor(browser, origin, family);
			const rows = await page.locator('.entry-row').count();
			await raiseDuplicateWarning(page);
			if (how === 'click') await page.click('#confirm-ok');
			else {
				await page.focus('#confirm-ok');
				await page.keyboard.press('Enter');
			}
			await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
			const state = await pageState(page);
			assert.equal(state.rows, rows + 1, `${engine}: Redefine by ${how} adds the entry`);
			assert.equal(state.saves, 1, `${engine}: Redefine by ${how} saves once`);
			await page.close();
			console.log(`  ✓  ${engine}/${family}: Redefine by ${how} saves`);
		}

		// Enter on the section form's focused Cancel creates no section.
		const { page } = await openEditor(browser, origin, family);
		await page.click('#hdr .btn-p');
		await page.locator('#sec-modal.on').waitFor();
		await page.fill('#sec-id', 'brouillon');
		await page.focus('#sec-modal button[onclick="closeModal(\'sec-modal\')"]');
		await page.keyboard.press('Enter');
		await page.locator('#sec-modal:not(.on)').waitFor({ state: 'attached' });
		const sections = await page.evaluate(() => D.sections.map((section) => section.name));
		assert.ok(!sections.includes('brouillon'), `${engine}: section Cancel by Enter saves nothing`);
		assert.equal((await pageState(page)).saves, 0, `${engine}: section Cancel sends no save`);
		await page.close();
		console.log(`  ✓  ${engine}/${family}: section Cancel by Enter`);
	} finally {
		await browser.close();
	}
}

(async () => {
	const playwright = require('playwright');
	const server = await serveStatic(STATIC_ROOT, 0);
	const origin = 'http://127.0.0.1:' + server.address().port;
	try {
		const only = process.env.ERGOPTI_HOTSTRING_EDITOR_BROWSERS;
		for (const target of ENGINES) {
			if (only && !only.split(',').includes(target.engine)) continue;
			await checkEngine(playwright, origin, target);
		}
	} finally {
		server.close();
	}
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
