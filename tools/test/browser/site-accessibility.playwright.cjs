// tools/test/browser/site-accessibility.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Site Accessibility Ratchet
 * DESCRIPTION:
 * Runs axe-core (WCAG 2.0, 2.1 and 2.2, levels A, AA and AAA) on every page of a
 * built static site and inside every Ergopti Studio frame it embeds, in the
 * light and the dark colour schemes, in headless Chromium. Each violation is
 * counted per page, scheme, frame and rule, and compared with the committed
 * baseline: a new rule or a higher count fails the gate, so the number of
 * violations can only go down. A lower count asks for the baseline to be
 * lowered (--update-baseline) to lock the improvement in. The maintainer asked
 * for a totally accessible project on 2026-11-16 (TODO « Full accessibility »).
 * Each page, and each Studio frame it holds, is then measured for reading
 * (site-reading.cjs): at 200 % zoom with the WCAG 1.4.12 spacing and with
 * the site's 200 % text and wide spacing, no text may be clipped or drawn
 * over another, no block justified, no prose line longer than 80
 * characters, no sentence of 30 words or more in a page's running text and
 * nothing placed under the sticky header covered by it; those counts have
 * their own ratchet (site-reading-baseline.json), per page, mode, frame and
 * check. Every page and frame is also measured, in the light scheme, for the
 * 44 px pointer targets of WCAG 2.5.5 (lib/target-size.cjs), which axe's
 * target-size rule (the 24 px of 2.5.8) does not check; they are counted in
 * the axe baseline under their own rule. Every page and frame is also
 * scanned, in both schemes, by HTML_CodeSniffer's WCAG2AAA standard
 * (lib/htmlcs.cjs), right after axe in the same document: its errors are
 * counted per page, scheme, frame and code in a third ratchet
 * (site-htmlcs-baseline.json); its warnings and notices only go to the report.
 * The pages and the reading checks are scanned in both languages of the site,
 * English and French (SCAN_LOCALES): the Ergoptia pages and the Studio frames
 * follow the browser's language, so each language has its own three
 * baselines (BASELINE_FILES) and neither can regress unseen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { isNewPage } = require('../lib/site-frames.cjs');
const smoke = require('./site-artifact-smoke.playwright.cjs');
const reading = require('./site-reading.cjs');
const cognitive = require('../lib/cognitive-checks.cjs');
const { SITE_ROUTES } = require('../../ci/site-artifact.cjs');
// WCAG 2.2 level AAA is the target: the tags axe runs (A, AA and AAA).
const { WCAG_TAGS } = require('../lib/wcag-tags.cjs');
// The 44 px targets of WCAG 2.5.5, which axe does not measure.
const targetSize = require('../lib/target-size.cjs');
// HTML_CodeSniffer's WCAG2AAA errors, the second automated AAA scanner.
const htmlcs = require('../lib/htmlcs.cjs');

// Pages audited: every real page of the site, plus the pages the artifact
// smoke list does not carry (the Optimiser tab, the accessibility statement).
const AUDITED_ROUTES = Object.freeze([
	...SITE_ROUTES,
	'/lab/optimiser',
	'/accessibilite',
	'/404',
	'/learn/blog/rolls-or-alternation',
	'/learn/glossary/same-finger-bigram'
]);
// A page of the former frame, for the checks of its menu.
const FORMER_PAGE = '/ergoptia/installation';
const COLOR_SCHEMES = Object.freeze(['light', 'dark']);
const VIEWPORT = Object.freeze({ width: 1440, height: 900 });
// The site's languages, each scanned with its own baselines: the browser
// language of the context (withContext) that the Ergoptia pages and the
// Studio frames follow.
const SCAN_LOCALES = Object.freeze({ en: 'en-US', fr: 'fr-FR' });
// The language of the behaviour checks (the exercises), which read their
// controls by name: they walk states, not languages, so they run once.
const EXERCISE_LOCALE = 'en';
// The folded disclosures a page is scanned open, per route: their answers
// and tables are text a reader unfolds, held to the same contrast as the rest
// of the page (the text replacements' thousands of cells too, since the pixel
// measure hit-tests only the texts in view, lib/htmlcs.cjs).
const UNFOLDED_DISCLOSURES = Object.freeze({
	'/ergoptia/ai': 'details.providers',
	'/ergoptia/text-expansion/french-autocorrection': 'details.part',
	'/ergoptia/hotstrings': 'details.rep-group'
});
// The pages whose scan alone takes minutes (the text replacements' thousands
// of unfolded cells, each measured on its pixels): CI scans each of them in
// its own shard per language and scheme (planShards), so no job outlasts
// its time limit.
const SLOW_ROUTES = Object.freeze(['/ergoptia/hotstrings']);
// A phone, for the reflow checks (WCAG 1.4.10 asks for 320 CSS pixels).
const PHONE_VIEWPORT = Object.freeze({ width: 320, height: 800 });
// The Studio bar's reflow widths: the smallest phone, a common phone, a tablet.
const STUDIO_BAR_WIDTHS = Object.freeze([320, 375, 768]);
// The site's repeated navigation regions (WCAG 3.2.3, 3.2.4): the header
// and, but on the Studio pages, the footer.
// Each in the former frame (LegacyShell) and in the new one (SiteHeader, SiteFooter): the
// check compares pages of one language, so the French and the English frame each with itself.
const NAVIGATION_REGIONS = Object.freeze({
	header: '#page > header, header.top',
	footer: '#page > footer, footer.foot'
});
// The three ratchets of each language: axe and the behaviour checks (nodes
// per page, scheme, frame and rule), the reading checks (site-reading.cjs:
// offending elements per page, reading mode, frame and check) and
// HTML_CodeSniffer (lib/htmlcs.cjs: error messages per page, scheme, frame and
// code, the rule written « htmlcs:<code> »). The English files keep the plain
// names, the French ones carry « .fr ».
const BASELINE_FILES = Object.freeze(
	Object.fromEntries(
		Object.keys(SCAN_LOCALES).map((locale) => {
			const suffix = locale === 'en' ? '' : '.' + locale;
			const file = (name) => path.join(__dirname, name + '-baseline' + suffix + '.json');
			return [
				locale,
				Object.freeze({
					axe: file('site-accessibility'),
					reading: file('site-reading'),
					htmlcs: file('site-htmlcs')
				})
			];
		})
	)
);
const BASELINE_PATH = BASELINE_FILES.en.axe;
const READING_BASELINE_PATH = BASELINE_FILES.en.reading;
const HTMLCS_BASELINE_PATH = BASELINE_FILES.en.htmlcs;
// Where a11y_prefs.js keeps the visitor's settings (the « text » reading mode).
const PREFERENCES_KEY = 'ergopti-a11y-preferences';
// A frame that settles its scripts after load (the Studio pages build their
// keyboards from fetched data) needs a quiet period before the scan.
const FRAME_QUIET_MS = 500;
// Longest a frame may stay busy (aria-busy="true") before the scan fails.
const BUSY_TIMEOUT_MS = 60000;
// New pages checked for motion, and how long each is watched.
const STILL_ROUTES = Object.freeze(['/', '/ergopti', '/ergoptia', '/learn']);
const STILL_MS = 1500;

/**
 * Key of one counted violation row.
 * @param {{route: string, scheme: string, frame: string, rule: string}} row
 * @returns {string}
 */
function rowKey(row) {
	return [row.route, row.scheme, row.frame, row.rule].join(' | ');
}

/**
 * Turn the scan findings into the baseline shape: key to number of nodes.
 * @param {Array<{route: string, scheme: string, frame: string, rule: string, nodes: number}>} findings
 * @returns {Object<string, number>} Sorted by key so the file diff stays readable.
 */
function countsOf(findings) {
	const counts = {};
	for (const finding of findings) counts[rowKey(finding)] = finding.nodes;
	return Object.fromEntries(Object.entries(counts).sort(([a], [b]) => a.localeCompare(b)));
}

/**
 * Compare the measured counts with the baseline.
 * @param {Object<string, number>} current
 * @param {Object<string, number>} baseline
 * @returns {{regressions: string[], improvements: string[]}}
 */
function compareWithBaseline(current, baseline) {
	const regressions = [];
	const improvements = [];
	for (const [key, nodes] of Object.entries(current)) {
		const allowed = Object.hasOwn(baseline, key) ? baseline[key] : 0;
		if (nodes > allowed) regressions.push(key + ': ' + nodes + ' node(s), baseline ' + allowed);
		else if (nodes < allowed) improvements.push(key + ': ' + nodes + ' < ' + allowed);
	}
	for (const [key, allowed] of Object.entries(baseline))
		if (!Object.hasOwn(current, key)) improvements.push(key + ': 0 < ' + allowed);
	return { regressions, improvements };
}

