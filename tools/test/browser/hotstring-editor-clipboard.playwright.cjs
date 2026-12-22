// tools/test/browser/hotstring-editor-clipboard.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Clipboard Prefill
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks the form of a new hotstring: it asks the host for the clipboard only
 * when the user opens it, takes the text literally, says where it came from,
 * empties in one click, and never replaces what was typed.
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
const FORM_FOCUS_SETTLE_MS = 300;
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

/** What the page asked its host for, by action. */
const asked = (page, action) =>
	page.evaluate((name) => {
		const sent = window.__hostMessages.filter((m) => m && m.action === name);
		return sent.map((m) => m.data);
	}, action);

/** The host's clipboard answer. */
const answer = (page, result) => page.evaluate((value) => window.newEntryClipboard(value), result);

const output = (page) =>
	page.evaluate(() => serializeEditor(document.getElementById('e-out'), false));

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
		assert.deepEqual(await asked(page, 'new_clipboard'), [], `${label}: opening asks nothing`);

		await page.click('.btn-add');
		await page.locator('#entry-modal.on').waitFor();
		assert.deepEqual(await asked(page, 'new_clipboard'), [{ max_chars: 5000 }]);
		assert.equal(await answer(page, { ok: true, text: 'Dear {name},\r\n\tyes\n' }), true);
		assert.equal(await output(page), 'Dear {{}name{}},{Enter}{Tab}yes', `${label}: literal text`);
		assert.ok(await page.locator('#clip-note').isVisible(), `${label}: the source is said`);
		assert.equal(await answer(page, { ok: true, text: 'again' }), false, 'one answer per form');

		await page.click('#clip-clear');
		assert.equal(await output(page), '', `${label}: one click empties the field`);
		assert.ok(await page.locator('#clip-note').isHidden());
		assert.equal(
			await page.evaluate(() => document.activeElement.id),
			'e-out',
			`${label}: the focus goes to the emptied field`
		);
		await page.click('#entry-modal .modal-foot .btn-s');

		// A concealed or refused clipboard leaves the form as it always was.
		await page.click('.btn-add');
		await page.locator('#entry-modal.on').waitFor();
		assert.equal(await answer(page, { ok: false, reason: 'concealed' }), false);
		assert.equal(await output(page), '');
		assert.ok(await page.locator('#clip-note').isHidden());
		await page.click('#entry-modal .modal-foot .btn-s');

		// A late answer never replaces what was typed.
		await page.click('.btn-add');
		await page.locator('#entry-modal.on').waitFor();
		// The form moves the focus to the trigger once more, 80 ms after it opens.
		await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
		await page.click('#e-out');
		await page.keyboard.type('mine');
		assert.equal(await answer(page, { ok: true, text: 'clipboard' }), false);
		assert.equal(await output(page), 'mine', `${label}: typed text stays`);
		await page.click('#entry-modal .modal-foot .btn-s');

		// A duplicate brings its own text and an edit asks nothing.
		const before = (await asked(page, 'new_clipboard')).length;
		await page.locator('.trig-lbl').first().focus();
		await page.keyboard.press('Control+d');
		await page.locator('#entry-modal.on').waitFor();
		assert.equal((await asked(page, 'new_clipboard')).length, before);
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
		console.log('hotstring editor clipboard prefill: ok');
	} finally {
		server.close();
	}
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
