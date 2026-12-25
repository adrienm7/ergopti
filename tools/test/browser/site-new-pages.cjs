// tools/test/browser/site-new-pages.cjs

/**
 * ==============================================================================
 * MODULE: New Site Pages Checks
 * DESCRIPTION:
 * What the browser jobs ask of the new pages (the (site) route group), shared
 * by the structure job and the accessibility job: the header and its phone
 * menu, the home page's tools, the drawn keyboard, the theme choice, the
 * search, the reading conditions and that nothing moves by itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/products.cjs');
const drawings = require('./site-drawings.cjs');
const smoke = require('./site-artifact-smoke.playwright.cjs');

const ROUTE = Object.freeze(
	Object.fromEntries(['layout', 'app', 'lab'].map((id) => [id, `/${products.name(id, 'route')}`]))
);
// The new pages' header, by the names of the site's navigation.js, and
// the sections of the two product pages, in order. Their words come from the catalogue.
const NEW_HEADER = Object.freeze([
	['layout', ROUTE.layout],
	['app', ROUTE.app],
	['lab', ROUTE.lab],
	['learn', '/learn'],
	['compare', '/compare'],
	['search', '/search']
]);
const HOME_CARDS = Object.freeze([
	['layout', ROUTE.layout],
	['app', ROUTE.app],
	['lab', ROUTE.lab],
	['trainer', `${ROUTE.lab}/${products.name('trainer', 'route')}`]
]);
const APP_SECTIONS = Object.freeze([
	'film',
	'expansion',
	'taphold',
	'features',
	'privacy',
	'download',
	'community'
]);
/** The pages about the app, which each of them lists. */
const APP_PAGES = Object.freeze([
	'',
	'/text-expansion',
	'/keys',
	'/actions',
	'/ai',
	'/statistics',
	'/settings',
	'/help'
]);
// The new pages this check visits: the home page and those of the header.
const NEW_PAGES = ['/', ...NEW_HEADER.map(([, route]) => route)];
// New pages checked for motion, and how long each is watched.
const STILL_ROUTES = Object.freeze(['/', ROUTE.layout, ROUTE.app, '/learn']);
/** The scripts of every new page: the kept look before the first paint, then the settings. */
const FRAME_SCRIPTS = Object.freeze(['inline', 'site.js']);
/** The visit counter's, which the development site does not have. */
const COUNTER_SCRIPTS = Object.freeze(['statistics.js']);
/** The pages of the header that have a script of their own. */
const PAGE_SCRIPTS = Object.freeze({
	'/': ['find.js'],
	'/search': ['search.js'],
	[ROUTE.layout]: ['board.js'],
	[ROUTE.lab]: ['lab.js'],
	[ROUTE.app]: ['film.js', 'taphold.js', 'downloads.js']
});
const STILL_MS = 1500;
/** The pages with a wide table of named products. */
const TABLE_PAGES = Object.freeze(['/compare/apps', '/compare/trainers']);

/** The menu of every page's header. */
const MENU = '#site-menu';