/**
 * Key of one counted reading row (site-reading-baseline.json): the page, the
 * reading mode, the frame (« page » or the framed Studio file) and the check.
 * @param {{route: string, mode: string, frame: string, check: string}} row
 * @returns {string}
 */
function readingKey(row) {
	return [row.route, row.mode, row.frame, row.check].join(' | ');
}

/**
 * Turn the reading findings into the baseline shape: key to number of elements.
 * @param {Array<{route: string, mode: string, frame: string, check: string, elements: string[]}>} findings
 * @returns {Object<string, number>} Sorted by key, rows without an element left out.
 */
function readingCountsOf(findings) {
	const counts = {};
	for (const finding of findings)
		if (finding.elements.length) counts[readingKey(finding)] = finding.elements.length;
	return Object.fromEntries(Object.entries(counts).sort(([a], [b]) => a.localeCompare(b)));
}

/**
 * Read a committed baseline; a missing or malformed file is an error, not an
 * empty baseline, so the gate cannot pass by losing its reference.
 * @param {string} [file] - The axe baseline by default, or the reading one.
 * @param {number} [parts] - Fields of each key (4 for axe and reading rows).
 * @returns {Object<string, number>}
 */
function readBaseline(file = BASELINE_PATH, parts = 4) {
	const baseline = JSON.parse(fs.readFileSync(file, 'utf8'));
	assert.ok(baseline && typeof baseline === 'object' && !Array.isArray(baseline), 'Baseline shape');
	for (const [key, nodes] of Object.entries(baseline)) {
		assert.equal(key.split(' | ').length, parts, 'Baseline key: ' + key);
		assert.ok(Number.isSafeInteger(nodes) && nodes > 0, 'Baseline count: ' + key);
	}
	return baseline;
}

/**
 * Read an HTML_CodeSniffer baseline: rows keyed like the axe ones, each rule
 * an HTML_CodeSniffer code (lib/htmlcs.cjs), so an axe row cannot hide there.
 * @param {string} [file] - The English baseline by default.
 * @returns {Object<string, number>}
 */
function readHtmlcsBaseline(file = HTMLCS_BASELINE_PATH) {
	const baseline = readBaseline(file, 4);
	for (const key of Object.keys(baseline))
		assert.ok(
			key.split(' | ')[3].startsWith(htmlcs.HTMLCS_RULE_PREFIX),
			'HTML_CodeSniffer baseline row without its prefix: ' + key
		);
	return baseline;
}

/**
 * Name of a frame in the findings: « page » for the top document, else the
 * framed file's path inside the site.
 */
function frameName(frame, page, origin, basePath) {
	if (frame === page.mainFrame()) return 'page';
	const url = new URL(frame.url());
	assert.equal(url.origin, origin, 'Audited frame outside the site: ' + frame.url());
	return url.pathname.slice(basePath.length + 1);
}

/**
 * The group of scans that settle one another's hidden elements (lib/htmlcs.cjs):
 * a page is one document per route, while a Studio frame is one app whichever
 * route embeds it, so its states pool across routes. Both languages render
 * the same elements and the exercises walk their states once
 * (EXERCISE_LOCALE), so the groups pool across languages too.
 * @param {string} route - The route the page was opened on.
 * @param {string} name - The frame's name (frameName).
 * @returns {string}
 */
function scanGroup(route, name) {
	return name === 'page' ? route + ' | page' : name;
}

/**
 * Notes what a frame renders in a state an exercise walks, so it settles the
 * hidden elements of that route's and frame's scans.
 * @param {{htmlcsSource: string, scans: object[]}} walked - The collector.
 * @param {string} route - The route the page was opened on.
 * @param {object} frame - The frame whose rendered elements are read.
 * @param {object} page - The page holding the frame.
 * @param {string} origin - The site's origin.
 * @param {string} basePath - The site's base path.
 * @returns {Promise<void>}
 */
async function noteRendered(walked, route, frame, page, origin, basePath) {
	walked.scans.push({
		group: scanGroup(route, frameName(frame, page, origin, basePath)),
		where: null,
		errors: [],
		rendered: await htmlcs.renderedPaths(frame, walked.htmlcsSource)
	});
}

/** Run axe in one frame, or one element of it, and return its violations as counted rows. */
async function scanFrame(frame, axeSource, selector = null) {
	await frame.evaluate(axeSource);
	return frame.evaluate(
		async ([tags, selector]) => {
			const result = await window.axe.run(selector ? document.querySelector(selector) : document, {
				runOnly: { type: 'tag', values: tags },
				resultTypes: ['violations'],
				iframes: false
			});
			return result.violations.map((violation) => ({
				rule: violation.id,
				impact: violation.impact,
				help: violation.help,
				nodes: violation.nodes.length,
				targets: violation.nodes.slice(0, 5).map((node) => node.target.join(' '))
			}));
		},
		[WCAG_TAGS, selector]
	);
}

/**
 * Load one route in one colour scheme and scan the page and its frames with
 * axe, then with HTML_CodeSniffer in the same documents.
 * @param {{axe: string, htmlcs: string}} sources - The two scanners' bundles.
 * @returns {Promise<{findings: object[], htmlcsScans: object[], htmlcsOthers: object[]}>}
 *   The axe and target size rows, the HTML_CodeSniffer scans (settled by
 *   scanSite once every state has been walked), and its warnings and
 *   notices (reported, not counted).
 */
async function scanRoute(context, origin, basePath, route, scheme, inflight, sources, locale) {
	const page = await context.newPage();
	try {
		await page.emulateMedia({ colorScheme: scheme, reducedMotion: 'reduce' });
		const response = await page.goto(origin + basePath + route, { waitUntil: 'networkidle' });
		assert.ok(response?.ok(), 'Route refused: ' + route);
		await page.locator('main').first().waitFor({ state: 'visible' });
		await smoke.settleFrames(page);
		await smoke.settleNetwork(inflight, { quietMs: FRAME_QUIET_MS });
		// A page whose folded answers are scanned open: closed, their texts
		// are not rendered and their contrast cannot be measured on the
		// pixels, so HTML_CodeSniffer counted them unmeasured (lib/htmlcs.cjs).
		const unfolded = UNFOLDED_DISCLOSURES[route];
		if (unfolded) {
			const opened = await page.evaluate((selector) => {
				const folded = [...document.querySelectorAll(selector)];
				for (const disclosure of folded) disclosure.open = true;
				return folded.length;
			}, unfolded);
			assert.ok(opened > 0, 'No disclosure to unfold on ' + route + ': ' + unfolded);
		}
		const findings = [];
		const htmlcsScans = [];
		const htmlcsOthers = [];
		for (const frame of page.frames()) {
			if (frame !== page.mainFrame() && (frame.url() === '' || frame.url() === 'about:blank'))
				continue;
			const name = frameName(frame, page, origin, basePath);
			// A page computing a result marks it aria-busy and dims it (the
			// Comparer's ranking): scanning then would count the dimmed text as
			// low contrast, so the scan waits for the result, or fails.
			await frame.waitForFunction(() => !document.querySelector('[aria-busy="true"]'), null, {
				timeout: BUSY_TIMEOUT_MS
			});
			for (const violation of await scanFrame(frame, sources.axe))
				findings.push({ locale, route, scheme, frame: name, ...violation });
			// Contrast depends on the scheme: both schemes, like axe.
			const sniffed = await htmlcs.scanHtmlcs(frame, sources.htmlcs);
			// Whether an element is rendered does not depend on the scheme: both
			// schemes of a document settle together (lib/htmlcs.cjs).
			htmlcsScans.push({
				group: scanGroup(route, name),
				where: { locale, route, scheme, frame: name },
				errors: sniffed.errors,
				rendered: sniffed.rendered
			});
			for (const other of sniffed.others)
				htmlcsOthers.push({ locale, route, scheme, frame: name, ...other });
			// The sizes do not depend on the colours: once per page and frame.
			if (scheme !== 'light') continue;
			const small = await frame.evaluate(targetSize.targetSizeProblems, targetSize.MINIMUM_PX);
			if (small.length)
				findings.push({
					locale,
					route,
					scheme,
					frame: name,
					rule: targetSize.TARGET_SIZE_RULE,
					impact: 'minor',
					help: 'Pointer targets of at least 44 by 44 px (WCAG 2.5.5)',
					nodes: small.length,
					targets: small
				});
			// Every control shows a label its name holds (WCAG 3.3.2, 2.5.3).
			const unlabelled = cognitive.labelProblems(
				await frame.evaluate(cognitive.collectLabels, cognitive.CONTROL_SELECTOR)
			);
			if (unlabelled.length)
				findings.push({
					locale,
					route,
					scheme,
					frame: name,
					rule: cognitive.LABEL_RULE,
					impact: 'serious',
					help: 'Visible labels held by the accessible name (WCAG 3.3.2, 2.5.3)',
					nodes: unlabelled.length,
					targets: unlabelled
				});
			// No refresh and no notice hidden by a timer during the scan (WCAG
			// 2.2.1, 2.2.4); observeDismissals runs in every document.
			const timed = cognitive.dismissalProblems(await frame.evaluate(cognitive.readDismissals));
			if (timed.length)
				findings.push({
					locale,
					route,
					scheme,
					frame: name,
					rule: cognitive.DISMISSAL_RULE,
					impact: 'serious',
					help: 'No refresh and no notice hidden by a timer (WCAG 2.2.1, 2.2.4)',
					nodes: timed.length,
					targets: timed
				});
		}
		const navigation =
			scheme === 'light'
				? await page.evaluate(cognitive.collectNavigation, { ...NAVIGATION_REGIONS })
				: null;
		// Every page carries the settings dialog, closed on load: its heading is
		// settled by the dialog shown, in one scheme (the scan above judged it).
		const settings = page.locator('#a11y-settings-button');
		if (scheme === 'light' && (await settings.count()) > 0) {
			await settings.click();
			await page.locator('#a11y-settings').waitFor({ state: 'visible' });
			htmlcsScans.push({
				group: scanGroup(route, 'page'),
				where: null,
				errors: [],
				rendered: await htmlcs.renderedPaths(page.mainFrame(), sources.htmlcs)
			});
		}
		return { findings, htmlcsScans, htmlcsOthers, navigation };
	} finally {
		await page.close();
	}
}

