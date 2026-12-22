// tools/test/browser/hotstring-editor-trigger-insight.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Trigger Insight
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks what _shared/ui/hotstring_editor/trigger_insight.js adds: the verdict
 * said while a trigger is typed (free, taken, shadowed, hides another), the
 * trigger suggestions built from the replacement, the « Conflicts » filter
 * shown only while some row can never fire, the row badge, the « N of M »
 * count of a filtered list, and the question asked before saving a trigger
 * that would never fire. Before, the editor only warned about an exact
 * duplicate at save time.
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

/** Opens the filled editor in English and returns the page. */
async function openEditor(browser, origin, family) {
	const page = await browser.newPage({ viewport: { width: 900, height: 760 } });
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

/** Opens the add form of the first section and types a trigger. */
async function typeTrigger(page, trigger, output) {
	await page.click('.btn-add');
	await page.locator('#entry-modal.on').waitFor();
	// The form puts the focus on the trigger a moment after it opens.
	await page.waitForFunction(
		() => document.activeElement && document.activeElement.id === 'e-trig'
	);
	if (output) {
		await page.click('#e-out');
		await page.keyboard.type(output);
	}
	await page.click('#e-trig');
	if (trigger) await page.keyboard.type(trigger);
}

const verdict = (page) =>
	page.evaluate(() => {
		const out = document.getElementById('trig-verdict');
		return { text: out.textContent, kind: out.dataset.verdict, title: out.title };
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
		// The fixture library has no conflict: no filter, a plain count.
		let { page, errors } = await openEditor(browser, origin, family);
		const total = await page.locator('.entry-row').count();
		assert.equal(await page.locator('#conflicts-filter').isHidden(), true, `${label}: no filter`);
		assert.equal(await page.textContent('#list-count'), `Entries: ${total}`);

		// Taken, with the other entry's replacement on hover.
		await typeTrigger(page, 'sig★');
		let v = await verdict(page);
		assert.equal(v.kind, 'taken', `${label}: an existing trigger is taken`);
		assert.match(v.text, /sig★/);
		assert.match(v.title, /Cordialement/);

		// « adr★ » expands at once, so « adr★x » can never fire.
		await page.keyboard.press('Backspace');
		await page.keyboard.press('Backspace');
		await page.keyboard.press('Backspace');
		await page.keyboard.press('Backspace');
		await page.keyboard.type('adr★x');
		v = await verdict(page);
		assert.equal(v.kind, 'shadowed', `${label}: a longer trigger behind an « at once » one`);
		assert.match(v.title, /Lyon/);

		// Saving it asks first; Save anyway keeps it and the filter appears.
		await page.click('#e-out');
		await page.keyboard.type('Ailleurs');
		await page.click('#entry-modal button[onclick="saveEntry(false)"]');
		await page.locator('#confirm-modal.on').waitFor();
		assert.match(await page.textContent('#confirm-text'), /never fire/);
		await page.click('#confirm-ok');
		await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
		assert.equal(await page.locator('#conflicts-filter').isVisible(), true, `${label}: filter`);
		assert.equal(await page.textContent('#conflicts-filter'), 'Conflicts (1)');
		assert.equal(await page.locator('.tag-conflict').count(), 1, `${label}: one badge`);

		// The filter narrows the list and the count says so.
		await page.click('#conflicts-filter');
		assert.equal(await page.locator('.entry-row').count(), 1);
		assert.equal(await page.textContent('#list-count'), `1 of ${total + 1}`);
		assert.equal(await page.getAttribute('#conflicts-filter', 'aria-pressed'), 'true');
		await page.click('#conflicts-filter');
		assert.equal(await page.locator('.entry-row').count(), total + 1);
		assert.deepEqual(errors, [], `${label}: no page error`);
		await page.close();

		// Suggestions from the replacement while the trigger is empty.
		({ page, errors } = await openEditor(browser, origin, family));
		await typeTrigger(page, '', 'Merci beaucoup');
		await page.locator('#trig-suggestions:not([hidden])').waitFor();
		const first = page.locator('.trig-suggestion').first();
		const proposal = await first.textContent();
		assert.equal(await first.getAttribute('data-verdict'), 'free');
		await first.click();
		assert.equal(await page.textContent('#e-trig'), proposal, `${label}: a click fills it`);
		assert.equal((await verdict(page)).kind, 'free');
		assert.equal(await page.locator('#trig-suggestions').isHidden(), true);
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
		// The same switch as the other editor checks: a machine without WebKit
		// runs Chromium only, CI runs both.
		const only = process.env.ERGOPTI_HOTSTRING_EDITOR_BROWSERS;
		for (const target of ENGINES) {
			if (only && !only.split(',').includes(target.engine)) continue;
			await checkEngine(playwright, origin, target);
		}
		console.log('hotstring editor trigger insight: ok');
	} finally {
		server.close();
	}
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
