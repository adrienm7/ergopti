// tools/test/browser/site-lab.cjs

/**
 * ==============================================================================
 * MODULE: Site Lab Checks
 * DESCRIPTION:
 * The pages of the Lab on the built site: each tool fills the screen under the
 * header and its bar, in the language and the theme of its page, loads once and
 * takes what the visited address asks for; a tool that hands a layout to another
 * opens it. site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const products = require('../../lib/product/products.cjs');
const smoke = require('./site-artifact-smoke.playwright.cjs');
const { compared, openSheet, openTable, openView, shownView } = require('./comparer-frame.cjs');
const { visit } = require('./site-new-pages.cjs');

const TRAINER = products.name('trainer', 'display');
/** Each tool and the one the bar marks, in both languages: the optimizer is a tab of the analyzer. */
const TOOLS = Object.freeze([
	['/lab', 0],
	['/lab/comparer', 1],
	['/lab/optimiser', 1],
	['/lab/essayer', 2],
	['/lab/ergotype', 3]
]);
const TABS = Object.freeze({
	'': ['Edit', 'Analyze', 'Try', TRAINER],
	'/fr': ['Éditer', 'Analyser', 'Essayer', TRAINER]
});
const WIDTHS = Object.freeze([320, 375, 1440]);
/** How far two edges may be apart and still touch, in pixels. */
const TOUCHING = 1;

/** The tool's frame spans the screen under the bar, and the page around it never scrolls. */
async function expectWorkspace(page, where) {
	const shape = await page.evaluate(() => {
		const box = (selector) => document.querySelector(selector).getBoundingClientRect().toJSON();
		return {
			bar: box('.lab-bar'),
			tool: box('main iframe'),
			window: [innerWidth, innerHeight],
			page: [document.documentElement.scrollWidth, document.documentElement.scrollHeight],
			footers: document.querySelectorAll('footer').length
		};
	});
	const [width, height] = shape.window;
	const touches = (a, b, what) => assert.ok(Math.abs(a - b) <= TOUCHING, `${what} on ${where}`);
	touches(shape.tool.left, 0, 'The tool starts at the left edge');
	touches(shape.tool.right, width, 'The tool reaches the right edge');
	touches(shape.tool.bottom, height, 'The tool reaches the bottom');
	touches(shape.tool.top, shape.bar.bottom, 'The tool is right under its bar');
	assert.ok(shape.tool.height > shape.bar.height, `The tool outgrows its bar on ${where}`);
	assert.ok(shape.page[0] <= width && shape.page[1] <= height, `The page scrolls on ${where}`);
	assert.equal(shape.footers, 0, `No footer under a tool on ${where}`);
}

/** Every tool, in both languages: one load, its language, its tab, its place. */
async function exerciseTools(page, origin, basePath) {
	const loads = [];
	const record = (request) => {
		if (request.isNavigationRequest() && request.frame() !== page.mainFrame())
			loads.push(request.url());
	};
	page.on('request', record);
	try {
		for (const [language, labels] of Object.entries(TABS))
			for (const [route, current] of TOOLS) {
				loads.length = 0;
				await visit(page, origin, basePath, language + route);
				await smoke.settleFrames(page);
				assert.equal(loads.length, 1, `${language}${route} loads its tool once: ${loads}`);
				const asked = new URL(loads[0]).searchParams.get('lang');
				assert.equal(asked, language.slice(1) || 'en', `The language of ${language}${route}`);
				const tabs = await page
					.locator('.lab-menu a')
					.evaluateAll((links) =>
						links.map((link) => [link.textContent.trim(), link.ariaCurrent === 'page'])
					);
				assert.deepEqual(
					tabs,
					labels.map((label, i) => [label, i === current]),
					`The tools listed on ${language}${route}`
				);
				await expectWorkspace(page, language + route);
			}
	} finally {
		page.off('request', record);
	}
}

/** On a narrow screen the tools and the theme are a menu, and nothing leaves the screen. */
async function exerciseMenu(page, origin, basePath) {
	const size = page.viewportSize();
	try {
		for (const width of WIDTHS) {
			await page.setViewportSize({ width, height: size.height });
			await visit(page, origin, basePath, '/fr/lab/comparer');
			await expectWorkspace(page, `a screen of ${width} px`);
			const button = page.locator('.lab-button');
			const first = page.locator('.lab-menu a').first();
			if (await button.isVisible()) {
				assert.equal(await first.isVisible(), false, `The menu of ${width} px starts closed`);
				await button.click();
			}
			await first.waitFor({ state: 'visible' });
			const outside = await page
				.locator('.lab-bar :is(a, button, label, img)')
				.evaluateAll((parts) =>
					parts
						.map((part) => part.getBoundingClientRect())
						.filter(({ left, right }) => left < 0 || right > innerWidth)
				);
			assert.deepEqual(outside, [], `The bar and its menu fit ${width} px`);
		}
	} finally {
		await page.setViewportSize(size);
	}
}

/** The theme chosen in the bar reaches the tool, at once and on the next page. */
async function exerciseTheme(page, origin, basePath) {
	const shown = () =>
		page
			.frameLocator('iframe.lab-tool')
			.locator('html')
			.evaluate((root) => root.dataset.theme);
	await visit(page, origin, basePath, '/lab');
	await smoke.settleFrames(page);
	for (const theme of ['dark', 'light']) {
		await page.locator(`.themes label:has([value=${theme}])`).click();
		await page
			.frameLocator('iframe.lab-tool')
			.locator(`html[data-theme=${theme}]`)
			.waitFor({ state: 'attached' });
	}
	await visit(page, origin, basePath, '/lab/comparer');
	await smoke.settleFrames(page);
	await page
		.frameLocator('iframe.lab-tool')
		.locator('html[data-theme=light]')
		.waitFor({ state: 'attached' });
	assert.equal(await shown(), 'light', 'The kept theme reaches the next tool');
	await page.locator('.themes label:has([value=system])').click();
}