/**
 * The navigation rows of the pages scanned in one browser language: per page,
 * the links of its header and footer moved or renamed against the first page
 * of the same language (lib/cognitive-checks.cjs), counted in the light scheme.
 * @param {Array<{route: string, regions: object}>} pages
 * @param {string} locale - The browser language of the scan (SCAN_LOCALES key).
 * @returns {object[]}
 */
function navigationFindings(pages, locale) {
	assert.ok(Object.hasOwn(SCAN_LOCALES, locale), 'Unknown scan locale ' + locale);
	const perRoute = new Map();
	for (const problem of cognitive.navigationProblems(pages)) {
		if (!perRoute.has(problem.route)) perRoute.set(problem.route, []);
		perRoute.get(problem.route).push(problem.region + ': ' + problem.problem);
	}
	return Array.from(perRoute, ([route, targets]) => ({
		locale,
		route,
		scheme: 'light',
		frame: 'page',
		rule: cognitive.NAVIGATION_RULE,
		impact: 'moderate',
		help: 'Repeated navigation in the same order under the same names (WCAG 3.2.3, 3.2.4)',
		nodes: targets.length,
		targets
	}));
}

/**
 * The new pages' frame on a narrow screen, by the keyboard alone: the skip link
 * comes first and leads to the content, the menu opens from its button, takes
 * the focus next and gives it back when Escape closes it.
 */
async function exerciseNewFrame(page, origin, basePath, walked) {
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
	assert.equal(await firstLink.isVisible(), false, 'A closed menu hides its links');
	await page.focus('.menu-button');
	await page.keyboard.press('Enter');
	await firstLink.waitFor({ state: 'visible' });
	await noteRendered(walked, '/', page.mainFrame(), page, origin, basePath);
	await page.keyboard.press('Tab');
	assert.equal(
		await firstLink.evaluate((link) => link === document.activeElement),
		true,
		'The open menu is the next keyboard stop'
	);
	await page.keyboard.press('Escape');
	await firstLink.waitFor({ state: 'hidden' });
	assert.match((await focused()).classes, /\bmenu-button\b/, 'Closing gives the focus back');
}

/**
 * What a scan cannot see: the keyboard reaches the skip link first and opens
 * the narrow-screen menu, the settings dialog has no violation of its own, and
 * a setting reaches the Studio frame, survives a reload and resets.
 */
async function exerciseKeyboardAndSettings(context, origin, basePath, inflight, axeSource, walked) {
	const page = await context.newPage();
	const root = (target) =>
		target.evaluate(() => document.documentElement.getAttribute('data-a11y-contrast'));
	try {
		await page.goto(origin + basePath + '/lab', { waitUntil: 'networkidle' });
		await page.locator('main').first().waitFor({ state: 'visible' });
		await smoke.settleFrames(page);
		await smoke.settleNetwork(inflight, { quietMs: FRAME_QUIET_MS });
		await page.keyboard.press('Tab');
		assert.equal(
			await page.evaluate(() => document.activeElement.classList.contains('skip-link')),
			true,
			'The skip link is the first keyboard stop'
		);
		await page.keyboard.press('Enter');
		assert.equal(await page.evaluate(() => document.activeElement.id), 'contenu');
		await page.click('#a11y-settings-button');
		await page.locator('#a11y-settings').waitFor({ state: 'visible' });
		await noteRendered(walked, '/lab', page.mainFrame(), page, origin, basePath);
		assert.deepEqual(
			await scanFrame(page.mainFrame(), axeSource, '#a11y-settings'),
			[],
			'The settings dialog has no violation'
		);
		await page.check('#a11y-contrast');
		assert.equal(await root(page), 'high', 'The setting applies to the page');
		const editor = page.frames().find((frame) => frame.url().includes('/layout_editor/'));
		assert.ok(editor, 'The Studio frames the editor');
		await editor.waitForFunction(
			() => document.documentElement.getAttribute('data-a11y-contrast') === 'high'
		);
		await page.reload({ waitUntil: 'networkidle' });
		assert.equal(await root(page), 'high', 'The setting is remembered');
		await page.click('#a11y-settings-button');
		await page.getByRole('button', { name: 'Réinitialiser' }).click();
		assert.equal(await root(page), null, 'Reset removes the setting');
		await page.keyboard.press('Escape');
		// A narrow screen: the menu opens from the keyboard and hides its links when closed.
		await page.setViewportSize({ width: 390, height: 844 });
		await page.goto(origin + basePath + FORMER_PAGE, { waitUntil: 'networkidle' });
		const firstLink = page.locator('#menu-pages > a').first();
		assert.equal(await firstLink.isVisible(), false, 'A closed menu hides its links');
		await page.focus('#menu-btn');
		await page.keyboard.press('Space');
		await firstLink.waitFor({ state: 'visible' });
		await noteRendered(walked, FORMER_PAGE, page.mainFrame(), page, origin, basePath);
		await exerciseNewFrame(page, origin, basePath, walked);
	} finally {
		await page.close();
	}
}

/** The frame of a page whose address holds a part, once it has loaded and is not busy. */
async function studioFrame(page, part) {
	await smoke.settleFrames(page);
	const frame = page.frames().find((each) => each.url().includes(part));
	assert.ok(frame, 'The page frames ' + part);
	await frame.waitForFunction(() => !document.querySelector('[aria-busy="true"]'), null, {
		timeout: BUSY_TIMEOUT_MS
	});
	return frame;
}

/** Whether a document scrolls sideways (WCAG 1.4.10 reflow). */
function scrollsSideways(target) {
	return target.evaluate(
		() => document.documentElement.scrollWidth > document.documentElement.clientWidth
	);
}

/**
 * The Comparer's restores act at once and offer an « Undo » (WCAG 3.3.4):
 * a changed weight and a changed finger come back from the keyboard alone,
 * the offer is said in a status region one Tab after its button, and the
 * focus returns to the button. Leaves both offers shown for the scan.
 * @param {object} comparer - The Comparer's frame, its settings unfolded.
 * @param {object} page - The page holding the frame (its keyboard).
 * @returns {Promise<function(): Promise<void>>} Takes both offers back.
 */
async function exerciseUndo(comparer, page) {
	const weight = comparer.locator('#la-weight-list input').first();
	const initial = await weight.inputValue();
	await weight.fill(String(Number(initial) + 7));
	await comparer.locator('#la-restore').click();
	assert.equal(await weight.inputValue(), initial, 'The restore acts at once');
	const line = comparer.locator('#la-restore + .la-undo');
	assert.equal(await line.getAttribute('role'), 'status', 'The undo line is announced');
	assert.equal(await line.locator('button').count(), 1, 'A restore offers an undo');
	const fingering = comparer.locator('#la-fingering');
	// A keyviz key prints its finger (lp, lr…) as its legend.
	const fingerOfFirst = async () =>
		(await fingering.locator('svg.keyviz [data-key-id]').first().textContent()).trim();
	await fingering.locator('svg.keyviz [data-key-id] > .keyviz-button').first().click();
	const finger = await fingerOfFirst();
	const other = finger === 'lp' ? 'lr' : 'lp';
	await fingering.locator('.la-fingering-row select').last().selectOption(other);
	assert.equal(await fingerOfFirst(), other);
	const reset = fingering.locator('.la-row button').first();
	await reset.click();
	assert.equal(await fingerOfFirst(), finger);
	assert.equal(await fingering.locator('.la-undo button').count(), 1, 'The reset offers an undo');
	return async () => {
		await comparer.locator('#la-restore').focus();
		await page.keyboard.press('Tab');
		assert.equal(
			await comparer.evaluate(() => document.activeElement.closest('.la-undo') !== null),
			true,
			'The undo is the next keyboard stop'
		);
		await page.keyboard.press('Enter');
		assert.equal(
			await weight.inputValue(),
			String(Number(initial) + 7),
			'Undo puts the weight back'
		);
		assert.equal(
			await comparer.evaluate(() => document.activeElement.id),
			'la-restore',
			'The focus returns to the restore button'
		);
		assert.equal(await line.locator('button').count(), 0, 'An undo is used once');
		await fingering.locator('.la-undo button').click();
		assert.equal(await fingerOfFirst(), other, 'Undo puts the fingering back');
		await reset.click();
		await comparer.locator('#la-restore').click();
	};
}

