// tools/test/browser/studio-headers.cjs

/**
 * ==============================================================================
 * MODULE: Studio Compact Headers Browser Cases
 * DESCRIPTION:
 * The Comparer's ranking table in its « Résumé » tab, driven in Chromium by
 * layout-editor.playwright.cjs on its loopback server (run alone, it serves
 * the shared tree itself), in French and in English. The maintainer asked on
 * 2026-11-19 for compact column headers: the usual acronyms, two lines at
 * most, the full name, the definition and the formula one key press away.
 *
 * WHAT IS CHECKED:
 * 1. A metric whose name ends with its acronym is headed by it (« SFB »),
 *    its sort button named in full; every metric header wraps on two lines
 *    at most, also in a wide font, and has one « i » button.
 * 2. From the keyboard alone, the « i » of a header opens its popover: the
 *    metric's full name (the dialog's name), its definition, its formula
 *    with the numbers written the page's way; Escape closes it and gives
 *    the focus back. The score's « i » gives the score's formula.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../../lib/product/products.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { shared } = require('../../lib/paths.cjs');
const { collectOutline, outlineProblems } = require('../lib/heading-landmarks.cjs');
const { openSheet, openTable, openView } = require('./comparer-frame.cjs');

const LANGS = ['fr', 'en'];
const ACRONYMS = { sfb: 'SFB', sfs: 'SFS', lsb: 'LSB' };
// A header of two lines at most, its line boxes counted (textLines).
const TWO_LINES = 2;
const TYPES = {
	'.html': 'text/html',
	'.js': 'text/javascript',
	'.css': 'text/css',
	'.json': 'application/json'
};

/** The locale's strings, read as the page reads them. */
function stringsOf(lang) {
	return fillCatalogue(
		JSON.parse(fs.readFileSync(shared('core', 'i18n', 'data', 'locales', `${lang}.json`), 'utf8'))
	);
}

/** Opens the « i » of one header from the keyboard and reads the popover it shows. */
async function openFromKeyboard(page, key) {
	const info = page.locator(`#la-table thead th:has(button[data-sort="${key}"]) .la-info`);
	await info.focus();
	await page.keyboard.press('Enter');
	await page.waitForSelector('#la-popover:not([hidden])');
	return page.evaluate(() => {
		const popover = document.getElementById('la-popover');
		const name = popover.querySelector('.la-popover-name');
		return {
			labelledBy: popover.getAttribute('aria-labelledby'),
			nameId: name.id,
			name: name.hidden ? null : name.textContent,
			texts: [...popover.querySelectorAll('.la-popover-text')].map((p) => p.textContent),
			formula: popover.querySelector('.la-popover-formula').textContent,
			focused: document.activeElement.className
		};
	});
}

/**
 * (fingering-keys-keyboard) The fingering map of the Comparer's settings is
 * one Tab stop: the arrows move across its keys, Home goes to the row's first
 * key, and a key chosen with Enter keeps the focus through the map's redraw.
 */
async function checkFingeringKeys(page, lang) {
	// The fingering sits in the keyboard's sheet.
	await openSheet(page, 'board');
	const focusedKey = () =>
		page.evaluate(() => {
			const map = document.querySelector('#la-fingering .la-fingering-map');
			const key = map.contains(document.activeElement)
				? document.activeElement.closest('[data-key-id]')
				: null;
			return {
				code: key ? key.dataset.keyId : null,
				stops: map.querySelectorAll('.keyviz-button[tabindex="0"]').length
			};
		});
	const keyQ = page.locator('#la-fingering [data-key-id="KeyQ"] > .keyviz-button');
	await keyQ.waitFor({ state: 'visible' });
	await keyQ.focus();
	await page.keyboard.press('Enter');
	assert.deepEqual(
		await focusedKey(),
		{ code: 'KeyQ', stops: 1 },
		`${lang}: the chosen key keeps the focus, the map one Tab stop`
	);
	await page.keyboard.press('ArrowRight');
	assert.deepEqual(await focusedKey(), { code: 'KeyW', stops: 1 }, `${lang}: ArrowRight`);
	await page.keyboard.press('ArrowDown');
	assert.deepEqual(await focusedKey(), { code: 'KeyS', stops: 1 }, `${lang}: ArrowDown`);
	await page.keyboard.press('Home');
	const start = await focusedKey();
	assert.notEqual(start.code, 'KeyS', `${lang}: Home goes to the row's first key`);
	await page.keyboard.press('Escape');
}

/**
 * How many lines a button's text takes, in the page: its line boxes, told
 * apart by their tops. The button's own height says nothing since it is at
 * least the 44 px target of theme.css, two and a half lines of one.
 * @param {Element} button - The header's sort button.
 * @returns {number}
 */
