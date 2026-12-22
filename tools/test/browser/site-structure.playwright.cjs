// tools/test/browser/site-structure.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Site Structure Browser Regression
 * DESCRIPTION:
 * Drives a built static site in Chromium and WebKit, on desktop and phone
 * viewports, against the structure the maintainer set on 2026-11-14: a short
 * home page presenting the three products, a three-entry header menu with an
 * icon each, the layout version selector only on the Disposition Ergopti
 * pages, the local navigation of each section, Ergoptia sub-pages that render
 * only their own sections, and every former address (with its anchors)
 * forwarded by a prerendered redirect. Page errors, local HTTP failures and
 * unexpected remote requests fail the gate. CI runs it on the received
 * production site right after the artifact smoke test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/products.cjs');
const { stripHtmlBlocks } = require('../../lib/html-strip.cjs');
const { isNewPage } = require('../lib/site-frames.cjs');
const smoke = require('./site-artifact-smoke.playwright.cjs');
const { exerciseKeyboardBoard } = require('./site-keyboard-board.cjs');

// Header menu: the three products, in the maintainer's order.
const MENU = Object.freeze([
	['disposition', 'Ergopti', '/ergopti'],
	['ergoptia', 'Ergoptia', '/ergoptia'],
	['lab', 'Lab', '/lab']
]);
// The new pages' header, by the names of apps/site/src/web/lib/navigation.js, and
// the sections of the two product pages, in order. Their words come from the catalogue.
const NEW_HEADER = Object.freeze([
	['layout', '/ergopti'],
	['app', '/ergoptia'],
	['lab', '/lab'],
	['learn', '/learn'],
	['compare', '/compare'],
	['developers', '/developers'],
	['search', '/search']
]);
const HOME_CARDS = Object.freeze([
	['layout', '/ergopti'],
	['app', '/ergoptia'],
	['lab', '/lab'],
	['trainer', '/lab/ergotype']
]);
const APP_SECTIONS = Object.freeze(['expansion', 'features', 'taphold', 'privacy', 'download']);
// The new pages this check visits: the home page and those of the header.
const NEW_PAGES = ['/', ...NEW_HEADER.map(([, route]) => route)].filter(isNewPage);
// Ergopti Studio tabs: the editor, the layout comparison, the layout optimizer
// and the typing try (maintainer, 2026-11-21).
const STUDIO_TABS = Object.freeze([
	['/lab', 'Éditer'],
	['/lab/comparer', 'Comparer'],
	['/lab/optimiser', 'Optimiser'],
	['/lab/essayer', 'Essayer'],
	// The typing trainer's tab shows its product name (manifest/products.json).
	['/lab/ergotype', products.name('trainer', 'display')]
]);
// Where the layout version selector must and must not be.
const VERSION_SELECTOR = Object.freeze({
	present: ['/ergopti/presentation', '/ergopti/benchmarks'],
	absent: ['/', '/ergopti', '/ergoptia', '/ergoptia/hotstrings', '/lab']
});
// The floating button that shows the Ergopti layout belongs to the layout
// pages only (maintainer, 2026-11-14).
// How long a former address may take to land on its new page.
const REDIRECT_TIMEOUT_MS = 15000;
const REFERENCE_KEYBOARD = Object.freeze({
	present: ['/ergopti/presentation', '/ergopti/benchmarks', '/ergopti/informations'],
	absent: [
		'/',
		'/ergopti',
		'/ergoptia',
		'/ergoptia/installation',
		'/lab',
		'/lab/comparer',
		'/lab/optimiser',
		'/lab/essayer',
		'/lab/ergotype'
	]
});
// Each Ergoptia page renders exactly these sections, so a page never pays
// for another one's demos, frames and images.
const ERGOPTI_PLUS_SECTIONS = Object.freeze({
	'/ergoptia/presentation': ['ep-pourqui', 'ep-ergopti', 'ep-comparatif'],
	'/ergoptia/hotstrings': ['ep-hotstrings', 'ep-remplacements', 'ep-perso-hotstrings'],
	'/ergoptia/fonctionnalites': ['ep-tapholds', 'ep-raccourcis', 'ep-trackpad', 'ep-metriques'],
	'/ergoptia/installation': ['ep-demarrer', 'ep-telecharger']
});
// Former addresses and where each must land, anchors included.
const REDIRECTS = Object.freeze([
	['/editeur', '/lab'],
	['/studio', '/lab'],
	['/studio/', '/lab'],
	['/editeur/', '/lab'],
	['/studio/comparer', '/lab/comparer'],
	['/studio/optimiser', '/lab/optimiser'],
	['/studio/essayer?layout=ergopti', '/lab/essayer?layout=ergopti'],
	['/studio/essayer?layout=ergopti#input-text', '/lab/essayer?layout=ergopti#input-text'],
	['/ergopti-plus-old', '/ergoptia'],
	['/benchmarks', '/ergopti/benchmarks'],
	['/informations', '/ergopti/informations'],
	['/informations#changelog', '/ergopti/informations#changelog'],
	['/informations/#changelog', '/ergopti/informations#changelog'],
	['/utilisation', '/ergopti/installation'],
	['/utilisation#linux', '/ergopti/installation#linux'],
	['/utilisation#keyboard_emulation', '/lab/essayer?layout=ergopti#keyboard_emulation'],
	// The former « Essayer » page is the Studio's tab on Ergopti (maintainer, 2026-11-21).
	['/ergopti/utilisation', '/lab/essayer?layout=ergopti'],
	['/ergopti/utilisation#input-text', '/lab/essayer?layout=ergopti#input-text'],
	// The app was renamed Ergoptia (v1.2.0): its overview, its sub-pages and
	// the anchors of the former one-page site.
	['/ergopti-plus', '/ergoptia'],
	['/ergopti-plus/', '/ergoptia'],
	['/ergopti-plus/presentation', '/ergoptia/presentation'],
	['/ergopti-plus/hotstrings', '/ergoptia/hotstrings'],
	['/ergopti-plus/ia', '/ergoptia/ai'],
	['/ergoptia/ia', '/ergoptia/ai'],
	['/ergopti-plus/fonctionnalites', '/ergoptia/fonctionnalites'],
	['/ergopti-plus/configuration', '/ergoptia/settings'],
	['/ergoptia/configuration', '/ergoptia/settings'],
	['/ergopti-plus/installation#ep-telecharger', '/ergoptia/installation#ep-telecharger'],
	['/ergopti-plus/faq', '/ergoptia/help'],
	['/ergoptia/faq', '/ergoptia/help'],
	['/ergopti-plus#ep-ia', '/ergoptia/ai#ep-ia'],
	['/ergopti-plus#ep-telecharger', '/ergoptia/installation#ep-telecharger'],
	['/ergopti-plus#ep-faq', '/ergoptia/help#ep-faq'],
	['/ergopti-plus#ep-demo', '/ergoptia#ep-demo']
]);
// The hotstring catalogue the drivers load, which the Hotstrings page lists.
const HOTSTRINGS_CATALOGUE = path.resolve(
	__dirname,
	'../../../apps/ergoptia/_shared/hotstrings/data/catalogue'
);
const DESKTOP_VIEWPORT = Object.freeze({ width: 1440, height: 900 });
const PHONE_VIEWPORT = Object.freeze({ width: 390, height: 844 });

