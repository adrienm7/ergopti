// tools/test/browser/site-structure.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Site Structure Browser Regression
 * DESCRIPTION:
 * Drives a built static site in Chromium and WebKit, on desktop and phone
 * viewports: a home page that presents the products, the pages of the site with
 * their live parts, the Lab's workspace, and every former address (with its
 * anchors) forwarded by a prerendered redirect. Page errors, local HTTP failures and
 * unexpected remote requests fail the gate. CI runs it on the received
 * production site right after the artifact smoke test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const products = require('../../lib/product/products.cjs');
const { stripHtmlBlocks } = require('../../lib/text/html-strip.cjs');
const smoke = require('./site-artifact-smoke.playwright.cjs');
const { exerciseKeyboardBoard } = require('./site-keyboard-board.cjs');
const newPages = require('./site-new-pages.cjs');
const { exerciseBoardLayers } = require('./site-board-layers.cjs');
const { exercisePressedButtons, exercisePressedKeys } = require('./site-pressed-keys.cjs');
const { exerciseSiteDownloads } = require('./site-downloads.cjs');
const { exerciseComparisonTables } = require('./site-comparison-tables.cjs');
const { exerciseEntryFinder } = require('./site-entry-finder.cjs');
const { HANG_BOUND_MS } = require('../lib/hang-bound.cjs');
const { exerciseLab } = require('./site-lab.cjs');
const { exerciseLanguages } = require('./site-languages.cjs');
const { exerciseLiveParts } = require('./site-live-parts.cjs');
const { exerciseMotion } = require('./site-motion.cjs');
const {
	INTERNAL_ERROR,
	cutByLeaving,
	forgetReopened,
	networkProcessFate,
	networkProcesses,
	recordFailures
} = require('./site-page-failures.cjs');
const { exercisePreferences } = require('./site-preferences.cjs');

const { MENU, visit } = newPages;

/** What changed in each version of the layout, on the new site. */
const LAYOUT_VERSIONS = '/fr/learn/what-changed-in-each-ergopti-version';
// Former addresses and where each must land, anchors included.
const REDIRECTS = Object.freeze([
	['/editeur', '/fr/lab'],
	['/studio', '/fr/lab'],
	['/studio/', '/fr/lab'],
	['/editeur/', '/fr/lab'],
	['/studio/comparer', '/fr/lab/comparer'],
	['/studio/optimiser', '/fr/lab/optimiser'],
	['/studio/essayer?layout=ergopti', '/fr/lab/essayer?layout=ergopti'],
	['/studio/essayer?layout=ergopti#input-text', '/fr/lab/essayer?layout=ergopti#input-text'],
	['/ergopti-plus-old', '/ergoptia'],
	['/benchmarks', '/fr/compare'],
	['/ergopti/benchmarks', '/fr/compare'],
	['/informations', '/fr/learn/layouts/ergopti'],
	['/ergopti/informations', '/fr/learn/layouts/ergopti'],
	['/informations#changelog', LAYOUT_VERSIONS + '#changelog'],
	['/ergopti/informations/#changelog', LAYOUT_VERSIONS + '#changelog'],
	['/utilisation', '/fr/download#layout'],
	['/utilisation#linux', '/fr/download#linux'],
	['/ergopti/installation', '/fr/download#layout'],
	['/ergopti/installation#linux-solutions', '/fr/download/linux#problems'],
	['/utilisation#keyboard_emulation', '/fr/lab/essayer?layout=ergopti#keyboard_emulation'],
	// The former « Essayer » page is the Studio's tab on Ergopti (maintainer, 2026-11-21).
	['/ergopti/utilisation', '/fr/lab/essayer?layout=ergopti'],
	['/ergopti/utilisation#input-text', '/fr/lab/essayer?layout=ergopti#input-text'],
	// The app was renamed Ergoptia (v1.2.0): its overview, its sub-pages and
	// the anchors of the former one-page site.
	['/ergopti-plus', '/ergoptia'],
	['/ergopti-plus/', '/ergoptia'],
	['/ergopti-plus/presentation', '/ergoptia'],
	['/ergoptia/presentation', '/ergoptia'],
	['/ergopti-plus/hotstrings', '/ergoptia/text-expansion'],
	['/ergoptia/hotstrings', '/ergoptia/text-expansion'],
	['/ergopti-plus#ep-hotstrings', '/ergoptia/text-expansion#ep-hotstrings'],
	['/ergopti-plus/ia', '/ergoptia/ai'],
	['/ergoptia/ia', '/ergoptia/ai'],
	['/ergopti-plus/fonctionnalites', '/ergoptia/keys'],
	['/ergoptia/fonctionnalites#ep-metriques', '/ergoptia/statistics#ep-metriques'],
	['/ergopti-plus/configuration', '/ergoptia/settings'],
	['/ergoptia/configuration', '/ergoptia/settings'],
	['/ergopti-plus/installation#ep-telecharger', '/download#ep-telecharger'],
	['/ergoptia/installation', '/download'],
	['/ergopti/presentation', '/fr/ergopti'],
	// The blog joined the articles (maintainer, 2026-12-29).
	['/learn/blog', '/learn'],
	['/fr/learn/blog/', '/fr/learn'],
	['/learn/blog/rolls-or-alternation', '/learn/rolls-or-alternation'],
	['/fr/learn/blog/how-we-measure-sfb#', '/fr/learn/how-we-measure-sfb'],
	['/accessibilite', '/fr/accessibility'],
	['/ergopti-plus/faq', '/ergoptia/help'],
	['/ergoptia/faq', '/ergoptia/help'],
	['/ergopti-plus#ep-ia', '/ergoptia/ai#ep-ia'],
	['/ergopti-plus#ep-telecharger', '/download#ep-telecharger'],
	['/ergopti-plus#ep-faq', '/ergoptia/help#ep-faq'],
	['/ergopti-plus#ep-demo', '/ergoptia#ep-demo']
]);
const APP_ROUTE = `/${products.name('app', 'route')}`;
// WebKit once never answered an opening: it had followed the server's slash redirect, asked for
// the page and stayed on its blank one for ten minutes (run 52085243180). No page of the site
// was shown then, so the address is opened again; one that never opens still fails.
const BLANK = 'about:blank';
const OPENINGS = 3;
// WebKit also ends an opening by an error of its own before the site answers anything, at a
// different address each time (runs 52691673546, 52704415990, 52713343754). It may still show
// the page after saying so, hence this wait.
const SHOWN_AFTER_ERROR_MS = 5000;
const DESKTOP_VIEWPORT = Object.freeze({ width: 1440, height: 900 });
const PHONE_VIEWPORT = Object.freeze({ width: 390, height: 844 });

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
			// The former document is gone: its downloads may be cancelled already.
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