/** The layout of the address is typed, and the one picked in the tool goes into the address. */
async function exerciseAddress(page, origin, basePath) {
	await visit(page, origin, basePath, '/lab/comparer?layouts=bepo,ergopti&corpus=fr_nemolivier');
	const src = new URL(await page.locator('iframe.lab-tool').evaluate((frame) => frame.src));
	assert.equal(src.searchParams.get('layouts'), 'bepo,ergopti', 'A shared comparison opens');
	assert.equal(src.searchParams.get('corpus'), 'fr_nemolivier', 'with its text');
	await visit(page, origin, basePath, '/lab/essayer?layout=bepo');
	const tool = page.frameLocator('iframe.lab-tool');
	await tool.locator('#input-text[data-emulation-state="ready"]').waitFor();
	const typed = await page.locator('iframe.lab-tool').evaluate((frame) => frame.src);
	assert.equal(new URL(typed).searchParams.get('layout'), 'bepo', 'The layout of the address');
	await page.locator('iframe.lab-tool').evaluate((frame) => {
		frame.contentWindow.parent.postMessage(
			{ type: 'ergopti-studio:try-layout', layout: 'colemak' },
			location.origin
		);
	});
	await page.waitForURL(`${origin}${basePath}/lab/essayer?layout=colemak`);
}

/** The names of the layouts start where the legend over their bars does. */
async function exerciseFigureEdges(page, origin, basePath) {
	await visit(page, origin, basePath, '/lab/comparer');
	const comparer = page.frameLocator('iframe.lab-tool');
	await compared(comparer);
	for (const view of ['trigrams', 'rows']) {
		await openView(comparer, view);
		const figure = comparer.locator(`#view_${view} .la-legend + .la-bars`).first();
		await figure.locator('.la-chart-name').first().waitFor();
		const apart = await figure.evaluate(
			(bars) =>
				bars.querySelector('.la-chart-name').getBoundingClientRect().left -
				bars.previousElementSibling.getBoundingClientRect().left
		);
		assert.ok(Math.abs(apart) <= TOUCHING, `The names of ${view} are ${apart} px off their legend`);
	}
}

/**
 * (studio-site-handoff) The Lab's two tools share one keyboard
 * format, and the editor's « Compare with other layouts » opens « Comparer »
 * with the edited layout ranked, as the app's Studio window does.
 */
async function exerciseStudioHandoff(page, origin, basePath) {
	await visit(page, origin, basePath, '/fr/lab');
	// A visitor without a tab of their own yet: the views they last chose stay shown.
	await page.evaluate(() => window.localStorage.removeItem('ergopti.layout_analysis.v1'));
	const editor = page.frameLocator('iframe.lab-tool');
	await editor.locator('#le-board .keyviz-legend.keyviz-kind-dead').first().waitFor();
	await editor.locator('#le-board-format').selectOption('65');
	await editor.locator('#la-panel-compare').click();
	await page.waitForURL(origin + basePath + '/fr/lab/comparer');
	const comparer = page.frameLocator('iframe.lab-tool');
	// (compare-shows-ranking) The handed layout asks for a comparison: its ranking shows.
	await compared(comparer);
	assert.equal(await shownView(comparer), 'overview', 'the handoff shows the ranking');
	await openTable(comparer);
	assert.equal(
		await comparer.locator('#la-format').inputValue(),
		'65',
		"the Comparer keeps the editor's format"
	);
	await comparer
		.locator('#la-table tbody tr', { hasText: 'Ma disposition (d’après Ergopti)' })
		.first()
		.waitFor({ timeout: 60000 });
	// (compare-reuses-editor-entry) The handed layout is the editor_… entry the
	// Comparer lists from the editor frame: one row, not a copy beside it.
	assert.equal(
		await comparer
			.locator('#la-layout-list .la-layout', { hasText: 'Ma disposition (d’après Ergopti)' })
			.count(),
		1,
		'the edited layout is listed once'
	);
	// The format chosen in the Comparer is the editor's next time.
	await openSheet(comparer, 'board');
	await comparer.locator('#la-format').selectOption('tkl');
	await visit(page, origin, basePath, '/fr/lab');
	await page.frameLocator('iframe.lab-tool').locator('#le-board').waitFor();
	assert.equal(
		await page.frameLocator('iframe.lab-tool').locator('#le-board-format').inputValue(),
		'tkl',
		'the editor takes the format chosen in the Comparer'
	);
	// (editor-layouts-in-comparer) The layout open in the editor frame is in the
	// Comparer frame's list on a later visit, the handoff long taken.
	await visit(page, origin, basePath, '/fr/lab/comparer');
	const later = page.frameLocator('iframe.lab-tool');
	await compared(later);
	assert.equal(await shownView(later), 'table', 'the view the visitor chose last');
	await openSheet(later, 'layouts');
	await later
		.locator('#la-layout-list .la-layout', { hasText: 'Ma disposition (d’après Ergopti)' })
		.first()
		.waitFor();
}

/** Every check of the Lab's pages. */
async function exerciseLab(page, origin, basePath) {
	await exerciseTools(page, origin, basePath);
	await exerciseMenu(page, origin, basePath);
	await exerciseTheme(page, origin, basePath);
	await exerciseAddress(page, origin, basePath);
	await exerciseFigureEdges(page, origin, basePath);
	await exerciseStudioHandoff(page, origin, basePath);
}

module.exports = { exerciseLab };
