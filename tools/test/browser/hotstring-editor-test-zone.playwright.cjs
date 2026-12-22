// tools/test/browser/hotstring-editor-test-zone.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Test Zone, Spaces and List Keyboard
 * DESCRIPTION:
 * Opens the real personal hotstring editor in Chromium (WebView2, Windows) and
 * WebKit (WKWebView and WebKitGTK, macOS and Linux) behind the fake host and
 * checks three things the editor lacked:
 * 1. the test zone fires the hotstring as the form stands, before saving: an
 *    « at once » trigger on its last character, any other one on an end
 *    character it keeps, never inside a word for a word entry;
 * 2. a non-breaking space and a narrow one are marked in the list and in the
 *    output field, and the field still saves the exact characters;
 * 3. the list moves with Up, Down, Home and End, deletes with Delete after the
 *    confirmation and duplicates with Ctrl+D into a form with an empty trigger.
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
const NBSP = '\u00A0';
const NNBSP = '\u202F';

/** Opens the editor on a small library of its own. */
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
	// The fixture's own fill, then this library in its place.
	await TARGET.fill(page);
	await page.evaluate(
		({ nbsp, nnbsp }) => {
			const entry = (trigger, output, flags) => ({
				trigger,
				output,
				is_word: true,
				auto_expand: false,
				is_case_sensitive: false,
				final_result: false,
				...flags
			});
			window.initData({
				trigger_char: '★',
				star: '★',
				compact_view: false,
				auto_close: false,
				default_priority: 50,
				open_mode: 'menu',
				platform: 'linux',
				sections: [
					{
						name: 'perso',
						description: 'Perso',
						_exp: true,
						entries: [
							entry('aa', 'Alpha'),
							entry('bb', 'Prix' + nbsp + ': 10' + nnbsp + '€'),
							entry('cc', 'Gamma')
						]
					}
				]
			});
		},
		{ nbsp: NBSP, nnbsp: NNBSP }
	);
	await page.locator('.entry-row').first().waitFor();
	return { page, errors };
}

const saves = (page) =>
	page.evaluate(() => window.__hostMessages.filter((m) => m && m.action === 'save'));

async function checkEngine(playwright, origin, { engine, family }) {
	const browser = await playwright[engine].launch({
		headless: true,
		...(engine === 'chromium' && process.env.CHROMIUM_EXECUTABLE
			? { executablePath: process.env.CHROMIUM_EXECUTABLE }
			: {})
	});
	const label = `${engine}/${family}`;
	try {
		let { page, errors } = await openEditor(browser, origin, family);

		// 2. The marks in the list.
		const marks = await page.evaluate(() =>
			Array.from(document.querySelectorAll('.e-out .ws'), (m) => [m.dataset.glyph, m.title])
		);
		assert.deepEqual(
			marks,
			[
				['␣', 'Non-breaking space'],
				['˽', 'Narrow non-breaking space']
			],
			`${label}: both spaces are marked in the list`
		);

		// 3. The list keyboard.
		await page.locator('.trig-lbl').first().focus();
		await page.keyboard.press('ArrowDown');
		assert.equal(await page.evaluate(() => document.activeElement.textContent), 'bb');
		await page.keyboard.press('End');
		assert.equal(await page.evaluate(() => document.activeElement.textContent), 'cc');
		await page.keyboard.press('Home');
		assert.equal(await page.evaluate(() => document.activeElement.textContent), 'aa');
		await page.keyboard.press('Delete');
		await page.locator('#confirm-modal.on').waitFor();
		await page.click('#confirm-ok');
		await page.locator('#confirm-modal:not(.on)').waitFor({ state: 'attached' });
		assert.deepEqual(
			await page.locator('.trig-lbl').allTextContents(),
			['bb', 'cc'],
			`${label}: Delete removes the row after the confirmation`
		);
		assert.equal(
			await page.evaluate(() => document.activeElement.textContent),
			'bb',
			`${label}: the focus goes to the next row`
		);

		// 2. The marks in the form, and the exact characters saved back.
		const modifier = family === 'macos' ? 'Meta' : 'Control';
		await page.keyboard.press(`${modifier}+d`);
		await page.locator('#entry-modal.on').waitFor();
		assert.equal(await page.textContent('#e-trig'), '', `${label}: a duplicate has no trigger`);
		assert.equal(await page.locator('#e-out .ws').count(), 2, `${label}: marks in the field`);
		assert.equal(await page.locator('#trig-suggestions:not([hidden])').count(), 1);
		await page.click('#e-trig');
		await page.keyboard.type('pp');
		await page.click('#entry-modal button[onclick="saveEntry(false)"]');
		await page.locator('#entry-modal:not(.on)').waitFor({ state: 'attached' });
		const saved = await page.evaluate(() => D.sections[0].entries.find((e) => e.trigger === 'pp'));
		assert.equal(saved.output, 'Prix' + NBSP + ': 10' + NNBSP + '€', `${label}: exact spaces kept`);
		assert.equal((await saves(page)).length, 2, `${label}: one save per change`);
		assert.deepEqual(errors, [], `${label}: no page error`);
		await page.close();

		// 1. The test zone, before saving anything.
		({ page, errors } = await openEditor(browser, origin, family));
		await page.click('.btn-add');
		await page.locator('#entry-modal.on').waitFor();
		// The form puts the focus on the trigger a moment after it opens.
		await page.waitForFunction(
			() => document.activeElement && document.activeElement.id === 'e-trig'
		);
		await page.click('#e-trig');
		await page.keyboard.type('zz');
		await page.click('#e-out');
		await page.keyboard.type('Zeta');
		await page.click('#cb-auto');
		await page.click('#test-zone summary');
		await page.click('#test-input');
		await page.keyboard.type('xzz ');
		assert.equal(await page.inputValue('#test-input'), 'xzz ', `${label}: not inside a word`);
		await page.keyboard.type('zz ');
		assert.equal(await page.inputValue('#test-input'), 'xzz Zeta ', `${label}: fires on space`);
		assert.equal(await page.textContent('#test-status'), 'Expanded.');
		// « Expand at once » fires on the last trigger character.
		await page.click('#cb-auto');
		await page.click('#test-input');
		await page.keyboard.type('zz');
		assert.equal(await page.inputValue('#test-input'), 'xzz Zeta Zeta');
		assert.equal((await saves(page)).length, 0, `${label}: the test zone saves nothing`);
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
		console.log('hotstring editor test zone, spaces and list keyboard: ok');
	} finally {
		server.close();
	}
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
