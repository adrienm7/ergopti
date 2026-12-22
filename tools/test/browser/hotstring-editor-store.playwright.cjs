// tools/test/browser/hotstring-editor-store.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Drafts, Versions and Places
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks what it keeps beside the hotstrings: a draft goes to the editor's own
 * file and never to the hotstrings' save, an edited hotstring lists its earlier
 * versions and puts one back in the form, a renamed one keeps them, and a file
 * that cannot be read is never overwritten. Then the category chips, « #name »
 * in the search, and Back and Forward.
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

/** The data of the last message of an action, or null. */
const last = (page, action) =>
	page.evaluate((name) => {
		const sent = window.__hostMessages.filter((m) => m && m.action === name);
		return sent.length ? sent[sent.length - 1].data : null;
	}, action);

/** How many messages of an action the page sent. */
const count = (page, action) =>
	page.evaluate(
		(name) => window.__hostMessages.filter((m) => m && m.action === name).length,
		action
	);

/** The triggers the list shows, in order. */
const shown = (page) => page.locator('.trig-lbl').allTextContents();

/** Opens the row of a trigger, changes its replacement and saves. */
async function edit(page, trigger, output) {
	await page.locator('.trig-lbl', { hasText: trigger }).click();
	await page.locator('#entry-modal.on').waitFor();
	await page.evaluate(
		(text) => setEditorContent(document.getElementById('e-out'), text, false),
		output
	);
	await page.click('#entry-modal button[onclick="saveEntry(false)"]');
}