/** The header menu a route must have: the new pages' or the former frame's. */
function menuOf(route) {
	return isNewPage(route) ? '#site-menu' : '#menu-pages';
}

/** Visit a route and wait for the header of its frame. */
async function visit(page, origin, basePath, route) {
	const response = await page.goto(origin + basePath + route, { waitUntil: 'networkidle' });
	assert.ok(response?.ok(), 'Route refused: ' + route);
	await page.locator(menuOf(route)).waitFor({ state: 'attached' });
}

/** Header menu: three products in order, each with its icon and the current one marked. */
async function expectMenu(page, current) {
	const entries = await page.locator('#menu-pages > a').evaluateAll((links) =>
		links.map((link) => ({
			product: link.dataset.product,
			title: link.querySelector('.title').textContent.replace(/\s+/g, ''),
			icon: link.querySelector('img.product-icon')?.naturalWidth > 0,
			current: link.getAttribute('aria-current') === 'page'
		}))
	);
	assert.deepEqual(
		entries,
		MENU.map(([product, title]) => ({ product, title, icon: true, current: product === current })),
		'Header menu: three products with icons, current one marked'
	);
}

/** The new pages' words: the site's own catalogue, read as the pages read it. */
async function siteWords() {
	const lib = (file) => pathToFileURL(path.join(repoPaths.abs('site.lib'), file)).href;
	const { createTranslator, productNames } = await import(lib('i18n/core.js'));
	const catalogue = JSON.parse(
		fs.readFileSync(path.join(repoPaths.abs('site.lib'), 'i18n/locales/en.json'), 'utf8')
	);
	return createTranslator('en-GB', catalogue, productNames(products.manifest)).t;
}

/** The new header: every section in order, by name, the current one marked. */
async function expectNewHeader(page, origin, basePath, t, current) {
	const entries = await page.locator('#site-menu a').evaluateAll((links) =>
		links.map((link) => ({
			name: link.textContent.trim(),
			href: link.href,
			current: link.getAttribute('aria-current') === 'page'
		}))
	);
	assert.deepEqual(
		entries,
		NEW_HEADER.map(([id, route]) => ({
			name: t(`nav.${id}`),
			href: origin + basePath + route,
			current: route === current
		})),
		'New header: every section, the current one marked'
	);
}

/** A new page is a document: no script but the search page's own, no layout that scrolls sideways. */
async function expectNewPage(page, origin, basePath, t, route) {
	await visit(page, origin, basePath, route);
	await expectNewHeader(page, origin, basePath, t, route);
	const shape = await page.evaluate(() => ({
		headings: document.querySelectorAll('h1').length,
		main: document.querySelectorAll('main#content').length,
		scripts: [...document.scripts]
			.filter((script) => script.type !== 'application/ld+json')
			.map((script) => new URL(script.src || 'inline:').pathname.split('/').at(-1)),
		sideways: document.documentElement.scrollWidth > document.documentElement.clientWidth
	}));
	assert.deepEqual(
		shape,
		{
			headings: 1,
			main: 1,
			scripts: route === '/search' ? ['search.js'] : [],
			sideways: false
		},
		'New page ' + route
	);
}

/** Bounding boxes of the home page cards, after checking their names and targets. */
async function homeCards(page, origin, basePath, t) {
	const rows = await page.locator('.tools > li').evaluateAll((cards) =>
		cards.map((card) => ({
			name: card.querySelector('h3').textContent.trim(),
			href: card.querySelector('a').href,
			box: card.getBoundingClientRect().toJSON()
		}))
	);
	assert.deepEqual(
		rows.map(({ name, href }) => ({ name, href })),
		HOME_CARDS.map(([id, route]) => ({
			name: t(`products.${id}`),
			href: origin + basePath + route
		})),
		'Home presents the four tools in order'
	);
	return rows.map((row) => row.box);
}

/** The letters a drawn board shows, by key id order, against the layout's own file. */
async function expectDrawnLayout(page) {
	const { visibleText } = await import('@ergopti/keyviz');
	const model = await siteLayoutModel('ergopti/ergopti.keylayout');
	const drawn = await page
		.locator('.board .keyviz-key:not(.keyviz-function) .keyviz-legend')
		.allTextContents();
	const expected = Object.values(model.keys)
		.map((cells) => cells.base)
		.filter((cell) => cell?.kind === 'text' && cell.text.trim())
		.map((cell) => visibleText(cell.text));
	assert.ok(expected.length >= 40, 'The layout file has its characters');
	for (const text of expected)
		assert.ok(drawn.includes(text), `The board shows « ${text} » of the layout's file`);
}

/** Home: the title, the board drawn from the layout's file and the four tools. */
async function exerciseHome(page, origin, basePath) {
	const t = await siteWords();
	await expectNewPage(page, origin, basePath, t, '/');
	assert.equal(await page.locator('h1').textContent(), t('home.hero.title'));
	await expectDrawnLayout(page);
	const boxes = await homeCards(page, origin, basePath, t);
	assert.ok(
		boxes[0].y === boxes[1].y && boxes[2].y === boxes[3].y && boxes[2].y > boxes[0].y,
		'Desktop shows the four tools two by two'
	);
	// A former home anchor stays on the page, which leads to the layout.
	await page.goto(origin + basePath + '/#keyboard_frequences');
	assert.equal(await page.locator('.hero a[href$="ergopti"]').isVisible(), true);
}

/** The other new pages of the header, and the two product pages' own content. */
async function exerciseNewPages(page, origin, basePath) {
	const t = await siteWords();
	for (const route of NEW_PAGES) await expectNewPage(page, origin, basePath, t, route);
	await visit(page, origin, basePath, '/ergopti');
	assert.equal(await page.locator('h1').textContent(), t('products.layout'));
	await expectDrawnLayout(page);
	await visit(page, origin, basePath, '/ergoptia');
	const ids = await page
		.locator('main section[id]')
		.evaluateAll((sections) => sections.map((section) => section.id));
	assert.deepEqual(ids, [...APP_SECTIONS], 'The app page shows its sections in order');
	const local = await page
		.locator('main nav a')
		.evaluateAll((links) => links.map((link) => new URL(link.href).hash.slice(1)));
	assert.deepEqual(local, [...APP_SECTIONS], 'The local navigation names each section');
	// The theme choice needs no script: the page repaints from its radio alone.
	const ground = () => page.evaluate(() => getComputedStyle(document.body).backgroundColor);
	await page.locator('.themes label', { hasText: t('site.footer.theme_light') }).click();
	const light = await ground();
	await page.locator('.themes label', { hasText: t('site.footer.theme_dark') }).click();
	assert.notEqual(await ground(), light, 'The dark choice repaints the page');
	// The search answers from its index and keeps the query in the address.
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
}

