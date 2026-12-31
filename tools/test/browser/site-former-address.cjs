// tools/test/browser/site-former-address.cjs

/**
 * ==============================================================================
 * MODULE: Opening A Former Address Of The Site
 * DESCRIPTION:
 * Opens an address the site no longer uses and requires the browser to end on its new
 * page. An opening the browser gave up before it showed anything is made again; a page
 * that leads elsewhere, and an address that never opens, fail with every hop.
 * site-structure.playwright.cjs runs this, and test-site-former-address.cjs holds it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { HANG_BOUND_MS } = require('../lib/hang-bound.cjs');
const { MENU } = require('./site-new-pages.cjs');
const {
	INTERNAL_ERROR,
	networkProcessFate,
	networkProcesses
} = require('./site-page-failures.cjs');

// WebKit once never answered an opening: it had followed the server's slash redirect, asked for
// the page and stayed on its blank one for ten minutes (run 52085243180). No page of the site
// was shown then, so the address is opened again; one that never opens still fails.
const BLANK = 'about:blank';
const OPENINGS = 3;
// WebKit also ends an opening by an error of its own before the site answers anything, at a
// different address each time (runs 52691673546, 52704415990, 52713343754). It may still show
// the page after saying so, hence this wait.
const SHOWN_AFTER_ERROR_MS = 5000;

/**
 * The engine a page runs in, so a failure names it (both engines run the walk).
 * @param {import('playwright').Page} page Any page of the walk.
 * @returns {string} "chromium" or "webkit".
 */
function browserName(page) {
	return page.context().browser().browserType().name();
}

/**
 * Record each hop of a page's navigations and every request it has not
 * finished, so a former address that never lands says where it stopped:
 * the server's slash redirect, the inline replacement, or a resource the
 * parser waited on before reaching it.
 * @param {import('playwright').Page} page Fresh page, before its first navigation.
 * @param {string[]} givenUp Receives the address of each navigation WebKit ended by an
 *   error of its own.
 * @returns {{report: function(): string}} Readable trace, pending requests last.
 */
function traceHops(page, givenUp) {
	const start = Date.now();
	const lines = [];
	const pending = new Set();
	const note = (text) => lines.push('  +' + (Date.now() - start) + ' ms ' + text);
	page.on('request', (request) => {
		pending.add(request);
		if (request.isNavigationRequest()) note('navigation request ' + request.url());
	});
	page.on('response', (response) => {
		if (response.request().isNavigationRequest())
			note('navigation response ' + response.status() + ' ' + response.url());
	});
	page.on('requestfinished', (request) => pending.delete(request));
	page.on('requestfailed', (request) => {
		pending.delete(request);
		const reason = request.failure().errorText;
		note('failed ' + request.url() + ' ' + reason);
		if (request.isNavigationRequest() && reason === INTERNAL_ERROR) givenUp.push(request.url());
	});
	page.on('framenavigated', (frame) => {
		if (frame === page.mainFrame()) note('committed ' + frame.url());
	});
	return {
		report: () =>
			lines.concat([...pending].map((request) => '  still pending ' + request.url())).join('\n')
	};
}

/**
 * Hold every resource a former address's page asks for until the page has
 * forwarded. A former page must leave before any download: its forward once
 * came after the template's parser-blocking script, and a runner slow to serve
 * that script kept WebKit or Chromium on /studio/ for the whole wait. Holding
 * the downloads turns that timing into a certain failure.
 * @param {import('playwright').Page} page Fresh page, before its first navigation.
 * @param {string} formerPath Former address under the base path, without query or anchor.
 */
async function holdUntilForwarded(page, formerPath) {
	const former = formerPath.replace(/\/$/, '');
	const held = [];
	let forwarded = false;
	await page.route('**/*', async (route) => {
		const request = route.request();
		if (forwarded) return route.fallback();
		if (!request.isNavigationRequest()) {
			held.push(route);
			return undefined;
		}
		// The slash redirect (/studio to /studio/) is still the former address.
		if (new URL(request.url()).pathname.replace(/\/$/, '') !== former) {
			forwarded = true;
			// The former document is gone: its downloads may be canceled already.
			for (const pending of held.splice(0)) await pending.fallback().catch(() => {});
		}
		return route.fallback();
	});
}

/**
 * Opens one former address in a page of its own: a long-lived page sometimes never
 * settled the navigation after one that was replaced while it loaded.
 * @param {import('playwright').BrowserContext} context Its browser context.
 * @param {string} origin Address of the server.
 * @param {string} basePath Base path of the site.
 * @param {{from: string, target: string}} address The former address, and where it must land.
 * @param {string[]} givenUp Receives the navigations WebKit ended by an error of its own.
 * @returns {Promise<string>} Empty once its page stands on the target; the hops when the
 *   browser never showed one page of the site.
 * @throws {AssertionError} When a page of the site was shown and led elsewhere.
 */
async function openFormer(context, origin, basePath, { from, target }, givenUp) {
	const fresh = await context.newPage();
	const hops = traceHops(fresh, givenUp);
	const serving = networkProcesses();
	try {
		await holdUntilForwarded(fresh, basePath + from.split(/[?#]/)[0]);
		// The page is replaced while it opens, and WebKit once told that as an internal
		// error of this navigation. Where the document ends up is what is judged below.
		let opening = '';
		await fresh.goto(origin + basePath + from, { waitUntil: 'commit' }).catch((error) => {
			opening = '\nIts opening said: ' + error.message;
		});
		// WebKit can lose the events of the replaced navigation: its load,
		// and once on the runner the commit waitForURL waited 15 s for. The
		// document itself is asked where it stands until it names the target,
		// and the page's own menu proves it rendered.
		const opened = Date.now();
		const deadline = opened + HANG_BOUND_MS;
		const fate = () => networkProcessFate(serving, networkProcesses());
		let landed = '';
		while (landed !== target && Date.now() < deadline) {
			// A document being replaced has no context left to answer: asked again.
			landed = await fresh.evaluate(() => location.href).catch(() => landed);
			const refused =
				opening.includes(INTERNAL_ERROR) && Date.now() - opened > SHOWN_AFTER_ERROR_MS;
			if (landed === BLANK && (refused || opening.includes('Timeout')))
				return hops.report() + opening + fate();
			if (landed !== target) await new Promise((resolve) => setTimeout(resolve, 100));
		}
		const where = `Former address ${from} in ${browserName(fresh)}, hops:\n`;
		const trace = landed === target ? '' : hops.report() + opening + fate();
		assert.equal(landed, target, where + trace);
		await fresh.locator(MENU).waitFor({ state: 'attached' });
		// Closed while its downloads still connect, a page crashes WebKit's network process
		// (libsoup uses the request it had canceled), and the next opening pays for it.
		await fresh.waitForLoadState('networkidle');
		return '';
	} finally {
		await fresh.close();
	}
}

/**
 * Opens a former address until the browser shows a page, which must then be its target.
 * @returns {Promise<string[]>} The navigations WebKit ended by an error of its own before the
 *   target was reached: it also writes each in the console, for forgetReopened().
 */
async function reachFormer(context, origin, basePath, address) {
	const stuck = [];
	const givenUp = [];
	while (stuck.length < OPENINGS) {
		const hops = await openFormer(context, origin, basePath, address, givenUp);
		if (hops === '') return givenUp;
		console.log(`Former address ${address.from} opened again, hops:\n${hops}`);
		stuck.push(hops);
	}
	assert.fail(`Former address ${address.from} never opened, hops:\n${stuck.join('\n')}`);
}

module.exports = { reachFormer };