function textLines(button) {
	const range = document.createRange();
	range.selectNodeContents(button);
	const tops = [];
	for (const rect of range.getClientRects())
		if (rect.width > 0 && !tops.some((top) => Math.abs(top - rect.top) < rect.height / 2))
			tops.push(rect.top);
	return tops.length;
}

/** How many lines each metric header's text takes. */
function headerLines(page) {
	return page.$$eval(
		'#la-table thead th.la-th-metric .la-sort',
		(buttons, source) => {
			const lines = new Function(`return (${source})`)();
			return buttons.map((button) => ({ key: button.dataset.sort, lines: lines(button) }));
		},
		textLines.toString()
	);
}

/** One language: the headers, then the popovers of three of them. */
async function checkHeaders(browser, origin, lang) {
	const strings = stringsOf(lang);
	const context = await browser.newContext({ viewport: { width: 1280, height: 900 } });
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.goto(`${origin}/ui/layout_analysis/index.html?lang=${lang}&corpus=fr_nemolivier`);
	await openTable(page);
	await page.waitForSelector('#la-table thead th.la-th-metric');
	const headers = await page.$$eval(
		'#la-table thead th.la-th-metric',
		(cells, source) => {
			const lines = new Function(`return (${source})`)();
			return cells.map((th) => {
				const button = th.querySelector('.la-sort');
				return {
					key: button.dataset.sort,
					text: button.textContent,
					label: button.getAttribute('aria-label'),
					infos: th.querySelectorAll('.la-info').length,
					lines: lines(button)
				};
			});
		},
		textLines.toString()
	);
	assert.ok(headers.length >= 10, `${lang}: the ranking shows its metric columns`);
	for (const header of headers) {
		const name = strings[`layout_analysis.metric.${header.key}`];
		if (ACRONYMS[header.key]) {
			assert.equal(
				header.text,
				ACRONYMS[header.key],
				`${lang}: ${header.key} is headed by its acronym`
			);
			// The acronym first, as shown, then its words (WCAG 2.5.3).
			assert.equal(
				header.label,
				`${ACRONYMS[header.key]}, ${name.replace(/\s*[(（][A-Z]+[)）]\s*$/, '')}`,
				`${lang}: ${header.key}'s sort button is named in full`
			);
		} else assert.equal(header.text, name, `${lang}: ${header.key} is headed by its name`);
		assert.equal(header.infos, 1, `${lang}: ${header.key} has one « i »`);
		assert.ok(
			header.lines <= TWO_LINES,
			`${lang}: ${header.key} wraps on two lines at most (${header.lines.toFixed(2)})`
		);
	}
	// The runner's own sans-serif differs by OS: Linux's DejaVu Sans wrapped
	// a French header on three lines that Windows' Segoe UI kept on two. The
	// widest common one (Verdana, or DejaVu Sans where it is missing) must
	// hold too, whatever OS runs this.
	const wide = await page.addStyleTag({
		content: "#la-table thead { font-family: Verdana, 'DejaVu Sans', sans-serif; }"
	});
	for (const header of await headerLines(page))
		assert.ok(
			header.lines <= TWO_LINES,
			`${lang}: ${header.key} wraps on two lines at most in a wide font (${header.lines.toFixed(2)})`
		);
	await wide.evaluate((style) => style.remove());
	const sfb = await openFromKeyboard(page, 'sfb');
	assert.equal(
		sfb.name,
		strings['layout_analysis.metric.sfb'],
		`${lang}: the popover names SFB in full`
	);
	assert.equal(sfb.labelledBy, sfb.nameId, `${lang}: the dialog is named by the metric's name`);
	assert.deepEqual(sfb.texts, [strings['layout_analysis.info.sfb']], `${lang}: its definition`);
	assert.equal(
		sfb.formula,
		`${strings['layout_analysis.formula.label']} ${strings['layout_analysis.formula.bigrams']}`,
		`${lang}: a bigram share's formula`
	);
	assert.match(sfb.focused, /la-popover-close/, `${lang}: the focus moves into the popover`);
	await page.keyboard.press('Escape');
	assert.equal(await page.isHidden('#la-popover'), true, `${lang}: Escape closes the popover`);
	assert.equal(
		await page.evaluate(
			() => document.activeElement.closest('th').querySelector('.la-sort').dataset.sort
		),
		'sfb',
		`${lang}: the focus is back on the header's « i »`
	);
	const distance = await openFromKeyboard(page, 'distance');
	const key = await page.evaluate(() =>
		window.LAYOUT_ANALYSIS_INFO.measure(
			window.LAYOUT_ANALYSIS_DATA.model.key_unit_mm,
			2,
			window.LAYOUT_ANALYSIS_INFO.t('layout_analysis.unit.mm')
		)
	);
	assert.ok(
		distance.formula.includes(key) && key.includes('\u00a0'),
		`${lang}: the distance formula writes one key's width the page's way: ${distance.formula}`
	);
	await page.keyboard.press('Escape');
	const score = await openFromKeyboard(page, 'score');
	assert.equal(score.name, strings['layout_analysis.table.score'], `${lang}: the score's popover`);
	assert.ok(
		score.formula.endsWith(strings['layout_analysis.formula.score']),
		`${lang}: the score's formula`
	);
	await page.keyboard.press('Escape');
	// A row's percentile chip: the row opened its details on Enter and once
	// cancelled the key, so the chip's own popover never opened from the
	// keyboard and the focus was lost with the redrawn row. The row now opens
	// them through its name button and the pointer; the chip must still win.
	const chip = page.locator('#la-table tbody tr .la-pct').first();
	await chip.focus();
	await page.keyboard.press('Enter');
	await page.waitForSelector('#la-popover:not([hidden])', { timeout: 60000 });
	assert.equal(
		await chip.getAttribute('aria-expanded'),
		'true',
		`${lang}: Enter on a row's percentile chip opens its popover`
	);
	await page.keyboard.press('Escape');
	assert.equal(
		await chip.evaluate((node) => node === document.activeElement),
		true,
		`${lang}: Escape gives the focus back to the row's chip`
	);
	await checkFingeringKeys(page, lang);
	assert.deepEqual(errors, [], `${lang}: no page error`);
	await context.close();
}