/**
 * Ergopti Studio's bar (its name, tabs and « Apparence ») reflows on a phone
 * and a tablet, in both schemes, with the default text and with the site's
 * 200 % text: no sideways page scroll and every part of the bar, each tab
 * among them, wholly in view (WCAG 1.4.10). The bar's name and tab icons once pushed the tabs to 327 px at
 * 320 px. Where the tabs fold into the bar's menu, the menu opens on every
 * tab; the workspace stays taller than the bar, which at 320 px with 200 %
 * text once took 503 px and left it 0 px (WCAG 1.4.4).
 * @param {object} browser
 * @param {string} origin
 * @param {string} basePath
 */
async function exerciseStudioBar(browser, origin, basePath) {
	for (const preferences of [null, reading.READING_MODES.text.preferences])
		for (const colorScheme of COLOR_SCHEMES)
			await withContext(browser, origin, EXERCISE_LOCALE, { colorScheme }, async (context) => {
				if (preferences)
					await context.addInitScript(
						([key, value]) => window.localStorage.setItem(key, value),
						[PREFERENCES_KEY, JSON.stringify(preferences)]
					);
				const page = await context.newPage();
				try {
					for (const width of STUDIO_BAR_WIDTHS) {
						await page.setViewportSize({ width, height: PHONE_VIEWPORT.height });
						await page.goto(origin + basePath + '/lab/comparer', { waitUntil: 'load' });
						await page.locator('.studio-bar').waitFor();
						const where = [width + ' px', colorScheme, preferences ? '200 % text' : 'default text'];
						const [bar, workspace] = await page.evaluate(() =>
							['.studio-bar', 'main'].map((part) => document.querySelector(part).offsetHeight)
						);
						assert.ok(
							workspace > bar,
							'The workspace outgrows the Studio bar at ' + where.join(', ')
						);
						const menu = page.locator('.studio-menu-button');
						if (await menu.isVisible()) {
							// Hydrated first: the button opens the menu from its handler.
							await page.waitForLoadState('networkidle');
							await menu.click();
							await page.locator('.studio-menu.open').waitFor();
						}
						for (const tab of await page.locator('.studio-bar nav.subnav a').all())
							await tab.waitFor({ state: 'visible' });
						// The whole page's reflow at 200 % text also involves the site
						// header, which is not the bar's; the bar's own parts are measured.
						if (!preferences)
							assert.equal(
								await scrollsSideways(page),
								false,
								'The Studio page fits ' + where.join(', ')
							);
						const outside = await page.evaluate(() =>
							[...document.querySelectorAll('.studio-bar, .studio-bar *')]
								.filter((part) => {
									const box = part.getBoundingClientRect();
									return box.left < 0 || box.right > document.documentElement.clientWidth;
								})
								.map((part) => part.tagName.toLowerCase() + '.' + part.classList[0])
						);
						assert.deepEqual(
							outside,
							[],
							'The Studio bar and its tabs are in view at ' + where.join(', ')
						);
					}
				} finally {
					await page.close();
				}
			});
}

/**
 * What the scan cannot open: the Comparer's « Home », its results tabs
 * reached from the keyboard, its details and settings at phone width (no violation in
 * each, no sideways page scroll, every figure a named table, the heatmap's
 * numbers as a table, no violation once unfolded), the restores' undo, and the editor's board
 * (every key named with its place and its layers, the layout as a table, a
 * swap without dragging, WCAG 2.5.7).
 */
async function exerciseStudio(context, origin, basePath, inflight, axeSource, walked) {
	const page = await context.newPage();
	try {
		await page.setViewportSize(PHONE_VIEWPORT);
		await page.goto(origin + basePath + '/lab/comparer', { waitUntil: 'networkidle' });
		await smoke.settleNetwork(inflight, { quietMs: FRAME_QUIET_MS });
		const comparer = await studioFrame(page, '/layout_analysis/');
		assert.equal(await scrollsSideways(page), false, 'The Comparer page fits a phone');
		assert.equal(await scrollsSideways(comparer), false, 'The Comparer fits a phone');
		// A fresh visit opens on « Home », the Comparer's first tab: its controls
		// are checked there, then every results tab up to « One layout » (checked
		// below, from the ranking) is reached from the keyboard, as the tabs
		// pattern offers it: an arrow from the focused tab shows the next one.
		const home = comparer.locator('#la-tab-home');
		assert.equal(await home.getAttribute('aria-selected'), 'true', 'A fresh visit opens on Home');
		await comparer.locator('#la-panel-home').waitFor({ state: 'visible' });
		// Unfolded, so the scan reaches the layout list and the settings too.
		await comparer.evaluate(() =>
			document.querySelectorAll('#la-panel-home details').forEach((node) => {
				node.open = true;
			})
		);
		await noteRendered(walked, '/lab/comparer', comparer, page, origin, basePath);
		assert.deepEqual(
			await scanFrame(comparer, axeSource, '#la-panel-home'),
			[],
			'No violation in #la-panel-home'
		);
		const tabs = await comparer
			.locator('#la-tabs [role="tab"]')
			.evaluateAll((nodes) => nodes.map((node) => node.id));
		assert.equal(tabs[0], 'la-tab-home', 'Home is the first tab');
		assert.equal(tabs.at(-1), 'la-tab-details', '« One layout » is the last tab');
		const results = tabs.slice(1, -1);
		assert.ok(results.includes('la-tab-overview'), 'The ranking has its tab');
		await home.focus();
		for (const id of results) {
			await comparer.locator(':focus').press('ArrowRight');
			const tab = comparer.locator('#' + id);
			assert.equal(await tab.getAttribute('aria-selected'), 'true', 'The arrow shows ' + id);
			assert.equal(
				await comparer.evaluate(() => document.activeElement.id),
				id,
				'The arrow moves the focus with the tab'
			);
			await comparer.locator('#' + (await tab.getAttribute('aria-controls'))).waitFor();
			await comparer.waitForFunction(() => !document.querySelector('[aria-busy="true"]'), null, {
				timeout: BUSY_TIMEOUT_MS
			});
			await noteRendered(walked, '/lab/comparer', comparer, page, origin, basePath);
			assert.equal(await scrollsSideways(comparer), false, id + ' fits a phone');
			assert.deepEqual(
				await scanFrame(comparer, axeSource, '#la-results'),
				[],
				'No violation in #la-results under ' + id
			);
		}
		await comparer.locator('#la-tab-overview').click();
		await comparer
			.locator('#la-results[aria-busy="false"] #la-chart .la-chart-row')
			.first()
			.click();
		await comparer.evaluate(() =>
			document.querySelectorAll('#la-details details, #la-settings').forEach((node) => {
				node.open = true;
			})
		);
		assert.equal(await scrollsSideways(comparer), false, 'The unfolded figures fit a phone');
		const figures = await comparer.evaluate(() => ({
			keys: document.querySelectorAll('#la-heatmap svg.keyviz [data-key-id]').length,
			rows: document.querySelectorAll('#la-heat-table tbody tr').length,
			bars: Array.from(document.querySelectorAll('#la-details .la-bars'), (box) => ({
				id: box.id,
				table: box.getAttribute('role') === 'table' && box.hasAttribute('aria-labelledby'),
				rows: box.querySelectorAll(
					'[role="row"] > [role="rowheader"] + [aria-hidden] + [role="cell"]'
				).length,
				drawn: box.querySelectorAll('.la-chart-row').length
			}))
		}));
		await noteRendered(walked, '/lab/comparer', comparer, page, origin, basePath);
		assert.ok(figures.keys > 0 && figures.rows === figures.keys, 'The heatmap has its table');
		for (const box of figures.bars)
			assert.ok(box.table && box.rows === box.drawn, 'A figure reads as a table: ' + box.id);
		assert.deepEqual(
			await scanFrame(comparer, axeSource, '#la-details'),
			[],
			'No violation in #la-details'
		);
		// The score settings sit in « Home », the Comparer's first tab.
		await comparer.locator('#la-tab-home').click();
		assert.equal(await scrollsSideways(comparer), false, 'The unfolded settings fit a phone');
		const undoBoth = await exerciseUndo(comparer, page);
		await noteRendered(walked, '/lab/comparer', comparer, page, origin, basePath);
		assert.deepEqual(
			await scanFrame(comparer, axeSource, '#la-settings'),
			[],
			'No violation in #la-settings'
		);
		await undoBoth();

		await page.setViewportSize({ ...VIEWPORT });
		await page.goto(origin + basePath + '/lab', { waitUntil: 'networkidle' });
		await smoke.settleNetwork(inflight, { quietMs: FRAME_QUIET_MS });
		const editor = await studioFrame(page, '/layout_editor/');
		await editor.locator('#le-board [data-code="KeyA"]').waitFor();
		const names = await editor.evaluate(() =>
			Array.from(document.querySelectorAll('#le-board svg.keyviz [data-code]'), (key) => ({
				label: key.querySelector('.keyviz-button').getAttribute('aria-label') || '',
				dead: key.classList.contains('keyviz-dead')
			}))
		);
		assert.ok(names.length > 40, 'The editor draws its board');
		for (const name of names)
			assert.match(name.label, /rangée \d+, touche \d+/, 'A key says where it is: ' + name.label);
		assert.ok(
			names.some((name) => name.dead && name.label.includes('touche morte')),
			'A dead key is named as one'
		);
		await editor.locator('#le-board-table > summary').click();
		await editor.locator('#le-board-table tbody tr').first().waitFor();
		await noteRendered(walked, '/lab', editor, page, origin, basePath);
		assert.equal(await editor.locator('#le-board-table tbody tr').count(), names.length);
		assert.deepEqual(await scanFrame(editor, axeSource, '#le-board-table'), []);
		const legend = (code) =>
			editor.locator('#le-board [data-code="' + code + '"] .keyviz-legends').textContent();
		const before = [await legend('KeyA'), await legend('KeyS')];
		assert.notEqual(before[0], before[1], 'Two different keys to swap');
		await editor.locator('#le-board [data-code="KeyA"]').click();
		await editor.selectOption('#le-swap-target', 'KeyS');
		await editor.locator('#le-swap').click();
		await editor.waitForFunction(
			(was) =>
				document.querySelector('#le-board [data-code="KeyA"] .keyviz-legends').textContent === was,
			before[1]
		);
		assert.equal(await legend('KeyS'), before[0], 'The swap moved both keys without a drag');
	} finally {
		await page.close();
	}
}

