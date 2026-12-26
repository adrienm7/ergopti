// tools/test/browser/library-ranking.cjs

/**
 * ==============================================================================
 * MODULE: Published Ranking Browser Case
 * DESCRIPTION:
 * Opens the Lab's editor as the repository holds it and as the site publishes
 * it (site-library-ranking.cjs). Run by studio-try.playwright.cjs.
 *
 * WHAT IT PROVES:
 * 1. a visitor who changed nothing gets the published ranking, no library
 *    layout scored in the page, and the analysis reads the same, word for word;
 * 2. a visitor with another keyboard downloads no ranking and has one computed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../../lib/paths.cjs');
const { FILE, PAGE, libraryRanking } = require('../../build/site/site-library-ranking.cjs');

const PANEL_KEY = 'ergopti.layout_analysis.panel.v1';

/** Opens the editor, waits for its ranking, and returns what its analysis shows. */
async function analysis(browser, origin, { files, keyboard } = {}) {
	const context = await browser.newContext({ viewport: { width: 1280, height: 900 } });
	if (keyboard)
		await context.addInitScript(
			([key, saved]) => window.localStorage.setItem(key, saved),
			[PANEL_KEY, JSON.stringify({ keyboard })]
		);
	const page = await context.newPage();
	const errors = [];
	let downloads = 0;
	page.on('pageerror', (error) => errors.push(error.message));
	if (files)
		await page.route('**/ui/**', (route) => {
			const file = new URL(route.request().url()).pathname.slice(1);
			if (file === FILE) downloads++;
			if (!files.has(file)) return route.continue();
			const contentType = file.endsWith('.html') ? 'text/html' : 'text/javascript; charset=utf-8';
			return route.fulfill({ body: files.get(file), contentType });
		});
	// Counts the layouts the page scores for the ranking.
	await page.addInitScript(() => {
		window.__scored = 0;
		let ranking;
		Object.defineProperty(window, 'LAYOUT_ANALYSIS_RANKING', {
			configurable: true,
			get: () => ranking,
			set(module) {
				ranking = {
					...module,
					scoreOf(...args) {
						window.__scored++;
						return module.scoreOf(...args);
					}
				};
			}
		});
	});
	await page.goto(`${origin}/ui/${PAGE}/index.html?lang=en`);
	await page.waitForFunction(() =>
		/of \d{3}/.test(document.querySelector('.la-panel-score')?.textContent || '')
	);
	const shown = await page.evaluate(() => ({
		scored: window.__scored,
		headline: document.querySelector('.la-panel-score').textContent,
		metrics: Array.from(
			document.querySelectorAll('#la-live-panel tr[data-metric]'),
			(row) => row.textContent
		)
	}));
	assert.deepEqual(errors, []);
	await context.close();
	return { ...shown, downloads };
}

/**
 * @param {import('playwright').Browser} browser
 * @param {string} origin - The server of the shared tree.
 */
async function exerciseLibraryRanking(browser, origin) {
	const files = libraryRanking((page) => fs.readFileSync(shared('ui', page, 'index.html'), 'utf8'));
	const computed = await analysis(browser, origin);
	const published = await analysis(browser, origin, { files });
	assert.ok(computed.scored > 800, `${computed.scored} layouts scored without the ranking`);
	assert.equal(published.scored, 0, 'the published ranking leaves no layout to score');
	assert.equal(published.downloads, 1);
	assert.equal(published.headline, computed.headline);
	assert.ok(published.metrics.length > 10);
	assert.deepEqual(published.metrics, computed.metrics);
	const other = await analysis(browser, origin, { files, keyboard: 'ansi' });
	assert.equal(other.downloads, 0, 'another keyboard downloads no ranking');
	assert.equal(other.scored, computed.scored);
}

module.exports = { exerciseLibraryRanking };