/**
 * (studio-header-popovers) The ranking's compact headers and their popovers.
 * @param {import('playwright').Browser} browser
 * @param {string} origin - The loopback server of the shared tree.
 */
async function exerciseHeaderPopovers(browser, origin) {
	for (const lang of LANGS) await checkHeaders(browser, origin, lang);
	await checkPanelRefresh(browser, origin);
	await checkAnalysersScoring(browser, origin);
	await checkScoringKeepsPlace(browser, origin);
}

/**
 * (analysers-scoring-keeps-focus) The « Autres analyseurs » table is drawn
 * again while its layouts are scored, one per idle slice: each redraw once
 * built a new header, so the focus on an analyser's « i » or sort button fell
 * to the page and Enter opened nothing (the Studio keyboard walk on CI,
 * 2026-11-21). The idle slices are held until the « i » has the focus, so
 * the scoring redraws the table under it every time.
 */
async function checkAnalysersScoring(browser, origin) {
	const { context, page, errors } = await openUnscored(browser, origin);
	const info = page.locator('#la-analysers thead .la-info').first();
	await info.evaluate((node) => {
		window.__analyserInfo = node;
		node.focus();
	});
	await scoreAll(page);
	assert.deepEqual(
		await page.evaluate(() => ({
			kept: window.__analyserInfo.isConnected,
			focused: document.activeElement === window.__analyserInfo
		})),
		{ kept: true, focused: true },
		'the scoring redraws keep the analyser « i » and its focus'
	);
	await page.keyboard.press('Enter');
	assert.equal(
		await info.getAttribute('aria-expanded'),
		'true',
		'Enter on the analyser « i » opens its popover'
	);
	await page.keyboard.press('Escape');
	assert.deepEqual(errors, [], 'the other analysers: no page error');
	await context.close();
}

/**
 * (analysers-scoring-keeps-place) Each score that lands widens its column: a
 * focused sort button once left the screen by the right edge (the Studio
 * keyboard walk on CI, whose font is wider, 2026-12-24).
 */
async function checkScoringKeepsPlace(browser, origin) {
	const { context, page, errors } = await openUnscored(browser, origin);
	assert.deepEqual(
		outlineProblems(await page.evaluate(collectOutline)),
		[],
		'the unscored page and its table have two names'
	);
	const place = () =>
		page.evaluate(() => Math.round(document.activeElement.getBoundingClientRect().left));
	const sorts = page.locator('#la-analysers thead .la-sort');
	await sorts.nth(Math.floor((await sorts.count()) / 2)).focus();
	const width = () => page.locator('#la-analysers table').evaluate((node) => node.scrollWidth);
	const before = { place: await place(), width: await width() };
	await scoreAll(page);
	assert.ok((await width()) > before.width, 'the scores widen the table');
	assert.ok(
		Math.abs((await place()) - before.place) <= 1,
		'the focused sort button keeps its place while the columns widen'
	);
	assert.deepEqual(errors, [], 'the other analysers: no page error');
	await context.close();
}