/**
 * The new pages move nothing by themselves (WCAG 2.2.2), motion allowed: no
 * animation runs once a page has loaded, no media plays, and the page looks
 * the same after a while. A demo that moved would need a pause button.
 */
async function exerciseStillness(context, origin, basePath, inflight) {
	const page = await context.newPage();
	try {
		await page.emulateMedia({ reducedMotion: 'no-preference' });
		for (const route of STILL_ROUTES) {
			await page.goto(origin + basePath + route, { waitUntil: 'networkidle' });
			await smoke.settleNetwork(inflight, { quietMs: FRAME_QUIET_MS });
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

/** The former app pages say the language they are read in, and switch it (WCAG 3.1.1). */
async function exerciseLanguageSwitch(context, origin, basePath, inflight) {
	const page = await context.newPage();
	try {
		await page.goto(origin + basePath + FORMER_PAGE, { waitUntil: 'networkidle' });
		await smoke.settleNetwork(inflight, { quietMs: FRAME_QUIET_MS });
		for (const lang of ['fr', 'en', 'fr']) {
			await page.getByRole('button', { name: lang.toUpperCase(), exact: true }).click();
			await page.waitForFunction((code) => document.documentElement.lang === code, lang);
		}
	} finally {
		await page.close();
	}
}

/**
 * Open a browser context on the served site, with the same inert fixtures as
 * the structure gate (the scan never depends on the network), and track its
 * requests so a page can wait for its network to settle. The browser reads
 * the given language (SCAN_LOCALES), which the Ergoptia pages and the Studio
 * frames follow: each language measures its own text, so its own rows.
 * @param {object} browser
 * @param {string} origin
 * @param {string} locale - The browser language (a SCAN_LOCALES key).
 * @param {object} options - Extra newContext options (viewport, deviceScaleFactor).
 * @param {function(object, Set): Promise<void>} visit - Receives the context and its in-flight requests.
 */
async function withContext(browser, origin, locale, options, visit) {
	assert.ok(Object.hasOwn(SCAN_LOCALES, locale), 'Unknown scan locale ' + locale);
	const context = await browser.newContext({
		serviceWorkers: 'block',
		locale: SCAN_LOCALES[locale],
		viewport: { ...VIEWPORT },
		...options
	});
	try {
		// Records each notice a timer hides (lib/cognitive-checks.cjs), in the
		// pages and their frames.
		await context.addInitScript(cognitive.observeDismissals, {
			selector: cognitive.NOTICE_SELECTOR,
			minTimedMs: cognitive.MIN_TIMED_MS
		});
		context.setDefaultTimeout(30000);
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
			if (fixture !== null)
				return route.fulfill({
					status: 200,
					contentType: 'application/json',
					headers: { 'Access-Control-Allow-Origin': '*' },
					body: JSON.stringify(fixture)
				});
			const external = smoke.authoredExternalFixture(url);
			if (external !== null) return route.fulfill({ status: 200, ...external });
			return route.abort();
		});
		await visit(context, inflight);
	} finally {
		await context.close();
	}
}

/**
 * Measure every page in one reading mode (site-reading.cjs): its window, its
 * spacing style sheet or the site's own reading settings, then the mode's
 * checks in the page's own document and in each Studio frame it holds. A
 * frame reads the same stored settings (a11y_prefs.js, same origin) and gets
 * the same style sheet; it has no site header, so « header-cover » is
 * measured in the page alone (FRAME_SKIPPED_CHECKS).
 * @param {string} locale - The browser language (a SCAN_LOCALES key).
 * @returns {Promise<Array<{locale: string, route: string, mode: string, frame: string, check: string, elements: string[]}>>}
 */
async function scanReading(browser, origin, basePath, routes, mode, locale) {
	const settings = reading.READING_MODES[mode];
	const findings = [];
	await withContext(
		browser,
		origin,
		locale,
		{ viewport: { ...settings.viewport }, deviceScaleFactor: settings.deviceScaleFactor },
		async (context, inflight) => {
			if (settings.preferences)
				await context.addInitScript(
					([key, value]) => window.localStorage.setItem(key, value),
					[PREFERENCES_KEY, JSON.stringify(settings.preferences)]
				);
			for (const route of routes) {
				if (reading.isPending(mode, route)) continue;
				const page = await context.newPage();
				try {
					await page.emulateMedia({ reducedMotion: 'reduce' });
					const response = await page.goto(origin + basePath + route, {
						waitUntil: 'networkidle'
					});
					assert.ok(response?.ok(), 'Route refused: ' + route);
					await page.locator('main').first().waitFor({ state: 'visible' });
					await smoke.settleFrames(page);
					await smoke.settleNetwork(inflight, { quietMs: FRAME_QUIET_MS });
					// A new page has no settings dialog: the reader's own browser gives it the
					// same conditions, text at the setting's size and the wide spacing.
					if (settings.preferences && isNewPage(route))
						await page.addStyleTag({
							content: `html { font-size: ${settings.preferences.text}%; } ${reading.TEXT_SPACING_CSS}`
						});
					else if (settings.preferences)
						assert.equal(
							await page.evaluate(() => document.documentElement.getAttribute('data-a11y-text')),
							settings.preferences.text,
							'The reading settings apply to ' + route
						);
					const frames = page
						.frames()
						.filter(
							(frame) =>
								frame !== page.mainFrame() && frame.url() !== '' && frame.url() !== 'about:blank'
						);
					if (settings.styleSheet)
						for (const target of [page, ...frames])
							await target.addStyleTag({ content: settings.styleSheet });
					for (const frame of frames)
						if (settings.preferences)
							assert.equal(
								await frame.evaluate(() => document.documentElement.getAttribute('data-a11y-text')),
								settings.preferences.text,
								'The reading settings apply to the frame ' + frame.url()
							);
					// From the top of the page (a sticky header covers what scrolls under
					// it by design), once the page's scripts that fit text to its boxes
					// (the keyboard drawings) have answered the new style: two frames,
					// then a quiet period.
					await page.evaluate(
						() =>
							new Promise((resolve) => {
								window.scrollTo(0, 0);
								requestAnimationFrame(() => requestAnimationFrame(resolve));
							})
					);
					await page.waitForTimeout(FRAME_QUIET_MS);
					const options = reading.optionsFor(mode);
					const measured = await page.evaluate(reading.measureReading, options);
					// Scrolls the page, so after the measures taken from its top.
					if (settings.checks.includes('header-cover'))
						measured['header-cover'] = await page.evaluate(reading.measureHeaderCover, options);
					for (const check of settings.checks)
						findings.push({ locale, route, mode, frame: 'page', check, elements: measured[check] });
					for (const frame of frames) {
						const name = frameName(frame, page, origin, basePath);
						await frame.waitForFunction(() => !document.querySelector('[aria-busy="true"]'), null, {
							timeout: BUSY_TIMEOUT_MS
						});
						const inFrame = await frame.evaluate(reading.measureReading, {
							...options,
							checks: reading.frameChecks(mode),
							exclude: reading.pendingSelectors(name, reading.frameChecks(mode))
						});
						for (const check of reading.frameChecks(mode))
							findings.push({ locale, route, mode, frame: name, check, elements: inFrame[check] });
					}
				} finally {
					await page.close();
				}
			}
		}
	);
	return findings;
}

/**
 * The whole scan as work: each audited page in each language and colour
 * scheme, the behaviour checks (once) and each page in each language and
 * reading mode. scanSite runs it in one process; the CI shards (planShards)
 * split it, and judgeShards puts their raw results back together before the
 * same settling and comparison.
 * @param {string[]} routes
 * @param {boolean} readingOnly - No axe, HTML_CodeSniffer or behaviour checks.
 * @param {string[]} readingModes
 * @param {string[]} locales
 * @returns {{scans: object[], exercise: boolean, reading: object[]}}
 */
function siteWork(routes, readingOnly, readingModes, locales) {
	for (const locale of locales)
		assert.ok(Object.hasOwn(SCAN_LOCALES, locale), 'Unknown scan locale ' + locale);
	return {
		scans: readingOnly
			? []
			: locales.flatMap((locale) =>
					routes.flatMap((route) => COLOR_SCHEMES.map((scheme) => ({ locale, route, scheme })))
				),
		exercise: !readingOnly,
		reading: locales.flatMap((locale) =>
			readingModes.flatMap((mode) => routes.map((route) => ({ locale, mode, route })))
		)
	};
}

/**
 * The CI shards of the whole scan (siteWork), so no job outlasts its time
 * limit and none lengthens the run: per language and scheme, every page but
 * the slow ones; per language, the reading checks; the behaviour checks
 * alone; and each slow page (SLOW_ROUTES) in one language and one scheme.
 * One shard per language used to hold both schemes, the reading checks and
 * the behaviour checks: about 30 minutes for English (run 49261451964:
 * 8.5 per scheme, 7.4 of behaviour checks, 5.6 of reading), the longest job
 * of the run. Together they hold the whole work exactly once
 * (shardCoverageProblems).
 * @returns {Object<string, {scans: object[], exercise: boolean, reading: object[]}>}
 */
function planShards() {
	const whole = siteWork(
		AUDITED_ROUTES,
		false,
		Object.keys(reading.READING_MODES),
		Object.keys(SCAN_LOCALES)
	);
	const shards = {};
	for (const locale of Object.keys(SCAN_LOCALES)) {
		for (const scheme of COLOR_SCHEMES)
			shards['pages-' + locale + '-' + scheme] = {
				scans: whole.scans.filter(
					(scan) =>
						scan.locale === locale && scan.scheme === scheme && !SLOW_ROUTES.includes(scan.route)
				),
				exercise: false,
				reading: []
			};
		shards['reading-' + locale] = {
			scans: [],
			exercise: false,
			reading: whole.reading.filter((item) => item.locale === locale)
		};
	}
	shards.behaviour = { scans: [], exercise: true, reading: [] };
	for (const route of SLOW_ROUTES)
		for (const locale of Object.keys(SCAN_LOCALES))
			for (const scheme of COLOR_SCHEMES)
				shards[[path.posix.basename(route), locale, scheme].join('-')] = {
					scans: [{ locale, route, scheme }],
					exercise: false,
					reading: []
				};
	return shards;
}

/**
 * What keeps shards from being the whole scan exactly once: a missing or
 * repeated page scan or reading item, and the behaviour checks run other
 * than once.
 * @param {Object<string, {scans: object[], exercise: boolean, reading: object[]}>} shards
 * @param {{scans: object[], exercise: boolean, reading: object[]}} whole - siteWork.
 * @returns {string[]}
 */
function shardCoverageProblems(shards, whole) {
	const problems = [];
	for (const part of ['scans', 'reading']) {
		const seen = new Map(whole[part].map((item) => [JSON.stringify(item), 0]));
		for (const [name, shard] of Object.entries(shards))
			for (const item of shard[part]) {
				const key = JSON.stringify(item);
				if (!seen.has(key)) problems.push(name + ' holds unknown ' + part + ' item ' + key);
				else seen.set(key, seen.get(key) + 1);
			}
		for (const [key, count] of seen)
			if (count !== 1) problems.push(part + ' item ' + key + ' held ' + count + ' time(s)');
	}
	const exercised = Object.values(shards).filter((shard) => shard.exercise).length;
	if (exercised !== (whole.exercise ? 1 : 0))
		problems.push('Behaviour checks held ' + exercised + ' time(s)');
	return problems;
}

/**
 * Serve the built site on loopback and do the given work in Chromium (siteWork,
 * or one shard of it): axe and HTML_CodeSniffer per page, language and
 * scheme, the behaviour checks, then the reading checks. Returns the raw
 * results, before settleSite: the navigation regions and HTML_CodeSniffer
 * scans of several shards settle together.
 * @param {{scans: object[], exercise: boolean, reading: object[]}} work
 * @param {function(string): void} [progress] - Told what was done, and in how long.
 * @returns {Promise<{findings: object[], navigation: object[], htmlcsScans: object[], htmlcsOthers: object[], reading: object[]}>}
 */
async function collectSite(site, basePath, chromium, work, progress = () => {}) {
	const axeSource = fs.readFileSync(require.resolve('axe-core/axe.min.js'), 'utf8');
	const sources = { axe: axeSource, htmlcs: htmlcs.htmlcsSource() };
	// Resource integrity is the artifact smoke and structure gates' job; this
	// scan only answers. The loopback host also makes isDev.js probe absent
	// version.json files (apps/site/src/web/lib/js/isDev.js), which must not fail the scan.
	const server = http.createServer((request, response) =>
		smoke.serveRequest(site, basePath, request, response, [])
	);
	await new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', resolve);
	});
	const timed = async (what, act) => {
		const started = Date.now();
		const result = await act();
		progress(what + ' in ' + ((Date.now() - started) / 1000).toFixed(1) + ' s');
		return result;
	};
	try {
		const origin = 'http://127.0.0.1:' + server.address().port;
		return await smoke.withBrowser(chromium, async (browser) => {
			const raw = { findings: [], navigation: [], htmlcsScans: [], htmlcsOthers: [], reading: [] };
			// The states the exercises walk settle the hidden elements of their
			// frames' scans (lib/htmlcs.cjs), in every language (scanGroup).
			const exercise = (context, inflight) =>
				timed('behaviour checks', async () => {
					const walked = { htmlcsSource: sources.htmlcs, scans: raw.htmlcsScans };
					await exerciseKeyboardAndSettings(context, origin, basePath, inflight, axeSource, walked);
					await exerciseStudio(context, origin, basePath, inflight, axeSource, walked);
					await exerciseStillness(context, origin, basePath, inflight);
					await exerciseLanguageSwitch(context, origin, basePath, inflight);
				});
			// The pixel measure must still fail low contrast on a long page
			// before its counts are trusted (no false green); the behaviour
			// checks count HTML_CodeSniffer errors of the states they walk too.
			if (work.scans.length || work.exercise)
				await htmlcs.checkPixelMeasure(browser, sources.htmlcs);
			const scanLocales = [...new Set(work.scans.map((scan) => scan.locale))];
			for (const locale of scanLocales)
				await withContext(browser, origin, locale, {}, async (context, inflight) => {
					for (const { route, scheme } of work.scans.filter((scan) => scan.locale === locale)) {
						const scanned = await timed(locale + ' ' + scheme + ' ' + route, () =>
							scanRoute(context, origin, basePath, route, scheme, inflight, sources, locale)
						);
						raw.findings.push(...scanned.findings);
						if (scanned.navigation)
							raw.navigation.push({ locale, route, regions: scanned.navigation });
						raw.htmlcsScans.push(...scanned.htmlcsScans);
						raw.htmlcsOthers.push(...scanned.htmlcsOthers);
					}
					if (work.exercise && locale === EXERCISE_LOCALE) await exercise(context, inflight);
				});
			if (work.exercise) {
				// A scan of the other language alone still walks the same states.
				if (!scanLocales.includes(EXERCISE_LOCALE))
					await withContext(browser, origin, EXERCISE_LOCALE, {}, exercise);
				await timed('Studio bar', () => exerciseStudioBar(browser, origin, basePath));
			}
			const readingGroups = new Map();
			for (const { locale, mode, route } of work.reading) {
				const key = locale + ' ' + mode;
				if (!readingGroups.has(key)) readingGroups.set(key, { locale, mode, routes: [] });
				readingGroups.get(key).routes.push(route);
			}
			for (const [key, { locale, mode, routes }] of readingGroups)
				raw.reading.push(
					...(await timed('reading ' + key, () =>
						scanReading(browser, origin, basePath, routes, mode, locale)
					))
				);
			return raw;
		});
	} finally {
		await new Promise((resolve, reject) =>
			server.close((error) => (error ? reject(error) : resolve()))
		);
	}
}

