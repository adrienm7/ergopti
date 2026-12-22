// tools/test/browser/hotstring-editor-search.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Search on a Whole Catalogue
 * DESCRIPTION:
 * Types in the search of the real hotstring editor holding 3,400 entries, the
 * size of the shipped catalogue. Run by hotstring-editor-whitespace.playwright.cjs.
 *
 * ROOT CAUSE:
 * Every key built every matching row again and had them all laid out, off the
 * screen included: over 4 s for one key on a slow processor (2026-12-22).
 *
 * WHAT IT PROVES, without a clock:
 * 1. a longer query keeps the rows that still match, the same elements;
 * 2. whatever way a query was reached, the list is the one drawn from nothing
 *    for it, and no row comes back selected;
 * 3. a row out of view is not laid out where the engine can skip it, and is
 *    still named for assistive technology.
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

const PAGE = `/${APP_FOLDER}/_shared/ui/hotstring_editor/index.html`;
const SECTIONS = 17;
const ENTRIES = 200;
// Each step types or erases one key; a query is reached both ways.
const KEYS = [
	't',
	'r',
	'1',
	'2',
	'Backspace',
	'3',
	'z',
	'z',
	'Backspace',
	'Backspace',
	'Backspace'
];

/** Fills the editor: half of the sections open, half folded, as a user leaves them. */
function fill([sections, entries]) {
	window.initData({
		trigger_char: '★',
		star: '★',
		compact_view: false,
		auto_close: false,
		default_priority: 50,
		open_mode: 'menu',
		platform: 'linux',
		sections: Array.from({ length: sections }, (_, s) => ({
			name: `section_${s}`,
			description: `Section ${s}`,
			_exp: s % 2 === 0,
			entries: Array.from({ length: entries }, (__, i) => ({
				trigger: `tr${s * entries + i}★`,
				output: `Sortie ${s * entries + i}`,
				is_word: i % 2 === 0
			}))
		}))
	});
}

/**
 * Runs the search in one browser.
 * @param {import('playwright').Browser} browser
 * @param {string} name - chromium or webkit.
 */
async function exerciseSearch(browser, name) {
	const server = await serveStatic(APP_SERVE_ROOT, 0);
	const origin = `http://127.0.0.1:${server.address().port}`;
	const page = await browser.newPage({ viewport: { width: 900, height: 700 } });
	try {
		const errors = [];
		page.on('pageerror', (error) => errors.push(error.message));
		await page.addInitScript(installFakeHost, {
			bridge: 'hsEditor',
			family: name === 'chromium' ? 'windows' : 'macos',
			locale: 'en',
			host: null
		});
		await page.goto(origin + PAGE);
		await page.waitForFunction(() => window._i18n_strings && typeof window.initData === 'function');
		await page.evaluate(fill, [SECTIONS, ENTRIES]);
		await page.focus('#search-input');
		for (const key of KEYS) {
			await page.evaluate(() => {
				const rows = document.querySelectorAll('.entry-row');
				window.__before = new Set(rows);
				const box = document.querySelector('.entry-cb');
				if (box) box.checked = true;
			});
			await page.keyboard.press(key);
			const step = await page.evaluate(() => {
				const list = document.getElementById('secs-container');
				const none = document.getElementById('no-results');
				const rows = [...document.querySelectorAll('.entry-row')];
				const shown = { html: list.innerHTML, none: none.style.display };
				const kept = rows.filter((row) => window.__before.has(row)).length;
				const checked = document.querySelectorAll('.entry-cb:checked').length;
				window.render();
				return {
					query: document.getElementById('search-input').value,
					rows: rows.length,
					kept,
					checked,
					same: shown.html === list.innerHTML && shown.none === none.style.display
				};
			});
			const label = `${name}: « ${step.query} »`;
			assert.ok(step.same, `${label} shows what a list drawn from nothing shows`);
			assert.equal(step.checked, 0, `${label}: no row comes back selected`);
			if (key !== 'Backspace' && step.query.length > 1)
				assert.equal(step.kept, step.rows, `${label} keeps the rows that still match`);
		}
		await page.fill('#search-input', '');
		const last = `tr${(SECTIONS - 1) * ENTRIES + ENTRIES - 1}★`;
		const skipped = await page.evaluate(
			() =>
				CSS.supports('content-visibility', 'auto') &&
				![...document.querySelectorAll('.entry-row')]
					.pop()
					.querySelector('.trig-lbl')
					.checkVisibility({ contentVisibilityAuto: true })
		);
		if (name === 'chromium') assert.ok(skipped, 'a row out of view is not laid out');
		assert.equal(
			await page.getByRole('checkbox', { name: last }).count(),
			1,
			`${name}: a row out of view is still named`
		);
		assert.deepEqual(errors, [], `${name}: page errors`);
	} finally {
		await page.close();
		server.close();
	}
	console.log(`${name}: the hotstring editor's search keeps its rows and skips the unseen ones`);
}

module.exports = { exerciseSearch };