/**
 * Each framed page (driver window, Studio tab) loads once: hydration once replaced the
 * prerendered (relative) frame address with the client's absolute one, which
 * reloaded every window and cut off its first load. The frames are lazy, so
 * the first one is brought into view before its load is awaited.
 */
async function expectSingleFrameLoads(
	page,
	origin,
	basePath,
	route,
	frames = '.frame-wrap iframe'
) {
	const loads = [];
	const record = (request) => {
		if (request.isNavigationRequest() && request.frame() !== page.mainFrame())
			loads.push(request.url());
	};
	page.on('request', record);
	try {
		await visit(page, origin, basePath, route);
		const first = page.locator(frames + '[src]').first();
		await first.waitFor({ state: 'attached' });
		// The frames are lazy: a browser starts one only near the viewport, and
		// how near depends on the engine and the connection (WebKit waits until
		// it is close; on a phone the first window sits screens below the fold).
		// Scroll to it as a reader does, so the frame starts in every engine.
		await first.scrollIntoViewIfNeeded();
		await page.waitForFunction((selector) => {
			const frame = document.querySelector(selector);
			return Boolean(
				frame && frame.contentWindow && frame.contentWindow.location.href !== 'about:blank'
			);
		}, frames + '[src]');
		await smoke.settleFrames(page);
		// Hydration ran before networkidle; give a late replacement time to show.
		await page.waitForTimeout(500);
	} finally {
		page.off('request', record);
	}
	assert.ok(loads.length > 0, 'The page embeds framed pages: ' + route);
	assert.equal(
		new Set(loads).size,
		loads.length,
		'Each framed page loads once: ' + loads.join(', ')
	);
}

/** Version selector only on the layout pages; section navigation marks the page. */
/**
 * (benchmarks-shared-engine) The benchmark page's results are the Studio's own
 * Comparer, framed: the shared library ranked by the shared engine on a shared
 * corpus, opened on French text on an ISO keyboard, with no screenshot, PDF
 * report or list of its own; the frame grows to the Comparer's height.
 * @param {import('playwright').Page} page - On /ergopti/benchmarks.
 */
async function exerciseBenchmarks(page) {
	const frame = page.locator('iframe.benchmark-frame');
	await frame.waitFor({ state: 'attached' });
	await frame.scrollIntoViewIfNeeded();
	assert.match(
		(await frame.getAttribute('src')) || '',
		/layout_analysis\/index\.html\?lang=fr&corpus=fr_nemolivier&keyboard=iso$/
	);
	const comparer = page.frameLocator('iframe.benchmark-frame');
	await page.waitForFunction(() => {
		const doc = document.querySelector('iframe.benchmark-frame').contentDocument;
		return Boolean(
			doc && doc.querySelectorAll('#la-results[aria-busy="false"] #la-table tbody tr').length > 0
		);
	});
	assert.equal(await comparer.locator('#la-corpus').inputValue(), 'fr_nemolivier');
	assert.equal(await comparer.locator('#la-keyboard').inputValue(), 'iso');
	assert.ok(
		await comparer.locator('#la-table tbody tr', { hasText: 'Ergopti' }).count(),
		'Ergopti is ranked among the library layouts'
	);
	await page.waitForFunction(
		() => document.querySelector('iframe.benchmark-frame').getBoundingClientRect().height > 600
	);
	assert.equal(
		await page.locator('img[alt^="Screenshot de benchmark sur le clavier"]').count(),
		0,
		'No result screenshot beside the live comparison'
	);
	assert.equal(
		await page.locator('embed[src*="benchmarks/ergol"], a[href*="benchmarks/ergol"]').count(),
		0,
		'No archived Ergo-L report beside the live comparison (maintainer, 2026-11-15)'
	);
}

async function exerciseSections(page, origin, basePath) {
	for (const route of VERSION_SELECTOR.present) {
		await visit(page, origin, basePath, route);
		await page.locator('#version-selection').waitFor({ state: 'visible' });
		await expectMenu(page, 'disposition');
	}
	for (const route of REFERENCE_KEYBOARD.present) {
		await visit(page, origin, basePath, route);
		await page.locator('#afficher-clavier-reference').waitFor({ state: 'visible' });
	}
	for (const route of REFERENCE_KEYBOARD.absent) {
		await visit(page, origin, basePath, route);
		assert.equal(
			await page.locator('#afficher-clavier-reference, #clavier-ref').count(),
			0,
			'No reference keyboard on ' + route
		);
	}
	for (const route of VERSION_SELECTOR.absent) {
		await visit(page, origin, basePath, route);
		assert.equal(
			await page.locator('#version-selection, #layout-selection').count(),
			0,
			'No selector on ' + route
		);
	}
	await visit(page, origin, basePath, '/ergopti/benchmarks');
	const current = page.locator('nav.subnav a[aria-current="page"]');
	assert.equal(await current.textContent(), 'Benchmarks');
	await exerciseBenchmarks(page);
	await Promise.all([
		page.waitForURL(origin + basePath + '/ergopti/informations'),
		page.locator('nav.subnav a[href$="ergopti/informations"]').click()
	]);
	await page.locator('#changelog').waitFor({ state: 'attached' });
	assert.equal(await current.textContent(), 'Informations');

	for (const [route, ids] of Object.entries(ERGOPTI_PLUS_SECTIONS)) {
		await visit(page, origin, basePath, route);
		await expectMenu(page, 'ergoptia');
		const shown = await page
			.locator('section[id^="ep-"]')
			.evaluateAll((sections) => sections.map((section) => section.id));
		assert.deepEqual(shown, ids, 'Ergoptia page renders only its own sections: ' + route);
		// The contents were once built before the page chose the visitor's system, so one led nowhere.
		const dead = await page
			.locator('a.toc-link')
			.evaluateAll((links) =>
				links
					.map((link) => decodeURIComponent(link.hash.slice(1)))
					.filter((id) => !document.getElementById(id))
			);
		assert.deepEqual(dead, [], 'Every entry of the contents leads to its heading: ' + route);
		assert.equal(await page.locator('nav.subnav a[aria-current="page"]').count(), 1);
	}
	await expectSingleFrameLoads(page, origin, basePath, '/ergoptia/hotstrings');
	// The Ergoptia version (the release the page resolved) shows on its pages.
	await page.locator('.ep-version', { hasText: /^Ergoptia v\d/ }).waitFor();

	await visit(page, origin, basePath, '/lab');
	await expectMenu(page, 'lab');
	assert.equal((await page.locator('h1').first().textContent()).trim(), 'Ergopti Lab');
	assert.equal(await page.title(), 'Ergopti Lab');
	for (const [route, current] of STUDIO_TABS) {
		await visit(page, origin, basePath, route);
		await expectMenu(page, 'lab');
		const tabs = await page
			.locator('nav.subnav a')
			.evaluateAll((links) =>
				links.map((link) => [link.textContent.trim(), link.getAttribute('aria-current') === 'page'])
			);
		assert.deepEqual(
			tabs,
			STUDIO_TABS.map(([, label]) => [label, label === current]),
			'Studio tabs on ' + route
		);
	}
	for (const [route] of STUDIO_TABS)
		await expectSingleFrameLoads(page, origin, basePath, route, 'main iframe');
	for (const [route] of STUDIO_TABS) await expectStudioWorkspace(page, origin, basePath, route);
}