/**
 * Every former address lands on its new page, anchors included.
 * @returns {Promise<string[]>} The navigations WebKit gave up and that were then reached.
 */
async function exerciseRedirects(page, origin, basePath) {
	const reopened = [];
	for (const [from, to] of REDIRECTS) {
		const target = origin + basePath + to;
		// The meta refresh is for visitors without JavaScript: outside a
		// noscript it fires once the redirect page has loaded and races the
		// script's own navigation, which WebKit failed as an internal error.
		const html = await (await fetch(origin + basePath + from)).text();
		assert.doesNotMatch(
			stripHtmlBlocks(html, ['noscript']),
			/http-equiv=["']?refresh/i,
			'Former address ' + from + ' refreshes only without JavaScript'
		);
		// No client app boots on a prerendered redirect page, which is leaving:
		// SvelteKit's start wrote history and loaded its modules while the inline
		// replacement was pending, and WebKit stayed on the former address (or
		// failed those loads as internal errors).
		assert.doesNotMatch(
			html,
			/rel=["']?modulepreload|__sveltekit_|type=["']?module/i,
			'Former address ' + from + ' boots no client app'
		);
		reopened.push(...(await reachFormer(page.context(), origin, basePath, { from, target })));
	}
	return reopened;
}

/** Phone: the pages in a narrow window. */
async function exercisePhone(page, origin, basePath) {
	await page.setViewportSize(PHONE_VIEWPORT);
	try {
		await newPages.exercisePhone(page, origin, basePath, PHONE_VIEWPORT);
		await exerciseBoardLayers(page, origin, basePath, 'base');
		await exercisePressedButtons(page, origin, basePath);
	} finally {
		await page.setViewportSize(DESKTOP_VIEWPORT);
	}
}

/**
 * The whole structure check, in one browser page.
 * @returns {Promise<string[]>} See exerciseRedirects().
 */
async function exerciseSiteStructure(page, origin, basePath) {
	await newPages.exerciseHome(page, origin, basePath);
	await newPages.exerciseNewPages(page, origin, basePath);
	await newPages.exercisePlayground(page, origin, basePath);
	await newPages.exerciseKeyboardPackage(page, origin, basePath);
	await newPages.exerciseDocumentation(page, origin, basePath);
	await exercisePreferences(page, origin, basePath);
	await exerciseEntryFinder(page, origin, basePath);
	await exerciseComparisonTables(page, origin, basePath);
	await exerciseBoardLayers(page, origin, basePath, 'all');
	await exercisePressedKeys(page, origin, basePath);
	await exerciseLiveParts(page, origin, basePath);
	await exerciseSiteDownloads(page, origin, basePath, APP_ROUTE);
	await exerciseLanguages(page, origin, basePath);
	await exerciseMotion(page, origin, basePath);
	await exerciseKeyboardBoard(page, origin, basePath, visit);
	await exerciseLab(page, origin, basePath);
	const reopened = await exerciseRedirects(page, origin, basePath);
	await exercisePhone(page, origin, basePath);
	return reopened;
}

/**
 * GitHub Pages answers /x with a 301 to /x/ when the site has x/index.html and
 * no x.html; the former pages are written that way so both forms reach them.
 * The targets are listed from the built site once, so a redirect only ever
 * names one of its own directories: a requested path such as "//host" (with
 * the empty base path) is no target, where echoing it would send the browser
 * to another host.
 * @param {string} site Built site directory.
 * @param {string} basePath "" or "/dev".
 * @returns {Map<string, string>} Decoded path under the base, to its address with the slash.
 */
function directorySlashTargets(site, basePath) {
	const targets = new Map();
	const walk = (relative) => {
		for (const entry of fs.readdirSync(path.join(site, relative), { withFileTypes: true })) {
			if (!entry.isDirectory()) continue;
			const child = relative === '' ? entry.name : relative + '/' + entry.name;
			if (
				!path.posix.extname(child) &&
				fs.existsSync(path.join(site, child, 'index.html')) &&
				!fs.existsSync(path.join(site, child + '.html'))
			)
				targets.set(
					child,
					basePath + '/' + child.split('/').map(encodeURIComponent).join('/') + '/'
				);
			walk(child);
		}
	};
	walk('');
	return targets;
}

/**
 * The address a request is redirected to, if any.
 * @param {Map<string, string>} targets directorySlashTargets() result.
 * @param {string} basePath "" or "/dev".
 * @param {string} raw Request URL, path and query.
 * @returns {string|null} The address to redirect to, if any.
 */
function directorySlash(targets, basePath, raw) {
	const [pathname, query] = raw.split('?');
	if (!pathname.startsWith(basePath + '/')) return null;
	let relative;
	try {
		relative = decodeURIComponent(pathname.slice(basePath.length + 1));
	} catch {
		return null;
	}
	const target = targets.get(relative);
	if (target === undefined) return null;
	return query === undefined ? target : target + '?' + query;
}

/** Serve the built site on loopback and run the structure checks in one engine. */
async function runEngine(engine, site, basePath) {
	const serverErrors = [];
	const slashTargets = directorySlashTargets(site, basePath);
	const server = http.createServer((request, response) => {
		const slash = directorySlash(slashTargets, basePath, request.url);
		if (slash) {
			response.writeHead(301, { Location: slash });
			response.end();
			return;
		}
		smoke.serveRequest(site, basePath, request, response, serverErrors);
	});
	await new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', resolve);
	});
	try {
		const origin = 'http://127.0.0.1:' + server.address().port;
		const errors = [];
		const unanswered = [];
		let reopened = [];
		await smoke.withBrowser(engine, async (browser) => {
			const context = await browser.newContext({
				serviceWorkers: 'block',
				viewport: { ...DESKTOP_VIEWPORT }
			});
			try {
				// Listeners and routing sit on the context, so every page the
				// checks open (one per former address) is watched the same way.
				context.setDefaultTimeout(15000);
				recordFailures(context, origin, errors, unanswered);
				// The smoke test's inert fixtures answer the GitHub API;
				// any other remote request fails the gate.
				await context.route('**/*', async (route) => {
					const url = route.request().url();
					if (new URL(url).origin === origin) return route.continue();
					const fixture = smoke.githubFixture(url);
					if (fixture !== null)
						return route.fulfill({
							status: 200,
							contentType: 'application/json',
							headers: { 'Access-Control-Allow-Origin': '*' },
							body: JSON.stringify(fixture)
						});
					errors.push('Unexpected remote request: ' + url);
					return route.abort();
				});
				const page = await context.newPage();
				reopened = await exerciseSiteStructure(page, origin, basePath);
			} finally {
				await context.close();
			}
		});
		const failures = forgetReopened(errors, reopened).filter(
			(error) => !cutByLeaving(error, origin, unanswered)
		);
		assert.deepEqual(
			failures,
			[],
			'Browser or local resource failures: ' +
				failures.join('\n') +
				'\nRequests without an answer (a page that is left cuts its own):\n' +
				unanswered.join('\n')
		);
		assert.deepEqual(serverErrors, [], 'Static site server refused a resource');
	} finally {
		await new Promise((resolve, reject) =>
			server.close((error) => (error ? reject(error) : resolve()))
		);
	}
}