/**
 * The counted rows of raw results (collectSite, one run or every shard's):
 * the navigation rows of each language, its pages in the audited order, and
 * the HTML_CodeSniffer errors once every walked state has settled them.
 * @param {{findings: object[], navigation: object[], htmlcsScans: object[], htmlcsOthers: object[], reading: object[]}} raw
 * @returns {{findings: object[], reading: object[], htmlcs: object[], htmlcsOthers: object[]}}
 */
function settleSite(raw) {
	const findings = [...raw.findings];
	const locales = [...new Set(raw.navigation.map((page) => page.locale))];
	for (const locale of locales) {
		const navigation = raw.navigation
			.filter((page) => page.locale === locale)
			.sort((a, b) => AUDITED_ROUTES.indexOf(a.route) - AUDITED_ROUTES.indexOf(b.route))
			.map(({ route, regions }) => ({ route, regions }));
		findings.push(...navigationFindings(navigation, locale));
	}
	const settled = htmlcs.settleUnrendered(raw.htmlcsScans);
	const htmlcsFindings = raw.htmlcsScans.flatMap((scan, index) =>
		settled[index].map((error) => ({ ...scan.where, ...error, elements: undefined }))
	);
	return { findings, reading: raw.reading, htmlcs: htmlcsFindings, htmlcsOthers: raw.htmlcsOthers };
}

