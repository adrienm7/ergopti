// tools/test/browser/site-search.cjs

/**
 * ==============================================================================
 * MODULE: Site Search Checks
 * DESCRIPTION:
 * The search of the site in a real browser: the dialog over a page, then the
 * search page. site-new-pages.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/**
 * The search opens over the page from its keys and its button, answers there, is walked with the
 * arrows and gives the page back as it was.
 */
async function exerciseSearchDialog(page) {
	const button = page.locator('.search-button');
	const dialog = page.locator('.search-dialog');
	const field = dialog.locator('#query');
	const address = page.url();
	await button.focus();
	await page.keyboard.press('Control+k');
	await dialog.waitFor({ state: 'visible' });
	await page.waitForFunction(() => document.activeElement.matches('.search-dialog #query'));
	await page.keyboard.type('kanata');
	const results = dialog.locator('ol a');
	await results.first().waitFor({ state: 'visible' });
	assert.match(await dialog.locator('[role=status]').textContent(), /\d/);
	await page.keyboard.press('ArrowDown');
	const focused = (locator) => locator.evaluate((node) => node === document.activeElement);
	assert.ok(await focused(results.first()), 'The down arrow goes to the first result');
	await page.keyboard.press('ArrowUp');
	assert.ok(await focused(field), 'The up arrow comes back to the field');
	await page.keyboard.press('Escape');
	await dialog.waitFor({ state: 'hidden' });
	await page.waitForFunction(() => document.activeElement.matches('.search-button'));
	assert.equal(page.url(), address, 'The search over a page keeps its address');
	await button.click();
	await dialog.waitFor({ state: 'visible' });
	await dialog.locator('.search-close').click();
	await dialog.waitFor({ state: 'hidden' });
}

/**
 * Both ways to search, then a search typed before its script.
 * @param {object} page A page of the site, already open.
 * @param {string} origin The served site's origin.
 * @param {string} basePath "" or "/dev".
 * @param {(page: object, origin: string, basePath: string, route: string) => Promise<unknown>} visit
 *   Opens a route.
 */
async function exerciseSearch(page, origin, basePath, visit) {
	await exerciseSearchDialog(page);
	// The search page answers from the same index and keeps the query in the address.
	await visit(page, origin, basePath, '/search');
	await page.locator('#query').fill('kanata');
	await page.locator('search ol a').first().waitFor({ state: 'visible' });
	assert.match(await page.locator('search [role=status]').textContent(), /\d/);
	assert.equal(new URL(page.url()).searchParams.get('q'), 'kanata');
	const found = await page
		.locator('search ol a')
		.first()
		.evaluate((link) => link.href);
	assert.ok(found.startsWith(origin + basePath + '/'), 'A result stays in this site: ' + found);
	const answer = await page.request.get(found);
	assert.ok(answer.ok(), 'The first result opens: ' + found);
	await exerciseEarlySearch(page, origin, basePath);
}

/**
 * The search page on a slow network: what is typed before its script comes is kept and searched.
 * The address once wrote over it, and no result ever came.
 */
async function exerciseEarlySearch(page, origin, basePath) {
	const script = '**/js/search.js';
	let deliver;
	const typed = new Promise((resolve) => (deliver = resolve));
	await page.route(script, async (route) => {
		await typed;
		await route.continue();
	});
	try {
		// Its script holds the load of the page back, so only the first bytes are waited for.
		await page.goto(origin + basePath + '/search', { waitUntil: 'commit' });
		await page.locator('#query').fill('kanata');
		deliver();
		await page.locator('search ol a').first().waitFor({ state: 'visible' });
		assert.equal(await page.locator('#query').inputValue(), 'kanata');
		await page.waitForLoadState('networkidle');
	} finally {
		deliver();
		await page.unroute(script);
	}
}

module.exports = { exerciseSearch };