/** The « Autres analyseurs » view with its scoring held (scoreAll releases it). */
async function openUnscored(browser, origin) {
	const context = await browser.newContext({ viewport: { width: 1280, height: 900 } });
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.goto(
		`${origin}/ui/layout_analysis/index.html?lang=fr&layouts=ergopti,azerty,bepo,qwerty`
	);
	await page.waitForSelector('#la-tab-analysers', { timeout: 120000 });
	await page.waitForFunction(() => !document.querySelector('[aria-busy="true"]'), null, {
		timeout: 120000
	});
	await page.evaluate(() => {
		const held = [];
		window.requestIdleCallback = (fn) => held.push(fn);
		window.__releaseIdle = () => {
			window.requestIdleCallback = (fn) => setTimeout(fn, 0);
			held.splice(0).forEach((fn) => setTimeout(fn, 0));
		};
	});
	await openView(page, 'analysers');
	await page.locator('#la-analysers thead .la-info').first().waitFor({ state: 'visible' });
	const pending = await page.evaluate(
		() =>
			Array.from(document.querySelectorAll('#la-analysers tbody td')).filter(
				(cell) => cell.textContent === '…'
			).length
	);
	assert.ok(pending > 0, 'the layouts are still to be scored');
	return { context, page, errors };
}

/** Lets the held scoring run to its end. */
async function scoreAll(page) {
	await page.evaluate(() => window.__releaseIdle());
	await page.waitForFunction(
		() =>
			!Array.from(document.querySelectorAll('#la-analysers tbody td')).some(
				(cell) => cell.textContent === '…'
			),
		null,
		{ timeout: 120000 }
	);
}

/**
 * (panel-refresh-keeps-popover) The editor's analysis panel: a render with
 * the same document (a tool-tab switch calls update() again) keeps the « i »
 * and its open popover, and a refresh that does redraw the table gives the
 * focus back, on Escape, to the « i » drawn in the old one's place.
 */
async function checkPanelRefresh(browser, origin) {
	const context = await browser.newContext({ viewport: { width: 1280, height: 900 } });
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.goto(`${origin}/ui/layout_editor/index.html?lang=fr`);
	const selector = '#la-live-panel .la-panel-metrics button[data-info="sfb"]';
	await page.waitForSelector(selector, { timeout: 120000 });
	// The panel's first analyses (the board drawn, the library ranked) settle.
	await page.waitForTimeout(3000);
	const settle = () => page.waitForTimeout(1500);
	await page.evaluate((s) => {
		window.__sfbInfo = document.querySelector(s);
		window.__sfbInfo.focus();
	}, selector);
	await page.keyboard.press('Enter');
	await page.waitForSelector('#la-popover:not([hidden])');
	await page.evaluate(() => window.layoutEditor.render());
	await settle();
	assert.deepEqual(
		await page.evaluate(() => ({
			open: !document.getElementById('la-popover').hidden,
			kept: window.__sfbInfo.isConnected,
			focus: document.activeElement.className
		})),
		{ open: true, kept: true, focus: 'la-popover-close' },
		'a render of the same document keeps the « i » and its open popover'
	);
	await page.keyboard.press('Escape');
	assert.equal(
		await page.evaluate(() => document.activeElement === window.__sfbInfo),
		true,
		'Escape gives the focus back to the « i »'
	);
	await page.keyboard.press('Enter');
	await page.waitForSelector('#la-popover:not([hidden])');
	// Another key colour: the panel analyses again and redraws its table.
	await page.evaluate(() => {
		const heat = document.getElementById('la-panel-heat');
		heat.value = Array.from(heat.options).find((option) => option.value !== heat.value).value;
		heat.dispatchEvent(new Event('change'));
	});
	await settle();
	assert.equal(
		await page.evaluate(() => window.__sfbInfo.isConnected),
		false,
		'the new analysis drew a new « i »'
	);
	await page.keyboard.press('Escape');
	assert.equal(
		await page.evaluate(
			(s) =>
				document.activeElement === document.querySelector(s) && document.activeElement.isConnected,
			selector
		),
		true,
		'Escape gives the focus to the « i » that replaced the opener'
	);
	assert.deepEqual(errors, [], 'the editor: no page error');
	await context.close();
}

/** Serves the shared tree read-only on loopback (a run of this module alone). */
function serve() {
	const root = shared();
	const server = http.createServer((request, response) => {
		const file = path.resolve(root, new URL(request.url, 'http://localhost').pathname.slice(1));
		if (!file.startsWith(root + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
			response.writeHead(404);
			response.end();
			return;
		}
		response.setHeader('Content-Type', TYPES[path.extname(file)] || 'application/octet-stream');
		fs.createReadStream(file).pipe(response);
	});
	return new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', () => resolve(server));
	});
}

async function main() {
	const { chromium } = require('playwright');
	const server = await serve();
	const browser = await chromium.launch();
	try {
		await exerciseHeaderPopovers(browser, `http://127.0.0.1:${server.address().port}`);
	} finally {
		await browser.close();
		server.close();
	}
	console.log('ok - studio headers');
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

module.exports = { exerciseHeaderPopovers };