/**
 * Serve the built site on loopback and scan every audited page in Chromium:
 * axe and HTML_CodeSniffer in both colour schemes and the behaviour checks,
 * unless readingOnly, then the reading checks in every reading mode, each in
 * every given browser language. Every row carries its language.
 * @returns {Promise<{findings: object[], reading: object[], htmlcs: object[], htmlcsOthers: object[]}>}
 */
async function scanSite(
	site,
	basePath,
	chromium,
	routes = AUDITED_ROUTES,
	readingOnly = false,
	readingModes = Object.keys(reading.READING_MODES),
	locales = Object.keys(SCAN_LOCALES)
) {
	const work = siteWork(routes, readingOnly, readingModes, locales);
	return settleSite(await collectSite(site, basePath, chromium, work));
}

/**
 * Put every shard's raw results back together (collectSite, written with
 * --shard), refusing a missing, unknown or foreign shard, or one whose work
 * differs from its plan: the whole scan is judged, or none of it.
 * @param {string} directory - Holds exactly one « <shard>.json » per planned shard.
 * @param {string} basePath - The base path the shards scanned.
 * @returns {{findings: object[], reading: object[], htmlcs: object[], htmlcsOthers: object[]}}
 */
function judgeShards(directory, basePath) {
	const shards = planShards();
	assert.deepEqual(
		fs.readdirSync(directory).sort(),
		Object.keys(shards)
			.map((name) => name + '.json')
			.sort(),
		'Every accessibility shard, and only them'
	);
	const raw = { findings: [], navigation: [], htmlcsScans: [], htmlcsOthers: [], reading: [] };
	for (const [name, work] of Object.entries(shards)) {
		const shard = JSON.parse(fs.readFileSync(path.join(directory, name + '.json'), 'utf8'));
		assert.deepEqual(
			Object.keys(shard).sort(),
			['base_path', 'raw', 'shard', 'work'],
			'Shard file shape: ' + name
		);
		assert.equal(shard.shard, name, 'Shard file holds another shard');
		assert.equal(shard.base_path, basePath, 'Shard scanned another site: ' + name);
		assert.deepEqual(shard.work, work, 'Shard work differs from its plan: ' + name);
		assert.deepEqual(
			Object.keys(shard.raw).sort(),
			Object.keys(raw).sort(),
			'Shard results: ' + name
		);
		for (const part of Object.keys(raw)) {
			assert.ok(Array.isArray(shard.raw[part]), 'Shard results: ' + name + ' ' + part);
			raw[part].push(...shard.raw[part]);
		}
	}
	return settleSite(raw);
}

/** Print the per-page totals, the rows a reader acts on. */
function printSummary(findings, routes) {
	const perPage = new Map();
	for (const finding of findings) {
		const key = finding.route + ' (' + finding.scheme + ')';
		perPage.set(key, (perPage.get(key) || 0) + finding.nodes);
	}
	for (const route of routes)
		for (const scheme of COLOR_SCHEMES) {
			const key = route + ' (' + scheme + ')';
			console.log('  ' + key + ': ' + (perPage.get(key) || 0) + ' node(s)');
		}
}

/**
 * Print each reading finding of the given keys (all by default) with its
 * elements, the rows a reader fixes, under its language.
 * @param {object[]} findings
 * @param {?Set<string>} keys - Language-prefixed reading keys.
 */
function printReading(findings, keys = null) {
	for (const finding of findings) {
		const key = finding.locale + ' | ' + readingKey(finding);
		if (keys === null || keys.has(key))
			for (const element of finding.elements) console.log('  ' + key + ': ' + element);
	}
}

/**
 * The counts of one language's rows, in its three baselines' shape.
 * @param {{findings: object[], reading: object[], htmlcs: object[]}} scanned
 * @param {string} locale - A SCAN_LOCALES key.
 * @returns {{axe: Object<string, number>, reading: Object<string, number>, htmlcs: Object<string, number>}}
 */
function localeCounts(scanned, locale) {
	assert.ok(Object.hasOwn(SCAN_LOCALES, locale), 'Unknown scan locale ' + locale);
	const mine = (rows) => rows.filter((row) => row.locale === locale);
	return {
		axe: countsOf(mine(scanned.findings)),
		reading: readingCountsOf(mine(scanned.reading)),
		htmlcs: countsOf(mine(scanned.htmlcs))
	};
}

/**
 * Compare each scanned language with its own baselines (BASELINE_FILES): a row
 * of one language is never allowed by the other's baseline. Each regression
 * and improvement is prefixed with its language.
 * @param {{findings: object[], reading: object[], htmlcs: object[]}} scanned
 * @param {string[]} locales - The scanned languages.
 * @param {function(string): {axe: ?Object<string, number>, reading: Object<string, number>, htmlcs: ?Object<string, number>}} baselinesOf
 *   A language's baselines; axe and htmlcs are null when they were not scanned.
 * @returns {{axe: {regressions: string[], improvements: string[]}, read: {regressions: string[], improvements: string[]}, sniff: {regressions: string[], improvements: string[]}}}
 */
function compareLocales(scanned, locales, baselinesOf) {
	const judged = { axe: [], read: [], sniff: [] };
	const merged = (parts) => ({
		regressions: parts.flatMap((part) => part.regressions),
		improvements: parts.flatMap((part) => part.improvements)
	});
	for (const locale of locales) {
		const counts = localeCounts(scanned, locale);
		const baselines = baselinesOf(locale);
		const prefixed = (result) => ({
			regressions: result.regressions.map((line) => locale + ' | ' + line),
			improvements: result.improvements.map((line) => locale + ' | ' + line)
		});
		const none = { regressions: [], improvements: [] };
		judged.axe.push(
			baselines.axe ? prefixed(compareWithBaseline(counts.axe, baselines.axe)) : none
		);
		judged.read.push(prefixed(compareWithBaseline(counts.reading, baselines.reading)));
		judged.sniff.push(
			baselines.htmlcs ? prefixed(compareWithBaseline(counts.htmlcs, baselines.htmlcs)) : none
		);
	}
	return { axe: merged(judged.axe), read: merged(judged.read), sniff: merged(judged.sniff) };
}

/** Sum of a baseline-shaped count table. */
function totalOf(counts) {
	return Object.values(counts).reduce((sum, count) => sum + count, 0);
}

/** Key of a row with its language, as the regressions name it. */
function localeRowKey(row) {
	return row.locale + ' | ' + rowKey(row);
}