/**
 * Ergopti Studio is an app-like workspace (maintainer, 2026-11-14): no title
 * block, introduction or table of contents around the tool, whose frame
 * spans the full width and reaches the bottom of the screen.
 */
async function expectStudioWorkspace(page, origin, basePath, route) {
	await visit(page, origin, basePath, route);
	assert.equal(await page.locator('#sidebar, .bloc-introduction').count(), 0, 'Bare workspace');
	const frame = page.locator('main iframe.studio-frame');
	await frame.waitFor({ state: 'visible' });
	const box = await frame.boundingBox();
	const viewport = page.viewportSize();
	// The workspace fills the screen and the page itself never scrolls: a page
	// taller than the screen shows a classic scrollbar (WebKit, desktop Chrome
	// on Windows and Linux) that narrows the tool, which headless Chromium hides.
	const overflow = await page.evaluate(
		() => document.documentElement.scrollHeight - window.innerHeight
	);
	assert.ok(
		overflow <= 1,
		`The page around the Studio does not scroll on ${route} (${overflow} px)`
	);
	assert.ok(
		box.x <= 1 && Math.abs(box.x + box.width - viewport.width) <= 1,
		'Studio frame spans the full width on ' + route
	);
	assert.ok(
		Math.abs(box.y + box.height - viewport.height) <= 2,
		'Studio frame reaches the bottom of the screen on ' + route
	);
	// The tab bar continues the top menu's dark band, in the menu's style: no
	// page background between the header, the tabs and the tool (maintainer,
	// 2026-11-15), and text tabs, not pills. The band is the whole bar (the
	// Studio's name, its tabs and « Apparence », 2026-11-18), not the tabs
	// alone, which share its width with the name.
	const bar = await page.evaluate(() => {
		const band = document.querySelector('.studio-shell .studio-bar');
		const nav = band.querySelector('nav.subnav');
		const header = document.querySelector('header');
		const tab = nav.querySelector('a');
		return {
			background: getComputedStyle(band).backgroundColor,
			tabsBackground: getComputedStyle(nav).backgroundColor,
			headerBackground: getComputedStyle(header).backgroundColor,
			top: band.getBoundingClientRect().top,
			bottom: band.getBoundingClientRect().bottom,
			// On a phone the dev banner is a band right under the header.
			headerBottom: Math.max(
				header.getBoundingClientRect().bottom,
				...[...document.querySelectorAll('.banner')]
					.filter((banner) => getComputedStyle(banner).transform === 'none')
					.map((banner) => banner.getBoundingClientRect().bottom)
			),
			left: band.getBoundingClientRect().left,
			width: band.getBoundingClientRect().width,
			tabRadius: getComputedStyle(tab).borderTopLeftRadius
		};
	});
	assert.equal(
		bar.background,
		bar.headerBackground,
		'Studio tab bar in the header color on ' + route
	);
	assert.equal(
		bar.tabsBackground,
		bar.headerBackground,
		'Studio tabs in the header color on ' + route
	);
	assert.ok(
		Math.abs(bar.top - bar.headerBottom) <= 1,
		'Studio tab bar under the header on ' + route
	);
	assert.ok(Math.abs(bar.bottom - box.y) <= 1, 'Studio frame right under the tab bar on ' + route);
	assert.ok(
		bar.left <= 1 && Math.abs(bar.width - viewport.width) <= 1,
		'Studio tab bar spans the width'
	);
	assert.equal(bar.tabRadius, '0px', 'Studio tabs are text links, not pills, on ' + route);
}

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
 * @returns {{report: function(): string}} Readable trace, pending requests last.
 */
