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
const TIMEOUT_MS = 60000;
// Longest a page may wait without one request starting or ending: a page that
// still loads on a busy machine is slow, not stuck.
const STALL_MS = 60000;
const POLL_MS = 50;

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
 * Shows the framed screens in the walked language: the Lab names one in its
 * frames' address (?lang=fr), though the screens are translated in all of them.
 * A screen that does not read its address reads the locale a host seeds.
 */
async function frameLanguage(context, language) {
	await context.addInitScript((code) => (window._i18n_locale = code), language);
	const asks = (url) => (url.searchParams.get('lang') ?? language) !== language;
	await context.route(asks, (route) => {
		const url = new URL(route.request().url());
		url.searchParams.set('lang', language);
		return route.fulfill({ status: 302, headers: { Location: url.href } });
	});
}

/** Fails when a framed screen is not in the language its address asks for. */
async function assertFrameLanguage(frame) {
	const { searchParams, pathname } = new URL(frame.url());
	const asked = searchParams.get('lang');
	if (frame === frame.page().mainFrame() || !asked) return;
	const shown = await frame.evaluate(() => document.documentElement.lang);
	assert.equal(shown.slice(0, 2), asked, pathname + ' in the walked language');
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

/** Whether a request no longer holds its page: its frame is gone, or shows what it asked for. */
async function isAnswered(request) {
	const frame = request.frame();
	if (frame.isDetached()) return true;
	if (!request.isNavigationRequest() || frame.url() !== request.url()) return false;
	return frame.evaluate(() => document.readyState === 'complete').catch(() => false);
}

/**
 * Waits until a page's own requests are answered and no script asks for more.
 * The wait lasts as long as requests come and go: only a page where none moves
 * for a whole STALL_MS fails, so the load of the machine cannot fail a walk.
 * @param {object} page - The page.
 * @param {Set} inflight - Its context's requests in flight.
 * @param {{quietMs?: number, stallMs?: number}} [limits]
 */
async function settleRequests(
	page,
	inflight,
	{ quietMs = FRAME_QUIET_MS, stallMs = STALL_MS } = {}
) {
	let known = null;
	let movedAt = Date.now();
	for (;;) {
		const own = [];
		for (const request of inflight)
			if (request.frame().page() === page && !(await isAnswered(request))) own.push(request);
		if (!known || own.length !== known.length || own.some((each, index) => each !== known[index]))
			movedAt = Date.now();
		known = own;
		const still = Date.now() - movedAt;
		if (!own.length && still >= quietMs) return;
		assert.ok(
			still < stallMs,
			`No request moved for ${stallMs} ms: ` + own.map((request) => request.url()).join(', ')
		);
		await new Promise((resolve) => setTimeout(resolve, POLL_MS));
	}
}

/**
 * Forgets the navigations of a page that a newer one replaced. A press on a link
 * may start one just before the page is opened again: the browser then drops it
 * without always saying so, and it would hold the page until the stall limit.
 * @param {object} page - The page.
 * @param {Set} inflight - Its context's requests in flight.
 * @param {object} shown - The navigation request whose answer the page shows.
 */
function dropReplacedNavigations(page, inflight, shown) {
	for (const request of inflight)
		if (request !== shown && request.isNavigationRequest() && request.frame() === page.mainFrame())
			inflight.delete(request);
}

/**
 * Loads an address in an open page and waits until its frames and requests
 * settle, the lazy frames included. The requests are followed here: Playwright's
 * « networkidle » sometimes never comes for a page with a frame (3 loads of the
 * Lab in 450), though both are whole and nothing is in flight any more.
 * @param {object} page - The page.
 * @param {Set} inflight - Its context's requests in flight.
 * @param {string} address - The page's whole address.
 */
async function loadSitePage(page, inflight, address) {
	const open = () => page.goto(address, { waitUntil: 'load' });
	const response = await open().catch((error) => {
		// The press before may still be leaving for another page: that one arrives first.
		if (!/interrupted by another navigation/.test(error.message)) throw error;
		return page.waitForLoadState('load').then(open);
	});
	assert.ok(response?.ok(), 'Address refused: ' + address);
	dropReplacedNavigations(page, inflight, response.request());
	await page.locator('main').first().waitFor({ state: 'visible' });
	await smoke.settleFrames(page);
	await settleRequests(page, inflight);
	// Lazy frames load when scrolled to: loaded later, they grow the page under
	// what is being measured. They are all loaded first, from the bottom.
	await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
	await smoke.settleFrames(page);
	await settleRequests(page, inflight);
	await page.evaluate(() => window.scrollTo(0, 0));
}

module.exports = {
	FRAME_QUIET_MS,
	assertFrameLanguage,
	frameLanguage,
	loadSitePage,
	openSitePage,
	settleRequests,
	dropReplacedNavigations,
	withSite,
	withSiteContext
};