/** Check one built site directory under its declared base path in both CI engines. */
async function main(args = process.argv.slice(2)) {
	assert.equal(args.length, 2, 'Expected site-directory base-path (empty or /dev)');
	const [site, basePath] = [path.resolve(args[0]), args[1]];
	assert.ok(basePath === '' || basePath === '/dev', 'Unknown site base path');
	const playwright = require('playwright');
	// Side by side: each engine serves the site for itself and uses one core.
	const walks = await Promise.allSettled(
		['chromium', 'webkit'].map((name) =>
			runEngine(playwright[name], site, basePath).catch((cause) => {
				// Every failure of the walk names its engine, not only the redirects'.
				throw new Error(`${name} under "${basePath}": ${cause.message}`, { cause });
			})
		)
	);
	const failures = walks.flatMap(({ reason }) => reason ?? []);
	if (failures.length > 0)
		throw new AggregateError(failures, failures.map((failure) => failure.message).join('\n'));
	console.log(
		'Site structure: home, pages, live parts, Lab and former addresses PASS on desktop and phone in Chromium and WebKit.'
	);
}

module.exports = {
	MENU,
	HOME_CARDS: newPages.HOME_CARDS,
	REDIRECTS,
	exerciseSiteStructure,
	reachFormer,
	directorySlash,
	directorySlashTargets,
	runEngine,
	main
};
if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
