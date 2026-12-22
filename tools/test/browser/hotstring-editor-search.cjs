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
 * 1. a key draws at once the rows in view and the count of every section, and
 *    leaves the others to later turns of the page;
 * 2. once they are all there, the list is the one drawn whole for that query,
 *    also when keys followed each other faster than the rows, and no row comes
 *    back selected;
 * 3. a scrolled list stays where it is;
 * 4. a row out of view is not laid out where the engine can skip it, and is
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

/** In the page: whether every open section holds as many rows as it announces. */
function allRowsDrawn() {
	return [...document.querySelectorAll('.sec-card')].every((card) => {
		const list = card.querySelector('.entries');
		const announced = Number(card.querySelector('.sec-cnt').textContent.slice(1, -1));
		return !list || list.children.length === announced;
	});
}

/** In the page: compares the list with the one drawn whole for its query. */
function compareWithWhole() {
	const list = document.getElementById('secs-container');
	const none = document.getElementById('no-results');
	const shown = { html: list.innerHTML, none: none.style.display };
	const checked = document.querySelectorAll('.entry-cb:checked').length;
	window.render();
	return {
		query: document.getElementById('search-input').value,
		checked,
		same: shown.html === list.innerHTML && shown.none === none.style.display
	};
}

/**
 * One key at a time: what it draws at once, then the whole list.
 * @param {import('playwright').Page} page
 * @param {string} name - The browser, for the messages.
 */
async function exerciseKeys(page, name) {
	for (const key of KEYS) {
		await page.evaluate(() => {
			const box = document.querySelector('.entry-cb');
			if (box) box.checked = true;
			// What the key itself drew, before any later turn of the page.
			document.getElementById('search-input').addEventListener(
				'input',
				() => {
					const view = document.getElementById('content');
					const cards = [...document.querySelectorAll('.sec-card')];
					const count = (card) => Number(card.querySelector('.sec-cnt').textContent.slice(1, -1));
					window.__drawn = {
						rows: document.querySelectorAll('.entry-row').length,
						announced: cards
							.filter((card) => card.querySelector('.entries'))
							.reduce((sum, card) => sum + count(card), 0),
						fills: view.scrollHeight > view.clientHeight
					};
				},
				{ once: true }
			);
		});
		await page.keyboard.press(key);
		const drawn = await page.evaluate(() => window.__drawn);
		await page.waitForFunction(allRowsDrawn);
		const step = await page.evaluate(compareWithWhole);
		const label = `${name}: « ${step.query} »`;
		if (drawn.announced > ENTRIES) {
			assert.ok(drawn.rows < ENTRIES, `${label} draws ${drawn.rows} rows before the page answers`);
			assert.ok(drawn.fills, `${label} fills the view at once`);
		}
		assert.ok(step.same, `${label} shows what a list drawn whole shows`);
		assert.equal(step.checked, 0, `${label}: no row comes back selected`);
	}
}

/**
 * Keys faster than the rows, and a key in a scrolled list.
 * @param {import('playwright').Page} page
 * @param {string} name - The browser, for the messages.
 */
async function exerciseFastKeysAndScroll(page, name) {
	// Keys faster than the rows: each stops the drawing before it.
	await page.evaluate(() => {
		for (const query of ['t', 'tr', 'tr1', 'tr', 't']) window.onSearch(query);
		document.getElementById('search-input').value = 't';
	});
	await page.waitForFunction(allRowsDrawn);
	assert.ok((await page.evaluate(compareWithWhole)).same, `${name}: fast keys leave one list`);

	const moved = await page.evaluate(() => {
		const view = document.getElementById('content');
		view.scrollTop = view.scrollHeight / 2;
		const before = view.scrollTop;
		window.onSearch('tr');
		return { before, after: view.scrollTop };
	});
	assert.equal(moved.after, moved.before, `${name}: a scrolled list stays where it is`);
	await page.waitForFunction(allRowsDrawn);
}

/** In the page: whether the last row, out of view, is not laid out. */
function lastRowIsSkipped() {
	const label = [...document.querySelectorAll('.entry-row')].pop().querySelector('.trig-lbl');
	return !label.checkVisibility({ contentVisibilityAuto: true });
}

/**
 * A row out of view: not laid out, still named.
 * @param {import('playwright').Page} page
 * @param {string} name - The browser, for the messages.
 */
async function exerciseUnseenRows(page, name) {
	await page.fill('#search-input', '');
	await page.waitForFunction(allRowsDrawn);
	const last = `tr${(SECTIONS - 1) * ENTRIES + ENTRIES - 1}★`;
	// The browser decides what to skip as it draws a frame, after the list is in the
	// page: the state is waited for, and a list that never skips a row times out.
	if (name === 'chromium') await page.waitForFunction(lastRowIsSkipped);
	assert.equal(
		await page.getByRole('checkbox', { name: last }).count(),
		1,
		`${name}: a row out of view is still named`
	);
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
		await exerciseKeys(page, name);
		await exerciseFastKeysAndScroll(page, name);
		await exerciseUnseenRows(page, name);
		assert.deepEqual(errors, [], `${name}: page errors`);
	} finally {
		await page.close();
		server.close();
	}
	console.log(
		`${name}: the hotstring editor's search draws what is in view first and skips the unseen rows`
	);
}

module.exports = { exerciseSearch };