/** Checks the drafts and the earlier versions. */
async function checkStore(page, label) {
	assert.equal(await count(page, 'store_read'), 1, `${label}: the file is asked once`);
	// Before the host answers, nothing is offered and nothing is written.
	await page.locator('.btn-add').first().click();
	await page.click('#e-out');
	await page.keyboard.type('later');
	assert.ok(await page.locator('#save-draft-item').isHidden());
	await page.evaluate(() => window.editorStore({ ok: true, content: '' }));
	await page.keyboard.type('!');
	const saves = await count(page, 'save');
	await page.click('#save-draft');
	assert.equal(await count(page, 'save'), saves, `${label}: a draft never reaches the hotstrings`);
	const kept = JSON.parse((await last(page, 'store_write')).content);
	assert.equal(kept.drafts[0].entry.output, 'later!');
	assert.equal(kept.drafts[0].entry.trigger, '');
	assert.match(await page.textContent('#drafts-title'), /Drafts \(1\)/);

	// A draft opens in the form; giving it a trigger ends it.
	await page.click('.draft-open');
	await page.locator('#entry-modal.on').waitFor();
	assert.ok(await page.locator('#save-draft-item').isVisible());
	await page.waitForTimeout(FORM_FOCUS_SETTLE_MS);
	await page.click('#e-trig');
	await page.keyboard.type('ltr');
	assert.ok(await page.locator('#save-draft-item').isHidden(), `${label}: it has a trigger now`);
	await page.click('#entry-modal button[onclick="saveEntry(false)"]');
	assert.equal(await count(page, 'save'), saves + 1);
	assert.deepEqual(JSON.parse((await last(page, 'store_write')).content).drafts, []);
	assert.ok(await page.locator('#drafts').isHidden());

	// Each save keeps what it replaced; the form puts a version back unsaved.
	await edit(page, 'adr', 'First');
	await edit(page, 'adr', 'Second');
	await page.locator('.trig-lbl', { hasText: 'adr' }).click();
	assert.match(await page.textContent('#versions-title'), /Earlier versions \(2\)/);
	await page.click('#versions-title');
	assert.deepEqual(
		await page.locator('#versions-list samp').allTextContents(),
		['adr★ → First', 'adr★ → 12 rue des Lilas, 69003 Lyon'],
		`${label}: the latest first`
	);
	const before = await count(page, 'save');
	await page.locator('#versions-list button').nth(1).click();
	assert.equal(await page.textContent('#e-out'), '12 rue des Lilas, 69003 Lyon');
	assert.equal(await count(page, 'save'), before, `${label}: nothing is written yet`);

	// A new trigger takes the versions with it.
	await page.evaluate(() => setTrigContent(document.getElementById('e-trig'), 'home★'));
	await page.click('#entry-modal button[onclick="saveEntry(false)"]');
	const versions = JSON.parse((await last(page, 'store_write')).content).versions;
	assert.ok(!('adr★' in versions));
	assert.deepEqual(
		versions['home★'].map((version) => version.entry.output),
		['Second', 'First', '12 rue des Lilas, 69003 Lyon']
	);
	assert.ok(!/origin_id|_exp"/.test(JSON.stringify(versions)), 'the page keeps its own fields');

	// A file that cannot be read is said, and never overwritten.
	const writes = await count(page, 'store_write');
	await page.evaluate(() => window.editorStore({ ok: true, content: '{ broken' }));
	await page.locator('#msg-modal.on').waitFor();
	await page.keyboard.press('Escape');
	await edit(page, 'home', 'Third');
	assert.equal(await count(page, 'store_write'), writes, `${label}: the file stays as it is`);
}

/** Checks the categories and Back and Forward. */
async function checkPlaces(page, label) {
	const chips = page.locator('#category-chips .chip');
	assert.deepEqual(await chips.allTextContents(), ['#Signatures', '#Code']);
	await chips.nth(1).click();
	assert.deepEqual(await shown(page), ['cl★', 'fn★'], `${label}: one category`);
	assert.equal(await page.textContent('#list-count'), '2 of 4');
	assert.equal(await chips.nth(1).getAttribute('aria-pressed'), 'true');
	assert.ok(await chips.nth(1).evaluate((chip) => chip === document.activeElement));
	await chips.nth(1).click();
	assert.equal((await shown(page)).length, 4);
	await page.fill('#search-input', '#sign lyon');
	assert.deepEqual(await shown(page), ['adr★'], `${label}: a category and a text`);
	await page.click('#search-clear');
	assert.equal((await shown(page)).length, 4);

	const back = page.locator('#nav-back');
	const forward = page.locator('#nav-forward');
	assert.ok((await back.isDisabled()) && (await forward.isDisabled()));
	const visit = async (trigger) => {
		await page.locator('.trig-lbl', { hasText: trigger }).click();
		await page.locator('#entry-modal.on').waitFor();
		await page.keyboard.press('Escape');
	};
	const focused = () => page.evaluate(() => document.activeElement.textContent);
	await visit('sig');
	await page.fill('#search-input', 'console');
	await visit('cl');
	await page.click('#search-clear');
	await visit('fn');
	await back.click();
	assert.equal(await focused(), 'cl★', `${label}: Back focuses the row`);
	assert.equal(await page.inputValue('#search-input'), 'console', 'with the search it had');
	await page.keyboard.press('Alt+ArrowLeft');
	assert.equal(await focused(), 'sig★');
	assert.ok(await back.isDisabled());
	assert.equal(await page.locator('.overlay.on').count(), 0, 'no form opens');
	// A deleted hotstring is passed over.
	await page.evaluate(() => {
		D.sections[1].entries.splice(0, 1);
		persist();
	});
	await page.locator('.trig-lbl', { hasText: 'sig' }).focus();
	await page.keyboard.press('Alt+ArrowRight');
	assert.equal(await focused(), 'fn★');
	// In a text field the chord stays the field's.
	await page.focus('#search-input');
	await page.keyboard.press('Alt+ArrowLeft');
	assert.equal(await page.evaluate(() => document.activeElement.id), 'search-input');
}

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
		await checkStore(page, label);
		await page.close();
		const second = await openEditor(browser, origin, family);
		await checkPlaces(second.page, label);
		assert.deepEqual(second.errors, [], `${label}: no page error`);
		await second.page.close();
		assert.deepEqual(errors, [], `${label}: no page error`);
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
		console.log('hotstring editor drafts, versions and places: ok');
	} finally {
		server.close();
	}
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
