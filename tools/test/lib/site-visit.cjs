// tools/test/lib/site-visit.cjs

/**
 * ==============================================================================
 * MODULE: Site Visit
 * DESCRIPTION:
 * Serves a built site on loopback and opens its pages in a browser context
 * that never leaves it: requests to other hosts are answered by the smoke
 * gate's fixtures or refused, and a page is handed over once its frames, the
 * lazy ones included, and its requests have settled. The gates that open
 * every page of the site share it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const http = require('node:http');
const smoke = require('../browser/site-artifact-smoke.playwright.cjs');

// A frame that settles its scripts after load needs a quiet period.
const FRAME_QUIET_MS = 500;
const TIMEOUT_MS = 30000;

/**
 * Serves a site while a function uses it.
 * @param {string} site - The built site's folder.
 * @param {string} basePath - Its base path ('' or '/dev').
 * @param {function(string): Promise<*>} use - Receives the origin.
 * @returns {Promise<*>} What the function returns.
 */
async function withSite(site, basePath, use) {
	const server = http.createServer((request, response) =>
		smoke.serveRequest(site, basePath, request, response, [])
	);
	await new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', resolve);
	});
	try {
		return await use('http://127.0.0.1:' + server.address().port);
	} finally {
		await new Promise((resolve, reject) =>
			server.close((error) => (error ? reject(error) : resolve()))
		);
	}
}

/**
 * Opens a browser context closed to every other host.
 * @param {object} browser - A Playwright browser.
 * @param {string} origin - The served site (withSite).
 * @param {object} settings - The context's own settings (viewport, locale).
 * @param {function(object, Set): Promise<*>} visit - Receives the context and
 *   its requests in flight.
 * @returns {Promise<*>} What the visit returns.
 */
async function withSiteContext(browser, origin, settings, visit) {
	const context = await browser.newContext({ serviceWorkers: 'block', ...settings });
	try {
		context.setDefaultTimeout(TIMEOUT_MS);
		const inflight = new Set();
		context.on('request', (request) => {
			if (new URL(request.url()).origin === origin) inflight.add(request);
		});
		for (const settled of ['requestfinished', 'requestfailed'])
			context.on(settled, (request) => inflight.delete(request));
		await context.route('**/*', async (route) => {
			const url = route.request().url();
			if (new URL(url).origin === origin) return route.continue();
			const fixture = smoke.githubFixture(url);
			if (fixture === null) return route.abort();
			return route.fulfill({
				status: 200,
				contentType: 'application/json',
				headers: { 'Access-Control-Allow-Origin': '*' },
				body: JSON.stringify(fixture)
			});
		});
		return await visit(context, inflight);
	} finally {
		await context.close();
	}
}

/**
 * Opens one route and waits until its frames and requests settle.
 * @param {object} context - The browser context (withSiteContext).
 * @param {Set} inflight - Its requests in flight.
 * @param {string} address - The page's whole address.
 * @returns {Promise<{page: object, errors: string[]}>} The page, still open,
 *   and the errors its scripts raise.
 */
async function openSitePage(context, inflight, address) {
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.emulateMedia({ reducedMotion: 'reduce' });
	await loadSitePage(page, inflight, address);
	return { page, errors };
}

/**
 * Loads an address in an open page and waits until its frames and requests
 * settle, the lazy frames included.
 * @param {object} page - The page.
 * @param {Set} inflight - Its context's requests in flight.
 * @param {string} address - The page's whole address.
 */
async function loadSitePage(page, inflight, address) {
	const response = await page.goto(address, { waitUntil: 'networkidle' });
	assert.ok(response?.ok(), 'Address refused: ' + address);
	await page.locator('main').first().waitFor({ state: 'visible' });
	await smoke.settleFrames(page);
	// settleNetwork drops the requests of the previous, closed page: the frames
	// a walk scrolled into view there never finish.
	await smoke.settleNetwork(inflight, { quietMs: FRAME_QUIET_MS });
	// Lazy frames load when scrolled to: loaded later, they grow the page under
	// what is being measured. They are all loaded first, from the bottom.
	await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
	await smoke.settleFrames(page);
	await smoke.settleNetwork(inflight, { quietMs: FRAME_QUIET_MS });
	await page.evaluate(() => window.scrollTo(0, 0));
}

module.exports = { FRAME_QUIET_MS, loadSitePage, openSitePage, withSite, withSiteContext };