function traceHops(page) {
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
		note('failed ' + request.url() + ' ' + request.failure().errorText);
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

/** Every former address lands on its new page, anchors included. */
async function exerciseRedirects(page, origin, basePath) {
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
		// failed those loads as internal errors). An anchor moved off a live
		// page (/#keyboard_frequences) is forwarded by that page's own app.
		if (html.includes('__ergoptiLegacyRedirect'))
			assert.doesNotMatch(
				html,
				/rel=["']?modulepreload|__sveltekit_|type=["']?module/i,
				'Former address ' + from + ' boots no client app'
			);
		// The redirect replaces the location while the first page is still
		// loading; a long-lived page then sometimes never settled its next
		// navigation, so each former address opens in a page of its own.
		const fresh = await page.context().newPage();
		const hops = traceHops(fresh);
		try {
			if (html.includes('__ergoptiLegacyRedirect'))
				await holdUntilForwarded(fresh, basePath + from.split(/[?#]/)[0]);
			await fresh.goto(origin + basePath + from, { waitUntil: 'commit' });
			// WebKit can lose the events of the replaced navigation: its load,
			// and once on the runner the commit waitForURL waited 15 s for. The
			// document itself is asked where it stands until it names the target,
			// and the page's own menu proves it rendered.
			const deadline = Date.now() + REDIRECT_TIMEOUT_MS;
			let landed = '';
			while (landed !== target && Date.now() < deadline) {
				// A document being replaced has no context left to answer: asked again.
				landed = await fresh.evaluate(() => location.href).catch(() => landed);
				if (landed !== target) await new Promise((resolve) => setTimeout(resolve, 100));
			}
			assert.equal(
				landed,
				target,
				'Former address ' + from + ' in ' + browserName(page) + ', hops:\n' + hops.report()
			);
			await fresh.locator(menuOf(to)).waitFor({ state: 'attached' });
		} finally {
			await fresh.close();
		}
	}
}

/** Phone: stacked home cards, a folding menu, section tabs inside the screen. */
async function exercisePhone(page, origin, basePath) {
	await page.setViewportSize(PHONE_VIEWPORT);
	try {
		const words = await siteWords();
		await visit(page, origin, basePath, '/');
		const boxes = await homeCards(page, origin, basePath, words);
		assert.ok(
			boxes.every(
				(box, index) =>
					Math.abs(box.x - boxes[0].x) < 1 &&
					box.x >= 0 &&
					box.x + box.width <= PHONE_VIEWPORT.width &&
					(index === 0 || box.y > boxes[index - 1].y)
			),
			'Phone stacks the product cards inside the viewport'
		);
		for (const route of NEW_PAGES) await expectNewPage(page, origin, basePath, words, route);
		await visit(page, origin, basePath, '/');
		const lab = page.locator('#site-menu a[href$="lab"]');
		assert.equal(await lab.isVisible(), false, 'The new phone menu starts closed');
		await page.locator('.menu-button').click();
		await lab.waitFor({ state: 'visible' });
		await page.keyboard.press('Escape');
		await lab.waitFor({ state: 'hidden' });
		await page.locator('.menu-button').click();
		await Promise.all([page.waitForURL(origin + basePath + '/lab'), lab.click()]);
		// A new page opens the former frame as a document: it settles before it is left.
		await page.waitForLoadState('networkidle');
		// The whole keyboard is wider than a phone: its box scrolls to the last key.
		await visit(page, origin, basePath, '/ergopti');
		const reach = await page.locator('.board .scroll').evaluate((box) => {
			box.scrollLeft = box.scrollWidth;
			const keys = [...box.querySelectorAll('.keyviz-button')].map((key) =>
				key.getBoundingClientRect()
			);
			return {
				last: Math.max(...keys.map((key) => key.right)) - box.getBoundingClientRect().right,
				narrowest: Math.min(...keys.map((key) => key.width))
			};
		});
		assert.ok(reach.last <= 1, `The keyboard's box scrolls to its last key: ${reach.last} px left`);
		assert.ok(reach.narrowest >= 44, `A key is a finger wide: ${reach.narrowest} px`);
		await visit(page, origin, basePath, '/ergoptia/installation');
		const menuHeight = () => page.locator('#menu').evaluate((menu) => menu.clientHeight);
		assert.equal(await menuHeight(), 0, 'Phone menu starts folded');
		await page.locator('label.menu-icon').click();
		await page.waitForFunction(() => document.getElementById('menu').clientHeight > 0);
		await expectMenu(page, 'ergoptia');
		const studio = page.locator('#menu-pages a[data-product="lab"]');
		await studio.waitFor({ state: 'visible' });
		await Promise.all([page.waitForURL(origin + basePath + '/lab'), studio.click()]);

		for (const [route] of STUDIO_TABS) await expectStudioWorkspace(page, origin, basePath, route);
		for (const route of ['/ergopti/informations', '/ergoptia/installation']) {
			await visit(page, origin, basePath, route);
			const tab = page.locator('nav.subnav a[aria-current="page"]');
			await tab.waitFor({ state: 'visible' });
			const box = await tab.boundingBox();
			assert.ok(
				box.x >= 0 && box.x + box.width <= PHONE_VIEWPORT.width,
				'Current section tab is in view on a phone: ' + route
			);
			assert.ok(
				(await page.evaluate(() => document.documentElement.scrollWidth)) <= PHONE_VIEWPORT.width,
				'No sideways page scroll on a phone: ' + route
			);
		}
	} finally {
		await page.setViewportSize(DESKTOP_VIEWPORT);
	}
}

/**
 * (dead-key-legend) The site's keyboard shows a dead key as its bare accent,
 * marked (@ergopti/keyviz), never as a combining mark on a dotted circle, and
 * says it is a dead key in its name.
 */
async function exerciseDeadKeyLegends(page, origin, basePath) {
	await visit(page, origin, basePath, '/ergopti/presentation');
	const dead = page.locator('#keyboard_presentation .keyviz-key.keyviz-has-dead');
	await dead.first().waitFor({ state: 'attached' });
	const keys = await dead.evaluateAll((nodes) =>
		nodes.map((node) => ({
			id: node.dataset.keyId,
			label: node.querySelector('.keyviz-button').getAttribute('aria-label'),
			texts: [...node.querySelectorAll('.keyviz-kind-dead')].map((text) => text.textContent)
		}))
	);
	assert.ok(keys.length > 0, 'The Ergopti keyboard shows dead keys');
	for (const key of keys) {
		assert.ok(key.texts.length > 0, `Dead key ${key.id} carries the dead legend class`);
		assert.ok(
			key.texts.every((text) => !text.includes('\u25cc')),
			`Dead key ${key.id} without a dotted circle`
		);
		assert.match(key.label, /touche morte/, `Dead key ${key.id} is named as one`);
	}
	assert.ok(
		keys.some((key) => key.texts.includes('^')),
		'The circumflex dead key reads as « ^ »'
	);
}

/**
 * (studio-site-handoff) The site's two framed Studio pages share one keyboard
 * format, and the editor's « Compare with other layouts » opens « Comparer »
 * with the edited layout ranked, as the app's Studio window does.
 */
async function exerciseStudioHandoff(page, origin, basePath) {
	await visit(page, origin, basePath, '/lab');
	const editor = page.frameLocator('iframe.studio-frame');
	await editor.locator('#le-board .keyviz-legend.keyviz-kind-dead').first().waitFor();
	await editor.locator('#le-board-format').selectOption('65');
	await editor.locator('#la-panel-compare').click();
	await page.waitForURL(origin + basePath + '/lab/comparer');
	const comparer = page.frameLocator('iframe.studio-frame');
	// (compare-shows-ranking) A fresh visit opens on « Home », but the handed
	// layout asks for a comparison: its ranking is shown, not hidden behind it.
	await comparer.locator('#la-results[aria-busy="false"] #la-table tbody tr').first().waitFor();
	assert.equal(
		await comparer.locator('#la-tab-overview').getAttribute('aria-selected'),
		'true',
		'the handoff shows the ranking'
	);
	assert.equal(
		await comparer.locator('#la-format').inputValue(),
		'65',
		"the Comparer keeps the editor's format"
	);
	await comparer
		.locator('#la-table tbody tr', { hasText: 'Ma disposition (d’après Ergopti)' })
		.first()
		.waitFor({ timeout: 20000 });
	// (compare-reuses-editor-entry) The handed layout is the editor_… entry the
	// Comparer lists from the editor frame: one row, not a copy beside it.
	assert.equal(
		await comparer
			.locator('#la-layout-list .la-layout', { hasText: 'Ma disposition (d’après Ergopti)' })
			.count(),
		1,
		'the edited layout is listed once'
	);
	// The format chosen in the Comparer is the editor's next time; the choice
	// sits in « Home », with the Comparer's other controls.
	await comparer.locator('#la-tab-home').click();
	await comparer.locator('#la-format').selectOption('tkl');
	await visit(page, origin, basePath, '/lab');
	await page.frameLocator('iframe.studio-frame').locator('#le-board').waitFor();
	assert.equal(
		await page.frameLocator('iframe.studio-frame').locator('#le-board-format').inputValue(),
		'tkl',
		'the editor takes the format chosen in the Comparer'
	);
	// (editor-layouts-in-comparer) The layout open in the editor frame is in the
	// Comparer frame's list on a later visit, the handoff long taken.
	await visit(page, origin, basePath, '/lab/comparer');
	const later = page.frameLocator('iframe.studio-frame');
	// The list sits folded in « Home », the tab the visitor chose last.
	assert.equal(await later.locator('#la-tab-home').getAttribute('aria-selected'), 'true');
	await later.locator('#la-layouts-box > summary').click();
	await later
		.locator('#la-layout-list .la-layout', { hasText: 'Ma disposition (d’après Ergopti)' })
		.first()
		.waitFor();
}

/**
 * The layout model a site keyboard draws, read here from the same .keylayout
 * by the same package, so the drawing is checked against the file itself.
 * The site serves the registry as it is (manifest/paths.json public map), so
 * the registry folder is the file the site serves, built or not.
 * @param {string} file - A path under the layout registry.
 * @returns {Promise<object>}
 */
async function siteLayoutModel(file) {
	const { parseKeylayout } = await import('@ergopti/keyviz');
	const text = fs.readFileSync(repoPaths.abs('layouts.registry', file), 'utf8');
	return parseKeylayout(text, { convention: 'iso' });
}

/** The text of one legend of a drawn key, or null when the key shows none. */
function drawnLegend(board, id) {
	return board
		.locator(`.keyviz-key[data-key-id="${id}"]`)
		.evaluate((node) => node.querySelector('.keyviz-legend')?.textContent ?? null);
}

/**
 * (keylayout-keyboard) The drawing renders the layout's .keylayout through
 * @ergopti/keyviz: a named group of keys, each a button named by its
 * characters, the base layer showing the file's characters, every dead key of
 * the Shift AltGr layer marked and named, and a dead key showing what it gives.
 */
async function exerciseGeneratedKeyboard(page, origin, basePath) {
	const { visibleText } = await import('@ergopti/keyviz');
	const model = await siteLayoutModel('ergopti/ergopti.keylayout');
	await visit(page, origin, basePath, '/ergopti/presentation');
	const board = page.locator('#keyboard_presentation');
	await board.locator('.keyviz-key[data-key-id="KeyA"]').waitFor({ state: 'attached' });
	const svg = board.locator('svg.keyviz');
	assert.equal(await svg.getAttribute('role'), 'group', 'The keyboard drawing is a group');
	assert.ok(await svg.getAttribute('aria-label'), 'The keyboard drawing is named');
	const keys = await board.locator('.keyviz-button').evaluateAll((nodes) =>
		nodes.map((node) => ({
			role: node.getAttribute('role'),
			label: node.getAttribute('aria-label')
		}))
	);
	assert.ok(keys.length >= 60, 'The ISO drawing shows its keys');
	assert.ok(
		keys.every((key) => key.role === 'button' && key.label),
		'Each key is a named button'
	);
	assert.ok(
		await board.locator('table.keyviz-table').count(),
		'The same data is offered as a table'
	);
	const layer = page.locator('#keyboard-layer-presentation');
	await layer.selectOption('Primary');
	const letters = ['KeyA', 'KeyS', 'KeyD', 'KeyQ', 'KeyW', 'KeyE', 'Digit1', 'Comma'];
	for (const id of letters) {
		const cell = model.keys[id].base;
		await page.waitForFunction(
			([key, expected]) =>
				document.querySelector(`#keyboard_presentation [data-key-id="${key}"] .keyviz-legend`)
					?.textContent === expected,
			[id, visibleText(cell.text)]
		);
	}
	await layer.selectOption('ShiftAltGr');
	await board.locator('.keyviz-dead').first().waitFor({ state: 'attached' });
	const dead = Object.entries(model.keys).filter(
		([, cells]) => cells.shift_option?.kind === 'dead'
	);
	assert.ok(dead.length >= 5, 'The Shift AltGr layer of the file has dead keys');
	for (const [id] of dead)
		assert.match(
			await board.locator(`[data-key-id="${id}"] > .keyviz-button`).getAttribute('aria-label'),
			/^touche morte /,
			`Dead key on ${id} is named`
		);
	await layer.selectOption('Primary');
	const circumflex = Object.entries(model.keys).find(
		([, cells]) => cells.base?.kind === 'dead' && cells.base.terminator === '^'
	);
	assert.ok(circumflex, 'Ergopti has a circumflex dead key on its base layer');
	await board.locator(`[data-key-id="${circumflex[0]}"]`).click();
	const outputs = model.deadKeys[circumflex[1].base.state].keys;
	// An open dead key shows the keycap view: the capital is printed, as « A » is
	// without it, and the key's name says the character drawn.
	for (const id of ['KeyA', 'KeyE']) {
		const { shift } = outputs[id];
		assert.equal(
			await drawnLegend(board, id),
			shift.text,
			`The circumflex shows ${shift.text} on ${id}`
		);
		const name = await board
			.locator(`[data-key-id="${id}"] > .keyviz-button`)
			.getAttribute('aria-label');
		assert.ok(name.includes(shift.text), `${id} is named with ${shift.text}: ${name}`);
	}
	assert.equal(
		await board
			.locator(`[data-key-id="${circumflex[0]}"] > .keyviz-button`)
			.getAttribute('aria-pressed'),
		'true',
		'The open dead key says it is pressed'
	);
	await board.locator(`[data-key-id="${circumflex[0]}"] > .keyviz-button`).press('Escape');
	await layer.selectOption('Visuel');
}

/**
 * (other-layout-keyboard) The same drawing shows another layout from its own
 * .keylayout: « Bépo » in the layout select beside the version select
 * (maintainer, 2026-11-24; Ergopti first) shows bépo's characters, disables
 * the Ergopti version select, lists bépo's dead keys in the layer select and
 * its circumflex shows what it gives; « Ergopti » brings Ergopti back.
 */
async function exerciseOtherLayoutKeyboard(page, origin, basePath) {
	const { visibleText } = await import('@ergopti/keyviz');
	const model = await siteLayoutModel('bepo/bepo.keylayout');
	await visit(page, origin, basePath, '/ergopti/presentation');
	const select = page.locator('#layout-selection');
	assert.deepEqual(
		await select.locator('option').evaluateAll((nodes) => nodes.map((node) => node.value)),
		['ergopti', 'bepo'],
		'The layout select offers Ergopti first, then bépo'
	);
	assert.equal(await select.inputValue(), 'ergopti', 'Ergopti is drawn by default');
	await select.selectOption('bepo');
	assert.ok(
		await page.locator('#version-selection').isDisabled(),
		'The Ergopti version select is off while bépo is drawn'
	);
	const board = page.locator('#keyboard_presentation');
	await page.locator('#keyboard-layer-presentation').selectOption('Primary');
	for (const id of ['KeyQ', 'KeyW', 'KeyE', 'KeyA'])
		await page.waitForFunction(
			([key, expected]) =>
				document.querySelector(`#keyboard_presentation [data-key-id="${key}"] .keyviz-legend`)
					?.textContent === expected,
			[id, visibleText(model.keys[id].base.text)]
		);
	const options = await page
		.locator('#keyboard-layer-presentation option')
		.evaluateAll((nodes) => nodes.map((node) => node.value));
	const circumflex = Object.entries(model.keys).find(
		([, cells]) => cells.base?.kind === 'dead' && cells.base.terminator === '^'
	);
	assert.ok(circumflex, 'bépo has its circumflex dead key on the base layer');
	assert.ok(
		options.includes('dead:' + circumflex[1].base.state),
		"The layer select offers bépo's circumflex"
	);
	assert.ok(!options.includes('Layer'), 'bépo has no Ergopti+ layer');
	await board.locator(`[data-key-id="${circumflex[0]}"]`).click();
	const outputs = model.deadKeys[circumflex[1].base.state].keys;
	// The keycap view of an open dead key prints capitals, as on Ergopti's board.
	for (const id of ['KeyA', 'KeyF'])
		assert.equal(
			await drawnLegend(board, id),
			outputs[id].shift.text,
			`the circumflex gives ${outputs[id].shift.text}`
		);
	await select.selectOption('ergopti');
	assert.ok(
		!(await page.locator('#version-selection').isDisabled()),
		'The version select is back with Ergopti'
	);
	await page.locator('#keyboard-layer-presentation').selectOption('Visuel');
}

/**
 * The ★ replacements of the magic key catalogue, read here straight from the
 * TOML files the drivers load: the language-neutral file then each language
 * pack _index.toml declares for it, every section table in sections_order.
 * @returns {Array<{section: string, title: {fr: string, en: string}, rows: string[][]}>}
 */
function catalogueReplacements() {
	const { parse } = require('smol-toml');
	const read = (file) => parse(fs.readFileSync(path.join(HOTSTRINGS_CATALOGUE, file), 'utf8'));
	const index = read('_index.toml');
	const files = ['magickey.toml'];
	for (const pack of index.languages.order)
		if (index.languages[pack].categories_order.includes('magickey'))
			files.push(pack + '/magickey.toml');
	return files.flatMap((file) => {
		const doc = read(file);
		const tables = Object.keys(doc).filter((key) => key !== '_meta');
		const ordered = doc._meta.sections_order.filter((name) => tables.includes(name));
		assert.deepEqual([...ordered].sort(), [...tables].sort(), file + ': every table is ordered');
		return ordered.map((section) => ({
			section,
			title: doc._meta.sections[section],
			rows: doc[section].flatMap((table) =>
				Object.entries(table).map(([trigger, entry]) => [trigger, entry.output])
			)
		}));
	});
}

/**
 * The Hotstrings page lists every section and every entry of the magic key
 * catalogue (maintainer, 2026-11-22), each section a disclosure that opens
 * from the keyboard, and its search narrows the list to the matches.
 */
async function exerciseTextReplacements(page, origin, basePath) {
	const expected = catalogueReplacements();
	assert.ok(expected.length > 0 && expected.every((group) => group.rows.length > 0));
	await visit(page, origin, basePath, '/ergoptia/hotstrings');
	const region = page.locator('#ep-remplacements');
	const read = () =>
		region.locator('details.rep-group').evaluateAll((groups) =>
			groups.map((group) => ({
				section: group.dataset.section,
				hidden: group.hidden,
				label: group.querySelector('summary .rep-label').textContent,
				rows: [...group.querySelectorAll('tbody tr')].map((row) =>
					[...row.cells].map((cell) => cell.textContent)
				)
			}))
		);
	const lang = await page.evaluate(() => document.documentElement.lang);
	assert.deepEqual(
		await read(),
		expected.map((group) => ({
			section: group.section,
			hidden: false,
			label: group.title[lang],
			rows: group.rows
		})),
		'Every ★ replacement of the catalogue is listed, section by section'
	);
	const headers = await region
		.locator('table.rep-table')
		.first()
		.evaluate((table) => ({
			caption: table.caption?.textContent ?? '',
			scopes: [...table.tHead.rows[0].cells].map((cell) => cell.tagName + ':' + cell.scope)
		}));
	assert.equal(headers.caption, expected[0].title[lang], 'Each table is captioned');
	assert.deepEqual(headers.scopes, ['TH:col', 'TH:col'], 'Each table has column headers');

	// The disclosure opens from the keyboard.
	const first = region.locator('details.rep-group').first();
	await first.locator('summary').focus();
	await page.keyboard.press('Enter');
	assert.equal(await first.evaluate((group) => group.open), true, 'Enter opens a section');

	// A search keeps only the matching rows and unfolds their sections.
	const [trigger, output] = expected.at(-1).rows[0];
	await region.getByRole('searchbox').fill(trigger);
	const found = (await read()).filter((group) => !group.hidden);
	assert.ok(found.length > 0, 'The search finds the entry');
	for (const group of found)
		for (const row of group.rows)
			assert.ok((row[0] + '\n' + row[1]).toLowerCase().includes(trigger.toLowerCase()));
	assert.ok(
		found.some((group) => group.rows.some((row) => row[0] === trigger && row[1] === output)),
		'The searched entry is listed'
	);
	assert.ok(
		await region
			.locator(`details.rep-group[data-section="${expected.at(-1).section}"]`)
			.evaluate((group) => group.open),
		'The matching section unfolds'
	);
	// The live output says how many remain (a short count, so no thousands separator).
	const remaining = found.reduce((sum, group) => sum + group.rows.length, 0);
	assert.ok(remaining < 1000);
	assert.match(
		await region.locator('output').textContent(),
		new RegExp('^\\s*' + remaining + '\\D')
	);
}

/** The whole structure check, in one browser page. */
/**
 * The presentation page's film, in its two states. A release of the page's
 * channel that carries the film (named by manifest/paths.json release_media)
 * gives a playable, captioned video from the release's download URL; one
 * without it keeps the poster, adds the localized note and logs why. Neither
 * autoplays, and no film byte is fetched before play (preload="none").
 */
async function exercisePromoFilm(page, origin, basePath) {
	const { releaseAsset } = await import(
		pathToFileURL(path.join(repoPaths.abs('site.lib'), 'releaseMedia.js')).href
	);
	const film = releaseAsset(repoPaths.manifest, products.manifest, 'promo_film');
	const repo = 'https://api.github.com/repos/adrienm7/ergopti';
	for (const carries of [false, true]) {
		const tag = carries ? 'v0.0.0-film' : 'v0.0.0-no-film';
		const assets = [carries ? film : `${products.name('app', 'asset_stem')}.exe`].map((name) => ({
			name,
			browser_download_url: `https://github.com/adrienm7/ergopti/releases/download/${tag}/${name}`
		}));
		const release = {
			tag_name: tag,
			prerelease: true,
			draft: false,
			published_at: '2026-12-20T00:00:00Z',
			assets
		};
		const answer = (route) => {
			const url = route.request().url();
			const body =
				url === repo + '/releases/latest' ? { ...release, prerelease: false } : [release];
			return route.fulfill({
				status: 200,
				contentType: 'application/json',
				headers: { 'Access-Control-Allow-Origin': '*' },
				body: JSON.stringify(body)
			});
		};
		const releases = (url) => url.href.startsWith(repo + '/releases');
		await page.route(releases, answer);
		const warnings = [];
		const onConsole = (message) => {
			if (message.type() === 'warning' && message.text().startsWith('promo film:'))
				warnings.push(message.text());
		};
		page.on('console', onConsole);
		try {
			await visit(page, origin, basePath, `/${products.name('app', 'route')}/presentation`);
			const video = page.locator('video.ep-film-video');
			await video.scrollIntoViewIfNeeded();
			await page.waitForFunction(
				() => document.querySelector('video.ep-film-video')?.dataset.filmStatus !== 'checking'
			);
			const state = await video.evaluate((element) => ({
				status: element.dataset.filmStatus,
				src: element.getAttribute('src'),
				controls: element.controls,
				autoplay: element.autoplay,
				preload: element.getAttribute('preload'),
				paused: element.paused,
				poster: element.getAttribute('poster'),
				label: element.getAttribute('aria-label'),
				described: element.getAttribute('aria-describedby'),
				tracks: Array.from(element.querySelectorAll('track'), (track) => ({
					kind: track.kind,
					lang: track.srclang,
					src: track.getAttribute('src'),
					default: track.default
				})),
				shown: Array.from(element.textTracks)
					.filter((track) => track.mode === 'showing')
					.map((track) => track.language),
				pageLang: document.documentElement.lang
			}));
			assert.equal(state.autoplay, false, 'The film never autoplays');
			assert.equal(state.paused, true, 'The film waits for its own controls');
			assert.equal(state.preload, 'none', 'No film byte before play');
			assert.ok(state.poster?.endsWith('/media/film/poster.jpg'), 'Film poster: ' + state.poster);
			assert.ok(state.label, 'The film is labelled');
			// Both languages stay in the markup; the page language is the default
			// and the only one shown.
			assert.deepEqual(state.tracks.map((track) => [track.kind, track.lang]).sort(), [
				['captions', 'en'],
				['captions', 'fr']
			]);
			const defaults = state.tracks.filter((track) => track.default);
			assert.equal(defaults.length, 1, 'One default captions track');
			assert.deepEqual(state.shown, [defaults[0].lang], 'The default captions are shown');
			for (const track of state.tracks) {
				assert.ok(track.src.endsWith(`/media/film/captions.${track.lang}.vtt`), track.src);
				const vtt = await page.request.get(new URL(track.src, page.url()).href);
				assert.ok(
					vtt.ok() && (await vtt.text()).startsWith('WEBVTT'),
					'Captions served: ' + track.lang
				);
			}
			const transcript = page.locator('#' + state.described);
			assert.equal((await transcript.locator('li').count()) > 0, true, 'The transcript is filled');
			const note = page.locator('.ep-film-note');
			if (carries) {
				assert.equal(state.status, 'ready');
				assert.equal(
					state.src,
					`https://github.com/adrienm7/ergopti/releases/download/${tag}/${film}`
				);
				assert.equal(state.controls, true, 'A playable film shows its controls');
				assert.equal(await note.count(), 0, 'No note beside a playable film');
				assert.deepEqual(warnings, []);
			} else {
				assert.equal(state.status, 'missing');
				assert.equal(state.src, null, 'No source without a release film');
				assert.equal(state.controls, false, 'No dead controls on the poster');
				await note.waitFor({ state: 'visible' });
				assert.ok((await note.innerText()).trim().length > 0, 'The note is written');
				assert.deepEqual(warnings, [
					`promo film: release ${tag} has no ${film}; showing the poster.`
				]);
			}
		} finally {
			page.off('console', onConsole);
			await page.unroute(releases, answer);
		}
	}
}

async function exerciseSiteStructure(page, origin, basePath) {
	await exerciseHome(page, origin, basePath);
	await exerciseNewPages(page, origin, basePath);
	await exerciseSections(page, origin, basePath);
	await exercisePromoFilm(page, origin, basePath);
	await exerciseTextReplacements(page, origin, basePath);
	await exerciseDeadKeyLegends(page, origin, basePath);
	await exerciseGeneratedKeyboard(page, origin, basePath);
	await exerciseOtherLayoutKeyboard(page, origin, basePath);
	await exerciseKeyboardBoard(page, origin, basePath, visit);
	await exerciseStudioHandoff(page, origin, basePath);
	await exerciseRedirects(page, origin, basePath);
	await exercisePhone(page, origin, basePath);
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
		await smoke.withBrowser(engine, async (browser) => {
			const context = await browser.newContext({
				serviceWorkers: 'block',
				viewport: { ...DESKTOP_VIEWPORT }
			});
			try {
				// Listeners and routing sit on the context, so every page the
				// checks open (one per former address) is watched the same way.
				context.setDefaultTimeout(15000);
				context.on('weberror', (error) => errors.push(error.error().message));
				context.on('console', (message) => {
					// The page that logged it, so a failure names the address.
					if (message.type() === 'error')
						errors.push(message.text() + ' (' + message.location().url + ')');
				});
				context.on('response', (response) => {
					if (new URL(response.url()).origin === origin && response.status() >= 400)
						errors.push(response.url() + ' HTTP ' + response.status());
				});
				// The smoke test's inert fixtures answer the GitHub API, fonts and
				// analytics; any other remote request fails the gate.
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
					const external = smoke.authoredExternalFixture(url);
					if (external !== null) return route.fulfill({ status: 200, ...external });
					errors.push('Unexpected remote request: ' + url);
					return route.abort();
				});
				const page = await context.newPage();
				await exerciseSiteStructure(page, origin, basePath);
			} finally {
				await context.close();
			}
		});
		assert.deepEqual(errors, [], 'Browser or local resource failures');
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
	for (const name of ['chromium', 'webkit']) {
		// Every failure of the walk names its engine, not only the redirects'.
		console.log('Site structure: ' + name + ' under "' + basePath + '"');
		await runEngine(playwright[name], site, basePath);
	}
	console.log(
		'Site structure: home, menu, version selector, section pages and former addresses PASS on desktop and phone in Chromium and WebKit.'
	);
}

module.exports = {
	MENU,
	HOME_CARDS,
	VERSION_SELECTOR,
	REFERENCE_KEYBOARD,
	ERGOPTI_PLUS_SECTIONS,
	REDIRECTS,
	STUDIO_TABS,
	exerciseSiteStructure,
	exerciseGeneratedKeyboard,
	exerciseOtherLayoutKeyboard,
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