/**
 * Usage: site-directory base-path [--update-baseline] [--report=file.json]
 * [--only=route,…] [--reading-only] [--reading-mode=mode,…] [--locale=en,fr].
 * The report holds every finding with its language, impact and first
 * targets, the raw material of docs/audits/accessibility/. --reading-only
 * skips axe and the behaviour checks and compares the reading baselines
 * alone. --reading-mode measures only the named reading modes and, like
 * --only, reports without comparing. --locale scans only the named
 * languages and compares, or writes, only their baselines: each language's
 * baselines are complete on their own.
 *
 * CI splits the scan (planShards): « site-directory base-path
 * --shard=name --raw=file.json » does one shard's work and writes its raw
 * results without judging them; « judge shard-directory base-path
 * [--report=file.json] » then requires every shard's file and judges them
 * together against the baselines, as one whole scan.
 */
async function main(args = process.argv.slice(2)) {
	const flags = args.filter((arg) => arg.startsWith('--'));
	const positional = args.filter((arg) => !arg.startsWith('--'));
	const judging = positional[0] === 'judge';
	if (judging) positional.shift();
	assert.equal(positional.length, 2, 'Expected site-directory base-path (empty or /dev)');
	const [site, basePath] = [path.resolve(positional[0]), positional[1]];
	assert.ok(basePath === '' || basePath === '/dev', 'Unknown site base path');
	const shardFlag = flags.find((flag) => flag.startsWith('--shard='));
	if (shardFlag) {
		const rawFlag = flags.find((flag) => flag.startsWith('--raw='));
		assert.ok(!judging && rawFlag && flags.length === 2, 'A shard takes --shard= and --raw= alone');
		const name = shardFlag.slice('--shard='.length);
		const shards = planShards();
		assert.ok(Object.hasOwn(shards, name), 'Unknown shard ' + name);
		const raw = await collectSite(
			site,
			basePath,
			require('playwright').chromium,
			shards[name],
			(line) => console.log('  ' + name + ': ' + line)
		);
		fs.writeFileSync(
			rawFlag.slice('--raw='.length),
			JSON.stringify({ shard: name, base_path: basePath, work: shards[name], raw }) + '\n'
		);
		console.log('Site accessibility shard ' + name + ': scanned, judged with every shard (judge).');
		return;
	}
	for (const flag of flags)
		assert.ok(
			judging
				? /^--report=/.test(flag)
				: flag === '--update-baseline' ||
						flag === '--reading-only' ||
						/^--(report|only|reading-mode|locale)=/.test(flag),
			'Unknown flag ' + flag
		);
	// --only=route[,route] scans a subset while fixing a page; it reports
	// without comparing, since the other pages are not measured.
	const modeFlag = flags.find((flag) => flag.startsWith('--reading-mode='));
	const readingModes = modeFlag
		? modeFlag.slice('--reading-mode='.length).split(',')
		: Object.keys(reading.READING_MODES);
	for (const mode of readingModes)
		assert.ok(Object.hasOwn(reading.READING_MODES, mode), 'Unknown reading mode ' + mode);
	const localeFlag = flags.find((flag) => flag.startsWith('--locale='));
	const locales = localeFlag
		? localeFlag.slice('--locale='.length).split(',')
		: Object.keys(SCAN_LOCALES);
	for (const locale of locales)
		assert.ok(Object.hasOwn(SCAN_LOCALES, locale), 'Unknown locale ' + locale);
	const only = flags.find((flag) => flag.startsWith('--only=')) || modeFlag;
	const readingOnly = flags.includes('--reading-only');
	const routeFlag = flags.find((flag) => flag.startsWith('--only='));
	const routes = routeFlag ? routeFlag.slice('--only='.length).split(',') : AUDITED_ROUTES;
	for (const route of routes) assert.ok(AUDITED_ROUTES.includes(route), 'Unknown route ' + route);
	assert.ok(
		!(only && flags.includes('--update-baseline')),
		'A partial scan cannot set the baseline'
	);
	const scanned = judging
		? judgeShards(site, basePath)
		: await scanSite(
				site,
				basePath,
				require('playwright').chromium,
				routes,
				readingOnly,
				readingModes,
				locales
			);
	const findings = scanned.findings;
	const report = flags.find((flag) => flag.startsWith('--report='));
	if (report)
		fs.writeFileSync(
			report.slice('--report='.length),
			JSON.stringify(
				{
					axe: findings,
					reading: scanned.reading,
					htmlcs: { errors: scanned.htmlcs, warningsAndNotices: scanned.htmlcsOthers }
				},
				null,
				'\t'
			) + '\n'
		);
	const counts = Object.fromEntries(
		locales.map((locale) => [locale, localeCounts(scanned, locale)])
	);
	const total = (kind) => locales.reduce((sum, locale) => sum + totalOf(counts[locale][kind]), 0);
	if (!readingOnly)
		for (const locale of locales) {
			console.log(' ' + locale + ':');
			printSummary(
				findings.filter((finding) => finding.locale === locale),
				routes
			);
		}
	if (only) {
		for (const finding of [...findings, ...scanned.htmlcs])
			console.log(
				'  ' +
					localeRowKey(finding) +
					' [' +
					finding.impact +
					'] ' +
					finding.nodes +
					': ' +
					finding.targets.join(', ')
			);
		printReading(scanned.reading);
		return;
	}
	if (flags.includes('--update-baseline')) {
		const write = (file, table) => fs.writeFileSync(file, JSON.stringify(table, null, '\t') + '\n');
		for (const locale of locales) {
			if (!readingOnly) {
				write(BASELINE_FILES[locale].axe, counts[locale].axe);
				write(BASELINE_FILES[locale].htmlcs, counts[locale].htmlcs);
			}
			write(BASELINE_FILES[locale].reading, counts[locale].reading);
		}
		console.log(
			'Site accessibility: baseline(s) written for ' +
				locales.join(', ') +
				' (' +
				(readingOnly
					? 'axe and HTML_CodeSniffer not scanned'
					: total('axe') + ' node(s), ' + total('htmlcs') + ' HTML_CodeSniffer error(s)') +
				', ' +
				total('reading') +
				' reading element(s)).'
		);
		return;
	}
	const { axe, read, sniff } = compareLocales(scanned, locales, (locale) => ({
		axe: readingOnly ? null : readBaseline(BASELINE_FILES[locale].axe),
		reading: readBaseline(BASELINE_FILES[locale].reading, 4),
		htmlcs: readingOnly ? null : readHtmlcsBaseline(BASELINE_FILES[locale].htmlcs)
	}));
	const improvements = [...axe.improvements, ...read.improvements, ...sniff.improvements];
	if (improvements.length)
		console.log(
			'Site accessibility: fewer violations than the baseline; lower it with --update-baseline:\n  ' +
				improvements.join('\n  ')
		);
	printReading(scanned.reading, new Set(read.regressions.map((line) => line.split(':')[0])));
	// A row over its baseline names its nodes, so a failure on the runner
	// can be read without reproducing it.
	const regressed = new Set(
		[...axe.regressions, ...sniff.regressions].map((line) => line.slice(0, line.lastIndexOf(': ')))
	);
	for (const finding of [...findings, ...scanned.htmlcs])
		if (regressed.has(localeRowKey(finding)))
			console.log('  ' + localeRowKey(finding) + ': ' + finding.targets.join(', '));
	assert.deepEqual(
		axe.regressions,
		[],
		'New accessibility violations (the ratchet only goes down)'
	);
	assert.deepEqual(
		sniff.regressions,
		[],
		'New HTML_CodeSniffer WCAG2AAA errors (the ratchet only goes down)'
	);
	assert.deepEqual(
		read.regressions,
		[],
		'New reading problems: clipped, overlapping, justified or too long text (the ratchet only goes down)'
	);
	console.log(
		'Site accessibility (' +
			locales.join(', ') +
			'): ' +
			(readingOnly
				? ''
				: total('axe') + ' node(s), ' + total('htmlcs') + ' HTML_CodeSniffer error(s) and ') +
			total('reading') +
			' reading element(s), within the baseline(s), PASS in Chromium.'
	);
}

module.exports = {
	AUDITED_ROUTES,
	COLOR_SCHEMES,
	WCAG_TAGS,
	TARGET_SIZE_RULE: targetSize.TARGET_SIZE_RULE,
	BASELINE_PATH,
	READING_BASELINE_PATH,
	HTMLCS_BASELINE_PATH,
	SCAN_LOCALES,
	EXERCISE_LOCALE,
	BASELINE_FILES,
	UNFOLDED_DISCLOSURES,
	SLOW_ROUTES,
	NAVIGATION_REGIONS,
	navigationFindings,
	rowKey,
	countsOf,
	readingKey,
	readingCountsOf,
	compareWithBaseline,
	localeCounts,
	compareLocales,
	readBaseline,
	readHtmlcsBaseline,
	siteWork,
	planShards,
	shardCoverageProblems,
	settleSite,
	judgeShards,
	scanSite,
	main
};
if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