/** Visit a route and wait for the header of its frame. */
async function visit(page, origin, basePath, route) {
	const response = await page.goto(origin + basePath + route, { waitUntil: 'networkidle' });
	assert.ok(response?.ok(), 'Route refused: ' + route);
	await page.locator(MENU).waitFor({ state: 'attached' });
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
	const entries = await page.locator('#site-menu > ul:first-of-type a').evaluateAll((links) =>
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
	// A tool of the Lab fills the screen: its page has no footer.
	for (const place of current === ROUTE.lab ? ['#site-menu'] : ['#site-menu', '.foot'])
		assert.deepEqual(
			await page
				.locator(`${place} .community-links a`)
				.evaluateAll((links) => links.map((link) => [link.textContent.trim(), link.href])),
			[
				[t('community.github.name'), 'https://github.com/adrienm7/ergopti'],
				[t('community.discord.name'), 'https://discord.gg/ptxRzBqcQP']
			],
			`GitHub and Discord by name in ${place}`
		);
}

/** A new page is a document: no script but the frame's and the page's own, no layout that scrolls sideways. */
async function expectNewPage(page, origin, basePath, t, route, scripts = []) {
	await visit(page, origin, basePath, route);
	await expectNewHeader(page, origin, basePath, t, route);
	const robots = await page.locator('meta[name=robots]').getAttribute('content');
	assert.equal(robots.includes('noindex'), basePath !== '', 'Only the site itself is indexed');
	assert.equal(await page.locator('.copy').count(), basePath === '' ? 0 : 1, 'A copy says so');
	const shape = await page.evaluate(() => ({
		headings: document.querySelectorAll('h1').length,
		main: document.querySelectorAll('main#content').length,
		scripts: [...document.scripts]
			.filter((script) => script.type !== 'application/ld+json')
			.map((script) => (script.src ? new URL(script.src).pathname.split('/').at(-1) : 'inline')),
		sideways: document.documentElement.scrollWidth > document.documentElement.clientWidth
	}));
	assert.deepEqual(
		shape,
		{
			headings: 1,
			main: 1,
			scripts: [...(basePath === '' ? COUNTER_SCRIPTS : []), ...FRAME_SCRIPTS, ...scripts],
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
	await expectNewPage(page, origin, basePath, t, '/', PAGE_SCRIPTS['/']);
	assert.equal(await page.locator('h1').textContent(), t('home.hero.title'));
	await expectDrawnLayout(page);
	const boxes = await homeCards(page, origin, basePath, t);
	assert.ok(
		boxes[0].y === boxes[1].y && boxes[2].y === boxes[3].y && boxes[2].y > boxes[0].y,
		'Desktop shows the four tools two by two'
	);
}

/** A name in the first column of a table is broken between words or after a hyphen only. */
async function expectWholeNames(page, origin, basePath) {
	for (const route of TABLE_PAGES) {
		await visit(page, origin, basePath, route);
		const { names, cut } = await page.locator('.matrix tbody th a').evaluateAll((links) => {
			const broken = links.flatMap(({ firstChild: text }) =>
				[...text.data.matchAll(/[^\s-]+-?/g)]
					.filter(({ 0: word, index }) => {
						const range = document.createRange();
						range.setStart(text, index);
						range.setEnd(text, index + word.length);
						// WebKit adds a box without width where the line before the word ends.
						const lines = [...range.getClientRects()].filter(({ width }) => width > 0);
						return new Set(lines.map(({ top }) => top)).size > 1;
					})
					.map(([word]) => word)
			);
			return { names: links.length, cut: broken };
		});
		assert.ok(names > 0, `${route} has a table of names`);
		assert.deepEqual(cut, [], `${route} keeps every word of its names whole`);
	}
}

/** The other new pages of the header, and the two product pages' own content. */
async function exerciseNewPages(page, origin, basePath) {
	const t = await siteWords();
	for (const route of NEW_PAGES)
		await expectNewPage(page, origin, basePath, t, route, PAGE_SCRIPTS[route]);
	await expectWholeNames(page, origin, basePath);
	await visit(page, origin, basePath, ROUTE.layout);
	assert.equal(await page.locator('h1').textContent(), t('products.layout'));
	await expectDrawnLayout(page);
	await visit(page, origin, basePath, ROUTE.app);
	const ids = await page
		.locator('main section[id]')
		.evaluateAll((sections) => sections.map((section) => section.id));
	assert.deepEqual(ids, [...APP_SECTIONS], 'The app page shows its sections in order');
	const local = await page
		.locator('main nav a')
		.evaluateAll((links) => links.map((link) => link.href));
	assert.deepEqual(
		local,
		APP_PAGES.map((page) => origin + basePath + ROUTE.app + page),
		'The app page leads to the other pages about the app'
	);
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

/** The playground loads its live part on demand, types through the drawn layout and lets the focus go. */
async function exercisePlayground(page, origin, basePath) {
	const t = await siteWords();
	await expectNewPage(page, origin, basePath, t, '/playground', ['playground.js']);
	await page.getByRole('button', { name: t('playground.start') }).click();
	const plus = `${products.name('layout', 'slug')}_plus`;
	const field = page.getByLabel(t('playground.live.field'));
	await field.waitFor({ state: 'visible' });
	await page.locator('.board .layer.is-shown').waitFor({ state: 'attached' });
	const model = await siteLayoutModel(`${plus}/${plus}.keylayout`);
	await field.focus();
	await page.keyboard.press('KeyD');
	assert.equal(await field.inputValue(), model.keys.KeyD.base.text, 'A key types the layout drawn');
	await page.keyboard.press('Tab');
	assert.equal(
		await field.evaluate((node) => node === document.activeElement),
		false,
		'Tab leaves the field'
	);
}

/** The documentation's search leads to the search page, which answers with its pages alone until told otherwise. */
async function exerciseDocumentation(page, origin, basePath) {
	await visit(page, origin, basePath, '/docs');
	await page.locator('#docs-query').fill('layout');
	await page.locator('main search button').click();
	const scope = page.locator('search input[name=in]');
	await scope.waitFor({ state: 'visible' });
	assert.ok(await scope.isChecked(), 'The search opens on the documentation');
	const results = page.locator('search ol a');
	await results.first().waitFor({ state: 'visible' });
	const outside = (await results.evaluateAll((links) => links.map((link) => link.pathname))).filter(
		(path) => !/\/(?:docs|developers)\//.test(path)
	);
	assert.deepEqual(outside, [], 'Only pages of the documentation answer');
	const count = page.locator('search [role=status]');
	const narrow = Number.parseInt(await count.textContent(), 10);
	await scope.uncheck();
	await page.waitForFunction(
		(before) =>
			Number.parseInt(document.querySelector('search [role=status]').textContent, 10) > before,
		narrow
	);
}

/** The keyboard package's page draws its layout without a script, then mounts the package itself. */
async function exerciseKeyboardPackage(page, origin, basePath) {
	await visit(page, origin, basePath, '/developers/keyviz');
	const stage = page.locator('[data-live-board]');
	await stage.scrollIntoViewIfNeeded();
	await stage.locator('.keyviz-geometry-control select').waitFor({ state: 'visible' });
	const model = await siteLayoutModel('ergopti/ergopti.keylayout');
	const legend = () => stage.locator('[data-key-id="KeyA"] .keyviz-legend').first().textContent();
	await stage.locator('.keyviz-layer-control select').selectOption('shift');
	assert.equal(await legend(), model.keys.KeyA.shift.text, 'The live board shows the layer chosen');
	await stage.locator('.keyviz-geometry-control select').selectOption('split_3x6_3');
	await stage.locator('svg.keyviz-geometry-split_3x6_3').waitFor({ state: 'attached' });
	// The package's own words are English: another language gives the board its own.
	const said = (name) => stage.locator(`.keyviz-${name}`).first().textContent();
	const english = [await said('layer-control'), await said('geometry-control')];
	await visit(page, origin, basePath, '/fr/developers/keyviz');
	await stage.scrollIntoViewIfNeeded();
	await stage.locator('.keyviz-geometry-control select').waitFor({ state: 'visible' });
	for (const [at, name] of ['layer-control', 'geometry-control'].entries())
		assert.notEqual(await said(name), english[at], `The French page translates its ${name}`);
}

/** A text narrower than its window stands in the middle of it, not against its left edge. */
async function expectCenteredText(page, open, viewport) {
	const links = await page.evaluate(() =>
		[...document.querySelectorAll('.foot a')].map((link) => link.pathname)
	);
	const legal = links.find((link) => link.includes('/legal/'));
	await open('/learn');
	const article = await page.locator('.stories a, main a[href*="how-to"]').first();
	await article.click();
	await page.locator('.reading .prose').waitFor();
	await page.setViewportSize({ width: 808, height: viewport.height });
	const sides = () =>
		page.evaluate(() => {
			const { left, right } = document.querySelector('.prose').getBoundingClientRect();
			return { left, right: document.documentElement.clientWidth - right };
		});
	const expectCentered = async (what) => {
		const { left, right } = await sides();
		assert.ok(Math.abs(left - right) < 2 && left > 40, `${what} is centered: ${left} and ${right}`);
	};
	await expectCentered('An article');
	await page.goto(new URL(legal, page.url()).href, { waitUntil: 'networkidle' });
	await expectCentered('A legal page');
	await page.setViewportSize(viewport);
}

/**
 * The chosen layer is cut by its own outlines: with the name of the hidden drawing it takes the
 * place of, its hatching ran over the next keys (2026-12-25).
 */
async function expectOwnHatching(page, open) {
	await open(ROUTE.layout);
	const shown = page.locator('.layered .chosen .keyviz-dead-hatch').first();
	await page.locator('.layer-choice select').first().selectOption('base');
	await shown.waitFor({ state: 'visible' });
	const twice = await page.evaluate(() => {
		const ids = [...document.querySelectorAll('.layered [id]')].map(({ id }) => id);
		return ids.filter((id, at) => ids.indexOf(id) !== at);
	});
	assert.deepEqual(twice, [], 'No drawing of the figure names a part as another does');
}

/** Phone: the tools stacked, the menu a popover that opens, closes and leads to a page. */
async function exercisePhone(page, origin, basePath, viewport) {
	const words = await siteWords();
	await visit(page, origin, basePath, '/');
	const boxes = await homeCards(page, origin, basePath, words);
	assert.ok(
		boxes.every(
			(box, index) =>
				Math.abs(box.x - boxes[0].x) < 1 &&
				box.x >= 0 &&
				box.x + box.width <= viewport.width &&
				(index === 0 || box.y > boxes[index - 1].y)
		),
		'Phone stacks the product cards inside the viewport'
	);
	for (const route of NEW_PAGES)
		await expectNewPage(page, origin, basePath, words, route, PAGE_SCRIPTS[route]);
	await visit(page, origin, basePath, '/');
	const lab = page.locator('#site-menu a[href$="lab"]');
	assert.equal(await lab.isVisible(), false, 'The new phone menu starts closed');
	await page.locator('.menu-button').click();
	await lab.waitFor({ state: 'visible' });
	await page.keyboard.press('Escape');
	await lab.waitFor({ state: 'hidden' });
	await page.locator('.menu-button').click();
	await page.locator('.menu-close').click();
	await lab.waitFor({ state: 'hidden' });
	// A notice can stand above the header, which sticks once that has scrolled away.
	const above = await page.evaluate(
		() => document.querySelector('.top').getBoundingClientRect().y + scrollY
	);
	await page.mouse.wheel(0, viewport.height);
	await page.waitForFunction((height) => scrollY > height, above);
	const top = await page.evaluate(() => document.querySelector('.top').getBoundingClientRect().y);
	assert.equal(top, 0, 'The header stays in reach once the page has scrolled');
	await page.locator('.menu-button').click();
	await Promise.all([page.waitForURL(origin + basePath + ROUTE.lab), lab.click()]);
	// The Lab brings its own frame: it settles before it is left.
	await page.waitForLoadState('networkidle');
	const open = (route) => visit(page, origin, basePath, route);
	await drawings.expectWholeKeyboard(page, open, ['/', ROUTE.layout]);
	await drawings.expectSketches(page, open);
	await expectWholeNames(page, origin, basePath);
	await expectOwnHatching(page, open);
	await expectCenteredText(page, open, viewport);
}

/**
 * The new pages' frame on a narrow screen, by the keyboard alone: the skip link
 * comes first and leads to the content, the menu opens from its button, takes
 * the focus next and gives it back when Escape closes it.
 * @param {() => Promise<void>} onOpen Runs while the menu is open.
 */
async function exerciseFrame(page, origin, basePath, onOpen) {
	await page.goto(origin + basePath + '/', { waitUntil: 'networkidle' });
	const focused = () =>
		page.evaluate(() => ({
			id: document.activeElement.id,
			classes: document.activeElement.className
		}));
	await page.keyboard.press('Tab');
	assert.match((await focused()).classes, /\bskip\b/, 'The skip link is the first keyboard stop');
	await page.keyboard.press('Enter');
	assert.equal((await focused()).id, 'content', 'The skip link leads to the content');
	const firstLink = page.locator('#site-menu a').first();
	const closing = page.locator('.menu-close');
	assert.equal(await firstLink.isVisible(), false, 'A closed menu hides its links');
	await page.focus('.menu-button');
	await page.keyboard.press('Enter');
	await firstLink.waitFor({ state: 'visible' });
	await onOpen();
	await page.keyboard.press('Tab');
	assert.equal(
		await closing.evaluate((button) => button === document.activeElement),
		true,
		'The open menu is the next keyboard stop, its closing button first'
	);
	await page.keyboard.press('Escape');
	await firstLink.waitFor({ state: 'hidden' });
	assert.match((await focused()).classes, /\bmenu-button\b/, 'Closing gives the focus back');
}

/**
 * The new pages move nothing by themselves (WCAG 2.2.2), motion allowed: no
 * animation runs once a page has loaded, no media plays, and the page looks
 * the same after a while. A demo that moved would need a pause button.
 */
async function exerciseStillness(context, origin, basePath, inflight, quietMs) {
	const page = await context.newPage();
	try {
		await page.emulateMedia({ reducedMotion: 'no-preference' });
		for (const route of STILL_ROUTES) {
			await page.goto(origin + basePath + route, { waitUntil: 'networkidle' });
			await smoke.settleNetwork(inflight, { quietMs });
			const moving = await page.evaluate(() => [
				...document.getAnimations().map((animation) => 'animation ' + animation.playState),
				...Array.from(document.querySelectorAll('video, audio'))
					.filter((media) => media.autoplay || !media.paused)
					.map((media) => media.tagName + ' plays by itself')
			]);
			assert.deepEqual(moving, [], 'Nothing moves by itself on ' + route);
			const shown = await page.screenshot();
			await page.waitForTimeout(STILL_MS);
			assert.ok(shown.equals(await page.screenshot()), route + ' looks the same after a while');
		}
	} finally {
		await page.close();
	}
}

module.exports = {
	HOME_CARDS,
	exerciseFrame,
	exerciseHome,
	exerciseNewPages,
	exercisePlayground,
	exerciseDocumentation,
	exerciseKeyboardPackage,
	exercisePhone,
	exerciseStillness,
	MENU,
	siteLayoutModel,
	visit
};
