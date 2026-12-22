// tools/test/test-site-accessibility-ratchet.cjs

/**
 * ==============================================================================
 * MODULE: Site Accessibility Ratchet Contract
 * DESCRIPTION:
 * The browser scan (tools/test/browser/site-accessibility.playwright.cjs) runs
 * in CI on the built site; this check runs everywhere, without a browser, and
 * proves the parts a passing scan cannot: the ratchet refuses a new or higher
 * count, the committed baseline is well formed, every real page of the site
 * is audited, the visitor's accessibility preferences survive blocked
 * storage and refuse unknown values ({lab.ui}/a11y_prefs.js),
 * the reading ratchet (site-reading.cjs) applies the WCAG 1.4.12 values and
 * names only known rows, no source justifies text, and nothing outside the
 * header offsets by its minimum height instead of its measured one, and
 * HTML_CodeSniffer runs from its exactly pinned package on disk, with its
 * own well-formed ratchet. The site's stylesheet gives every control the
 * 44 px minimum the scan measures (WCAG 2.5.5).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');
const vm = require('node:vm');
const scan = require('./browser/site-accessibility.playwright.cjs');
/** The section of the app's pages. */
const APP = `/${products.name('app', 'route')}`;
const reading = require('./browser/site-reading.cjs');
const htmlcs = require('./lib/htmlcs.cjs');
const { stripHtmlBlocks } = require('../lib/html-strip.cjs');
const targetSize = require('./lib/target-size.cjs');

const ROOT = path.resolve(__dirname, '../..');

/** The ratchet: new rows and higher counts fail, lower counts are reported. */
function checkComparison() {
	const baseline = {
		'a | light | page | rule': 3,
		'b | dark | page | rule': 1
	};
	assert.deepEqual(scan.compareWithBaseline({ ...baseline }, baseline), {
		regressions: [],
		improvements: []
	});
	const worse = scan.compareWithBaseline({ ...baseline, 'a | light | page | rule': 4 }, baseline);
	assert.equal(worse.regressions.length, 1, 'A higher count is a regression');
	const added = scan.compareWithBaseline({ ...baseline, 'c | light | page | new': 1 }, baseline);
	assert.equal(added.regressions.length, 1, 'A rule absent from the baseline is a regression');
	const better = scan.compareWithBaseline({ 'a | light | page | rule': 2 }, baseline);
	assert.deepEqual(better.regressions, []);
	assert.equal(
		better.improvements.length,
		2,
		'A lower or vanished count asks to lower the baseline'
	);
	assert.deepEqual(
		scan.countsOf([
			{ route: 'b', scheme: 'dark', frame: 'page', rule: 'r', nodes: 2 },
			{ route: 'a', scheme: 'light', frame: 'page', rule: 'r', nodes: 5 }
		]),
		{ 'a | light | page | r': 5, 'b | dark | page | r': 2 }
	);
}

/** Each language's baseline only names audited pages, both schemes and positive counts. */
function checkBaseline() {
	for (const files of Object.values(scan.BASELINE_FILES))
		for (const key of Object.keys(scan.readBaseline(files.axe))) {
			const [route, scheme] = key.split(' | ');
			assert.ok(scan.AUDITED_ROUTES.includes(route), 'Baseline names an unaudited page: ' + key);
			assert.ok(scan.COLOR_SCHEMES.includes(scheme), 'Baseline names an unknown scheme: ' + key);
		}
	assert.deepEqual([...scan.COLOR_SCHEMES], ['light', 'dark']);
	// The target is WCAG 2.2 AAA (maintainer, 2026-11-23): every level of every version.
	for (const tag of ['wcag22aa', 'wcag2aaa', 'wcag21aaa', 'wcag22aaa'])
		assert.ok(scan.WCAG_TAGS.includes(tag), 'The site scan runs ' + tag);
	// axe stops at the 24 px of 2.5.8: the scan measures the 44 px of 2.5.5
	// itself, in every page and frame, and counts them in the same ratchet.
	assert.equal(scan.TARGET_SIZE_RULE, 'target-size-enhanced');
	assert.match(
		fs.readFileSync(path.join(__dirname, 'browser', 'site-accessibility.playwright.cjs'), 'utf8'),
		/frame\.evaluate\(targetSize\.targetSizeProblems, targetSize\.MINIMUM_PX\)/,
		'The site scan measures the 44 px targets in each frame'
	);
	const row = scan.compareWithBaseline({ ['/ | light | page | ' + scan.TARGET_SIZE_RULE]: 1 }, {});
	assert.equal(row.regressions.length, 1, 'A new small target is a regression');
}

/**
 * HTML_CodeSniffer (maintainer, 2026-11-24): an exact pin whose bundle is the
 * one injected, the WCAG2AAA standard, a contrast it could not compute kept
 * apart from a measured one, and a baseline that only names audited pages,
 * both schemes and HTML_CodeSniffer codes.
 */
function checkHtmlcs() {
	const manifest = JSON.parse(fs.readFileSync(path.join(ROOT, 'package.json'), 'utf8'));
	const pin = manifest.devDependencies.html_codesniffer;
	assert.match(pin, /^\d+\.\d+\.\d+$/, 'html_codesniffer is pinned to an exact version');
	const source = htmlcs.htmlcsSource();
	assert.ok(
		source.includes('html_codesniffer - v' + pin + ' '),
		'The injected bundle is the pinned one'
	);
	assert.match(
		source,
		/\}\)\.call\(window, undefined, undefined, undefined\);\n\(function resolveColours\(\)/,
		'The bundle ignores AMD, and its colours are resolved by the browser once it is installed'
	);
	assert.ok(
		source.includes(')();\nwindow.ErgoptiHtmlcs = { elementPath: function elementPath('),
		'The colour resolver runs as the bundle loads, then the page helper is installed'
	);
	// A hidden element's error counts (maintainer decision), settled only by a
	// scan of the same group that renders the element; SVG labels are measured
	// on the pixels, so the tool's own verdict on them is dropped.
	assert.equal(htmlcs.UNRENDERED_SUFFIX, '.Unrendered');
	assert.equal(htmlcs.SVG_PIXELS_SUFFIX, '.SvgPixels');
	// Text over a gradient or an image is measured on the pixels too: its
	// failures count under their own suffix, and the scan runs that measure.
	assert.equal(htmlcs.PIXELS_SUFFIX, '.Pixels');
	assert.match(
		fs.readFileSync(path.join(__dirname, 'lib', 'htmlcs.cjs'), 'utf8'),
		/errors\.push\(\.\.\.\(await measureOnPixels\(frame, unmeasured\)\)\)/
	);
	const hidden = (path) => ({
		rule: htmlcs.HTMLCS_RULE_PREFIX + 'WCAG2AAA.X' + htmlcs.UNRENDERED_SUFFIX,
		nodes: 1,
		targets: ['h2'],
		elements: [{ path, target: 'h2' }]
	});
	const settled = htmlcs.settleUnrendered([
		{ group: 'w | light', errors: [hidden('#a')], rendered: [] },
		{ group: 'w | light', errors: [], rendered: ['#a'] },
		{ group: 'w | dark', errors: [hidden('#a')], rendered: [] },
		{ group: 'w | light', errors: [hidden('#b')], rendered: [] }
	]);
	assert.deepEqual(
		settled.map((rows) => rows.length),
		[0, 0, 1, 1],
		'A state that renders the element settles it in its group only; one no state renders stays counted'
	);
	const measured = fs.readFileSync(path.join(__dirname, 'lib', 'htmlcs.cjs'), 'utf8');
	assert.match(measured, /isContrast && element instanceof SVGElement\) continue/);
	assert.equal(htmlcs.HTMLCS_STANDARD, 'WCAG2AAA');
	assert.ok(htmlcs.CONTRAST_CODE.test('WCAG2AAA.Principle1.Guideline1_4.1_4_6.G17.Fail'));
	assert.ok(htmlcs.CONTRAST_CODE.test('WCAG2AAA.Principle1.Guideline1_4.1_4_6.G18.Fail'));
	assert.ok(!htmlcs.CONTRAST_CODE.test('WCAG2AAA.Principle1.Guideline1_1.1_1_1.H37'));
	for (const files of Object.values(scan.BASELINE_FILES))
		for (const key of Object.keys(scan.readHtmlcsBaseline(files.htmlcs))) {
			const [route, scheme] = key.split(' | ');
			assert.ok(scan.AUDITED_ROUTES.includes(route), 'HTML_CodeSniffer baseline page: ' + key);
			assert.ok(scan.COLOR_SCHEMES.includes(scheme), 'HTML_CodeSniffer baseline scheme: ' + key);
		}
	const row = scan.compareWithBaseline(
		{ ['/ | dark | page | ' + htmlcs.HTMLCS_RULE_PREFIX + 'WCAG2AAA.X']: 1 },
		{}
	);
	assert.equal(row.regressions.length, 1, 'A new HTML_CodeSniffer error is a regression');
	assert.match(
		fs.readFileSync(path.join(__dirname, 'browser', 'site-accessibility.playwright.cjs'), 'utf8'),
		/htmlcs\.scanHtmlcs\(frame, sources\.htmlcs\)/,
		'The site scan runs HTML_CodeSniffer in each frame'
	);
	assert.match(
		fs.readFileSync(path.join(__dirname, 'browser', 'site-accessibility.playwright.cjs'), 'utf8'),
		/await htmlcs\.checkPixelMeasure\(browser, sources\.htmlcs\);/,
		'The site scan proves the pixel measure fails low contrast before trusting it'
	);
}

/**
 * The public statement names the level the gates hold the project to: WCAG 2.2
 * AAA since the maintainer's request of 2026-11-23, in its text and its
 * description, and lists the 44 px targets among its known gaps while the
 * ratchet still counts some.
 */
function checkStatementTarget() {
	const statement = fs.readFileSync(
		path.join(ROOT, 'apps/site/src/web/routes/accessibilite/+page.svelte'),
		'utf8'
	);
	assert.match(statement, /<strong>AAA<\/strong>/, 'The statement names AAA as the target');
	assert.match(statement, /objectif WCAG 2\.2 AAA/, 'Its description names AAA too');
	assert.doesNotMatch(
		statement,
		/<strong>AA<\/strong>|objectif WCAG 2\.2 AA,/,
		'No AA target left'
	);
	const small = Object.keys(scan.readBaseline()).some((key) => key.endsWith(scan.TARGET_SIZE_RULE));
	if (small) assert.match(statement, /44 pixels/, 'The known gaps name the small targets');
}

/** Every page of apps/site/src/web/routes is audited, except the former addresses that redirect. */
function checkRouteCoverage() {
	const routesRoot = path.join(ROOT, 'apps/site/src/web/routes');
	const pages = [];
	const walk = (directory) => {
		for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
			const full = path.join(directory, entry.name);
			if (entry.isDirectory()) walk(full);
			else if (entry.name === '+page.svelte') pages.push(full);
		}
	};
	walk(routesRoot);
	assert.ok(pages.length >= 15, 'The route walk found the site pages');
	for (const file of pages) {
		if (fs.readFileSync(file, 'utf8').includes('LegacyRedirect')) continue;
		// A route group, (site), is in no URL; a [parameter] needs one of its pages audited.
		const segments = path
			.relative(routesRoot, path.dirname(file))
			.split(path.sep)
			.filter((segment) => segment && !/^\(.+\)$/.test(segment));
		const normalized = '/' + segments.join('/');
		const matches = (route) => {
			const parts = route.split('/').filter(Boolean);
			return (
				parts.length === segments.length &&
				segments.every((segment, i) => /^\[.+\]$/.test(segment) || segment === parts[i])
			);
		};
		assert.ok(
			scan.AUDITED_ROUTES.some(matches),
			'Page missing from the accessibility audit: ' + normalized
		);
	}
}

/** A tiny DOM and storage, enough for a11y_prefs.js. */
function loadPreferences({ storage, seed }) {
	const attributes = new Map();
	const head = [];
	const listeners = {};
	const root = {
		setAttribute: (name, value) => attributes.set(name, String(value)),
		removeAttribute: (name) => attributes.delete(name),
		getAttribute: (name) => (attributes.has(name) ? attributes.get(name) : null)
	};
	const document = {
		currentScript: {
			src: 'https://ergopti.fr/dev/ergopti_plus/_shared/ui/a11y_prefs.js'
		},
		documentElement: root,
		head: { appendChild: (node) => head.push(node) },
		getElementById: (id) => head.find((node) => node.id === id) || null,
		createElement: () => ({})
	};
	root.ownerDocument = document;
	const window = {
		localStorage: storage,
		__ergopti_reading: seed,
		matchMedia: () => ({ matches: false }),
		addEventListener: (type, listener) => (listeners[type] = listener)
	};
	const source = fs.readFileSync(repoPaths.abs('lab.ui', 'a11y_prefs.js'), 'utf8');
	vm.runInNewContext(source, {
		window,
		document,
		URL,
		JSON,
		Object,
		Boolean,
		String
	});
	return { api: window.ErgoptiA11yPrefs, attributes, head, listeners };
}

function memoryStorage(initial = {}) {
	const values = { ...initial };
	return {
		values,
		getItem: (key) => (Object.hasOwn(values, key) ? values[key] : null),
		setItem: (key, value) => (values[key] = String(value)),
		removeItem: (key) => delete values[key]
	};
}

function blockedStorage() {
	const refuse = () => {
		throw new Error('SecurityError');
	};
	return { getItem: refuse, setItem: refuse, removeItem: refuse };
}

function checkPreferences() {
	const key = 'ergopti-a11y-preferences';
	// Stored values apply before the first paint; unknown names and values are ignored.
	const stored = memoryStorage({
		[key]: JSON.stringify({
			motion: 'reduce',
			font: 'comic',
			text: '150',
			extra: 'x'
		})
	});
	const loaded = loadPreferences({ storage: stored });
	assert.equal(loaded.attributes.get('data-a11y-motion'), 'reduce');
	assert.equal(loaded.attributes.get('data-a11y-text'), '150');
	assert.equal(loaded.attributes.has('data-a11y-font'), false, 'Unknown value ignored');
	assert.equal(loaded.api.reducedMotion(), true, 'The site setting reduces motion');
	// The font stylesheet is linked once, relative to the script, under any base path.
	assert.equal(loaded.api.save({ font: 'hyperlegible' }), true);
	assert.equal(loaded.head.length, 1);
	assert.equal(
		loaded.head[0].href,
		'https://ergopti.fr/dev/ergopti_plus/_shared/ui/fonts/atkinson-hyperlegible/font.css'
	);
	assert.equal(loaded.attributes.has('data-a11y-motion'), false, 'A save replaces the whole map');
	loaded.api.save({ font: 'hyperlegible', contrast: 'high' });
	assert.equal(loaded.head.length, 1, 'The font stylesheet is linked only once');
	assert.deepEqual(JSON.parse(stored.values[key]), {
		font: 'hyperlegible',
		contrast: 'high'
	});
	// The dyslexia font is served by the site too, from its own folder, and
	// the reading and colour settings reach the root as their attributes.
	loaded.api.save({ font: 'dyslexic', measure: 'short', align: 'start', colors: 'cvd' });
	assert.equal(loaded.head.length, 2, 'Each picked font links its own stylesheet once');
	assert.equal(
		loaded.head[1].href,
		'https://ergopti.fr/dev/ergopti_plus/_shared/ui/fonts/opendyslexic/font.css'
	);
	assert.equal(loaded.attributes.get('data-a11y-font'), 'dyslexic');
	assert.equal(loaded.attributes.get('data-a11y-measure'), 'short');
	assert.equal(loaded.attributes.get('data-a11y-align'), 'start');
	assert.equal(loaded.attributes.get('data-a11y-colors'), 'cvd');
	loaded.api.save({ colors: 'protanopia', align: 'justify' });
	assert.equal(loaded.attributes.has('data-a11y-colors'), false, 'Unknown colour value ignored');
	assert.equal(loaded.attributes.has('data-a11y-align'), false, 'Unknown alignment ignored');
	for (const font of ['atkinson-hyperlegible', 'opendyslexic']) {
		const folder = path.join(ROOT, repoPaths.rel('lab.ui'), 'fonts', font);
		assert.ok(fs.existsSync(path.join(folder, 'OFL.txt')), font + ' ships its licence');
		const css = fs.readFileSync(path.join(folder, 'font.css'), 'utf8');
		for (const [, file] of css.matchAll(/url\('([^']+)'\)/g))
			assert.ok(fs.existsSync(path.join(folder, file)), font + ' serves ' + file + ' itself');
		assert.doesNotMatch(css, /https?:/, font + ' is never loaded from a CDN');
	}
	// Defaults remove the stored entry instead of writing a no-op map.
	loaded.api.save({ font: 'default' });
	assert.equal(Object.hasOwn(stored.values, key), false);
	// Another document (the site around a Studio frame) changed the storage.
	stored.values[key] = JSON.stringify({ spacing: 'wide' });
	loaded.listeners.storage({ key });
	assert.equal(loaded.attributes.get('data-a11y-spacing'), 'wide');
	// Blocked storage reads as no preference and a save still applies to the page.
	const blocked = loadPreferences({ storage: blockedStorage() });
	assert.equal(blocked.attributes.size, 0);
	assert.equal(blocked.api.save({ contrast: 'high' }), false, 'The refused write is reported');
	assert.equal(blocked.attributes.get('data-a11y-contrast'), 'high');
	// Malformed JSON is no preference, not a crash.
	assert.equal(loadPreferences({ storage: memoryStorage({ [key]: '{' }) }).attributes.size, 0);
	// An app window's host seeds the reader's choice; it wins over storage
	// and is sanitized like a stored map.
	const seeded = loadPreferences({
		storage: blockedStorage(),
		seed: { font: 'hyperlegible', spacing: 'wide', motion: 'reduce', text: '999' }
	});
	assert.equal(seeded.attributes.get('data-a11y-font'), 'hyperlegible');
	assert.equal(seeded.attributes.get('data-a11y-spacing'), 'wide');
	assert.equal(seeded.attributes.get('data-a11y-motion'), 'reduce');
	assert.equal(
		seeded.attributes.has('data-a11y-text'),
		false,
		'An unknown seeded value is ignored'
	);
	const over = loadPreferences({
		storage: memoryStorage({ [key]: JSON.stringify({ contrast: 'high' }) }),
		seed: { spacing: 'wide' }
	});
	assert.equal(over.attributes.has('data-a11y-contrast'), false, 'The seed wins over storage');
}

/**
 * No button inside a link anywhere on the site: two focus stops for one
 * action and an invalid tree for assistive technology (axe does not flag a
 * button in a link). A download or a page reached from a button look is a
 * link styled as one (apps/site/src/web/lib/css/buttons.css, .button-link).
 */
function checkNoButtonInLink() {
	const offenders = [];
	const walk = (directory) => {
		for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
			const full = path.join(directory, entry.name);
			if (entry.isDirectory()) walk(full);
			else if (entry.name.endsWith('.svelte')) {
				const source = fs.readFileSync(full, 'utf8');
				// A link's opening tag, then a button before that link closes.
				for (const match of source.matchAll(/<a\b[^>]*>((?:(?!<\/a\s*>)[\s\S])*?)<button\b/g))
					offenders.push(path.relative(ROOT, full) + ' @' + match.index);
			}
		}
	};
	walk(repoPaths.abs('site'));
	assert.deepEqual(offenders, [], 'A button nested in a link');
	// The check itself finds the shape it forbids.
	assert.match('<a href="x" download>\n\t<button>y</button></a>', /<a\b[^>]*>[\s\S]*?<button\b/);
}

/**
 * The Ergopti+ hero demo cycles on its own for longer than five seconds, so
 * it offers a pause (WCAG 2.2.2): the button exists, stops the cycle and
 * starts it again, and the page translates its words.
 */
function checkHeroPause() {
	const hero = fs.readFileSync(
		path.join(ROOT, 'apps/site/src/web/routes/ergoptia/Hero.svelte'),
		'utf8'
	);
	assert.match(
		hero,
		/class="demo-pause"[^>]*onclick=\{togglePause\}/,
		'The hero has a pause button'
	);
	assert.match(hero, /if \(!cycles \|\| paused\) \{/, 'A pause stops the cycle');
	const english = fs.readFileSync(
		path.join(ROOT, 'apps/site/src/web/routes/ergoptia/locales/en.js'),
		'utf8'
	);
	for (const words of ['Mettre la démo en pause', 'Relancer la démo'])
		assert.ok(english.includes(`'${words}'`), 'English for ' + words);
}

/**
 * The reading ratchet (site-reading.cjs): its rows are counted per page,
 * reading mode, frame and check, the Studio frames are measured like the
 * page but for the site header, its baseline only names audited pages, known
 * modes, frames and their checks, and the « zoom » mode applies the WCAG 1.4.12 values.
 */
function checkReadingRatchet() {
	assert.deepEqual(Object.keys(reading.READING_MODES).sort(), [
		'default',
		'text',
		'text-320',
		'text-375',
		'zoom',
		'zoom-320',
		'zoom-375',
		'zoom-4x'
	]);
	// 400 % zoom of a 1280 × 1024 window (WCAG 1.4.10's reference): a quarter
	// of the CSS pixels, four times the device pixels, with no spacing sheet.
	const zoom400 = reading.READING_MODES['zoom-4x'];
	assert.deepEqual(zoom400.viewport, { width: 1280 / 4, height: 1024 / 4 });
	assert.equal(zoom400.deviceScaleFactor, 4);
	assert.equal(zoom400.preferences, null);
	assert.equal(zoom400.styleSheet, null);
	assert.deepEqual(zoom400.checks, ['reflow', 'text-clipped', 'text-overlap', 'header-cover']);
	assert.deepEqual(reading.frameChecks('zoom-4x'), ['reflow', 'text-clipped', 'text-overlap']);
	// Reflow (WCAG 1.4.10) on a phone, with 200 % text and with 200 % zoom.
	assert.deepEqual(reading.REFLOW_WIDTHS, [320, 375]);
	for (const width of reading.REFLOW_WIDTHS) {
		const text = reading.READING_MODES['text-' + width];
		const zoom = reading.READING_MODES['zoom-' + width];
		assert.equal(text.viewport.width, width);
		assert.deepEqual(text.preferences, { text: '200', spacing: 'wide' });
		assert.equal(text.deviceScaleFactor, 1);
		assert.equal(zoom.viewport.width, width);
		assert.equal(zoom.deviceScaleFactor, 2);
		assert.equal(zoom.preferences, null);
		for (const mode of [text, zoom]) assert.deepEqual(mode.checks, ['reflow']);
	}
	// A page left out of a mode is named, audited and left out of that mode only.
	for (const [mode, routes] of Object.entries(reading.PENDING_ROUTES)) {
		assert.ok(Object.hasOwn(reading.READING_MODES, mode), 'Pending reading mode: ' + mode);
		for (const route of routes) {
			assert.ok(scan.AUDITED_ROUTES.includes(route), 'Pending page not audited: ' + route);
			assert.ok(reading.isPending(mode, route));
		}
	}
	assert.equal(reading.isPending('text-375', '/lab'), false);
	assert.equal(reading.isPending('zoom-320', '/lab'), false);
	for (const value of [
		'line-height: 1.5',
		'letter-spacing: 0.12em',
		'word-spacing: 0.16em',
		'margin-bottom: 2em'
	])
		assert.ok(reading.TEXT_SPACING_CSS.includes(value), 'WCAG 1.4.12 spacing: ' + value);
	assert.deepEqual(reading.READING_MODES.text.preferences, { text: '200', spacing: 'wide' });
	// 200 % zoom of the scan's 1440 × 900 window: half the CSS pixels, twice the device pixels.
	assert.deepEqual(reading.READING_MODES.zoom.viewport, { width: 720, height: 450 });
	assert.equal(reading.READING_MODES.zoom.deviceScaleFactor, 2);
	assert.equal(reading.MAX_LINE_CHARACTERS, 80);
	assert.deepEqual(
		scan.readingCountsOf([
			{ route: '/b', mode: 'text', frame: 'page', check: 'text-clipped', elements: ['x', 'y'] },
			{
				route: '/b',
				mode: 'text',
				frame: 'ergopti_plus/_shared/ui/layout_editor/index.html',
				check: 'text-clipped',
				elements: ['z']
			},
			{ route: '/a', mode: 'zoom', frame: 'page', check: 'text-overlap', elements: [] }
		]),
		{
			'/b | text | ergopti_plus/_shared/ui/layout_editor/index.html | text-clipped': 1,
			'/b | text | page | text-clipped': 2
		},
		'Rows are counted per frame, rows without an element are left out'
	);
	// The Studio frames are measured too, for every check but the site
	// header's, which only the page has, and the plain-language one, whose
	// words come from the locale catalogue.
	assert.deepEqual(reading.FRAME_SKIPPED_CHECKS, ['header-cover', 'long-sentence']);
	for (const mode of Object.keys(reading.READING_MODES))
		assert.deepEqual(
			reading.frameChecks(mode),
			reading.READING_MODES[mode].checks.filter(
				(check) => !reading.FRAME_SKIPPED_CHECKS.includes(check)
			),
			'Frame checks of ' + mode
		);
	assert.deepEqual(reading.frameChecks('default'), ['justified-text', 'line-length']);
	// A frame's pending elements name a Studio page, a frame check, a selector
	// and a reason, and are left out of that frame only.
	for (const row of reading.PENDING_FRAME_ELEMENTS) {
		assert.match(row.frame, /^ergopti_plus\/_shared\/ui\/[a-z_]+\/index\.html$/);
		assert.ok(
			Object.keys(reading.READING_MODES).some((mode) =>
				reading.frameChecks(mode).includes(row.check)
			),
			'Pending frame check: ' + row.check
		);
		assert.ok(row.selector.length > 0 && row.reason.length > 40, 'Pending row explained');
		assert.deepEqual(reading.pendingSelectors(row.frame, [row.check]), [row.selector]);
		assert.deepEqual(reading.pendingSelectors('page', [row.check]), []);
		assert.deepEqual(reading.pendingSelectors(row.frame, ['reflow']), []);
	}
	assert.deepEqual(reading.frameChecks('text'), ['text-clipped', 'text-overlap', 'justified-text']);
	assert.throws(() => reading.frameChecks('huge'), /Unknown reading mode/);
	const readingKeys = Object.values(scan.BASELINE_FILES).flatMap((files) =>
		Object.keys(scan.readBaseline(files.reading, 4))
	);
	for (const key of readingKeys) {
		const [route, mode, frame, check] = key.split(' | ');
		assert.ok(
			scan.AUDITED_ROUTES.includes(route),
			'Reading baseline names an unaudited page: ' + key
		);
		const checks =
			frame === 'page' ? reading.READING_MODES[mode]?.checks : reading.frameChecks(mode);
		assert.ok(checks?.includes(check), 'Reading baseline names an unknown mode or check: ' + key);
		assert.ok(
			frame === 'page' || /^ergopti_plus\/_shared\/ui\/[a-z_]+\/index\.html$/.test(frame),
			'Reading baseline names an unknown frame: ' + key
		);
	}
	const options = reading.optionsFor('default');
	assert.deepEqual(options.checks, ['justified-text', 'line-length', 'long-sentence']);
	// Plain language (WCAG 3.1.5): 30 words or more is a long sentence.
	assert.equal(options.maxSentenceWords, 29);
	assert.deepEqual(options.exclude, []);
	// The site exempts no two-dimensional content from reflow: its tables scroll in their own box.
	assert.deepEqual(options.reflowExempt, []);
	assert.equal(options.reflowScrollers, false);
	// The header grows with the text: what sits under it is checked where it grows.
	for (const mode of ['zoom', 'text'])
		assert.ok(reading.READING_MODES[mode].checks.includes('header-cover'), mode + ' header cover');
	assert.equal(reading.optionsFor('text').headerSelector, reading.SITE_HEADER_SELECTOR);
	assert.throws(() => reading.optionsFor('huge'), /Unknown reading mode/);
}

/**
 * No justified text anywhere on the site (WCAG 1.4.8): the uneven word gaps
 * make « rivers » that dyslexic readers lose their line in. The browser gate
 * counts justified blocks on the built pages; this one refuses the rule in the
 * sources, where it is cheaper to see.
 */
function checkNoJustifiedText() {
	const offenders = [];
	const walk = (directory) => {
		for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
			const full = path.join(directory, entry.name);
			if (entry.isDirectory()) walk(full);
			else if (/\.(css|svelte)$/.test(entry.name)) {
				const source = fs.readFileSync(full, 'utf8');
				for (const match of source.matchAll(/text-align\s*:\s*justify|text-justify\s*:/g))
					offenders.push(path.relative(ROOT, full) + ' @' + match.index);
			}
		}
	};
	walk(repoPaths.abs('site'));
	assert.deepEqual(offenders, [], 'Justified text on the site');
}

/**
 * The sticky header is at least --header-height tall and grows with the
 * text, so a box placed under it offsets by --header-offset, its measured
 * height (Header.svelte). Only the header itself reads the minimum; a new
 * offender would be listed here, so the list can only shrink.
 */
const HEADER_HEIGHT_PENDING = Object.freeze([]);
function checkHeaderOffset() {
	const users = [];
	const walk = (directory) => {
		for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
			const full = path.join(directory, entry.name);
			if (entry.isDirectory()) walk(full);
			else if (/\.(css|svelte)$/.test(entry.name)) {
				const source = fs.readFileSync(full, 'utf8');
				if (source.includes('var(--header-height)'))
					users.push(path.relative(ROOT, full).split(path.sep).join('/'));
			}
		}
	};
	walk(repoPaths.abs('site'));
	assert.deepEqual(
		users.sort(),
		['apps/site/src/web/lib/components/Header.svelte', ...HEADER_HEIGHT_PENDING].sort(),
		'Offset by var(--header-offset), the header measured height, not its minimum'
	);
	const header = fs.readFileSync(
		path.join(ROOT, 'apps/site/src/web/lib/components/Header.svelte'),
		'utf8'
	);
	assert.match(header, /new ResizeObserver/, 'The header measures itself');
	assert.match(header, /setProperty\('--header-offset'/, 'The header publishes its height');
}

/**
 * The site's accessibility stylesheet gives each control the scan measures
 * its 44 px, as theme.css does in the Studio frames it holds.
 */
function checkTargetMinimum() {
	const css = fs.readFileSync(
		path.join(ROOT, 'apps/site/src/web/lib/css/accessibility.css'),
		'utf8'
	);
	assert.deepEqual(targetSize.stylesheetTargetProblems(css, '--site-target-min'), []);
}

/**
 * The cognitive checks (lib/cognitive-checks.cjs) in the site gate: the
 * header and the footer are its repeated regions, a page whose links moved
 * or were renamed counts one row of its own in the light scheme, and every
 * page and frame runs the label and timed-notice collectors.
 */
function checkCognitive() {
	assert.deepEqual(scan.NAVIGATION_REGIONS, {
		header: '#page > header, header.top',
		footer: '#page > footer, footer.foot'
	});
	const links = (names) => ({
		lang: 'fr',
		links: names.map((name) => ({ href: '/' + name, name }))
	});
	const rows = scan.navigationFindings(
		[
			{ route: '/', regions: { header: links(['a', 'b']), footer: links(['c']) } },
			{ route: '/x', regions: { header: links(['b', 'a']), footer: null } }
		],
		'fr'
	);
	assert.equal(rows.length, 1, 'One row for the page whose header moved');
	assert.deepEqual(
		[rows[0].locale, rows[0].route, rows[0].scheme, rows[0].frame, rows[0].rule, rows[0].nodes],
		['fr', '/x', 'light', 'page', 'consistent-navigation', 1]
	);
	assert.throws(() => scan.navigationFindings([], 'de'), /Unknown scan locale/);
	const source = fs.readFileSync(
		path.join(__dirname, 'browser', 'site-accessibility.playwright.cjs'),
		'utf8'
	);
	for (const needle of [
		'cognitive.collectLabels',
		'cognitive.LABEL_RULE',
		'cognitive.observeDismissals',
		'cognitive.readDismissals',
		'cognitive.collectNavigation',
		'navigationFindings(navigation, locale)'
	])
		assert.ok(source.includes(needle), 'The site gate runs ' + needle);
}

/**
 * Both languages of the site are scanned (maintainer, 2026-12-08): every
 * page, scheme and reading mode in English and in French, each judged by its
 * own committed baselines, so a row only one language shows (an injected
 * French violation) fails the gate even when the other language's baseline
 * holds the same key.
 */
function checkLocales() {
	assert.deepEqual(scan.SCAN_LOCALES, { en: 'en-US', fr: 'fr-FR' });
	assert.ok(Object.hasOwn(scan.SCAN_LOCALES, scan.EXERCISE_LOCALE));
	assert.deepEqual(Object.keys(scan.BASELINE_FILES), Object.keys(scan.SCAN_LOCALES));
	const files = Object.values(scan.BASELINE_FILES).flatMap((each) => Object.values(each));
	assert.equal(new Set(files).size, files.length, 'Each language has its own baseline files');
	for (const file of files) assert.ok(fs.existsSync(file), 'Committed baseline ' + file);
	assert.equal(scan.BASELINE_FILES.en.axe, scan.BASELINE_PATH);
	const key = '/ | light | page | color-contrast-enhanced';
	const row = (locale, nodes) => ({
		locale,
		route: '/',
		scheme: 'light',
		frame: 'page',
		rule: 'color-contrast-enhanced',
		nodes
	});
	const scanned = {
		findings: [row('en', 2), row('fr', 3)],
		reading: [],
		htmlcs: []
	};
	assert.deepEqual(scan.localeCounts(scanned, 'fr').axe, { [key]: 3 });
	const baselines = { en: { [key]: 3 }, fr: { [key]: 2 } };
	const judged = scan.compareLocales(scanned, ['en', 'fr'], (locale) => ({
		axe: baselines[locale],
		reading: {},
		htmlcs: {}
	}));
	assert.deepEqual(
		judged.axe.regressions,
		['fr | ' + key + ': 3 node(s), baseline 2'],
		'A French-only violation fails, whatever the English baseline allows'
	);
	assert.deepEqual(judged.axe.improvements, ['en | ' + key + ': 2 < 3']);
	const unscanned = scan.compareLocales(
		{ findings: [row('fr', 1)], reading: [], htmlcs: [] },
		['en'],
		() => ({ axe: {}, reading: {}, htmlcs: {} })
	);
	assert.deepEqual(unscanned.axe.regressions, [], 'A language is judged only when scanned');
	const source = fs.readFileSync(
		path.join(__dirname, 'browser', 'site-accessibility.playwright.cjs'),
		'utf8'
	);
	assert.match(source, /locale: SCAN_LOCALES\[locale\],/, 'The context reads the scanned language');
	assert.match(
		source,
		/locales = Object\.keys\(SCAN_LOCALES\)\n\) \{/,
		'The site scan covers every language by default'
	);
}

/**
 * The folded answers a page is scanned open: each route is audited and its
 * selector names disclosures its source still draws, so a renamed class
 * cannot leave the answers folded and their contrast unmeasured again.
 */
function checkUnfoldedDisclosures() {
	const sources = {
		'/ergopti/presentation': [
			repoPaths.rel('keyviz', 'src', 'web', 'mount.js'),
			repoPaths.rel('keyviz', 'src', 'common', 'panels.js')
		],
		[`${APP}/ai`]: repoPaths.rel('site.routes', `(site)${APP}/ai/+page.svelte`),
		[`${APP}/text-expansion/french-autocorrection`]: repoPaths.rel(
			'site.routes',
			`(site)${APP}/text-expansion/[family]/+page.svelte`
		),
		'/ergoptia/hotstrings': 'apps/site/src/web/routes/ergoptia/TextReplacements.svelte'
	};
	assert.deepEqual(
		Object.keys(scan.UNFOLDED_DISCLOSURES).sort(),
		Object.keys(sources).sort(),
		'Each unfolded page names the source of its disclosures'
	);
	for (const [route, selector] of Object.entries(scan.UNFOLDED_DISCLOSURES)) {
		assert.ok(scan.AUDITED_ROUTES.includes(route), 'Unfolded route not audited: ' + route);
		const drawn = [sources[route]]
			.flat()
			.map((file) => fs.readFileSync(path.join(ROOT, file), 'utf8'))
			.join('\n');
		for (const disclosure of selector.split(', ')) {
			const [tag, className] = disclosure.split('.');
			assert.equal(tag, 'details', 'Only disclosures are unfolded: ' + disclosure);
			assert.match(
				drawn,
				new RegExp(
					'<details[^>]*class="([^"]* )?' + className + '[ "]|\\.className = \'' + className + "'"
				),
				route + ' draws no ' + disclosure
			);
		}
	}
}

/**
 * The CI shards (planShards): together they hold the whole scan exactly once,
 * each slow page alone per language and scheme, and the judge requires every
 * shard's file, refuses a foreign or changed one, and settles the hidden
 * elements of one shard by what another rendered, as one whole scan does.
 */
function checkShards() {
	const whole = scan.siteWork(
		scan.AUDITED_ROUTES,
		false,
		Object.keys(reading.READING_MODES),
		Object.keys(scan.SCAN_LOCALES)
	);
	const shards = scan.planShards();
	assert.deepEqual(scan.shardCoverageProblems(shards, whole), []);
	assert.equal(
		whole.scans.length,
		scan.AUDITED_ROUTES.length * scan.COLOR_SCHEMES.length * Object.keys(scan.SCAN_LOCALES).length
	);
	for (const route of scan.SLOW_ROUTES) {
		assert.ok(scan.AUDITED_ROUTES.includes(route), 'Slow route not audited: ' + route);
		for (const shard of Object.values(shards))
			if (shard.scans.some((item) => item.route === route))
				assert.equal(shard.scans.length, 1, 'A slow page is scanned alone: ' + route);
	}
	// No shard is the run's longest job again: the page scans, the reading
	// checks and the behaviour checks of one language each have their own
	// shards, and a page scan shard holds one language in one scheme.
	for (const [name, shard] of Object.entries(shards)) {
		const parts = [shard.scans.length > 0, shard.reading.length > 0, shard.exercise];
		assert.equal(parts.filter(Boolean).length, 1, 'One kind of work per shard: ' + name);
		assert.ok(
			new Set(shard.scans.map((item) => item.locale + ' ' + item.scheme)).size <= 1,
			'One language and scheme per page scan shard: ' + name
		);
		assert.ok(
			new Set(shard.reading.map((item) => item.locale)).size <= 1,
			'One language per reading shard: ' + name
		);
	}
	const [first, second] = Object.keys(shards);
	const without = { ...shards };
	delete without[second];
	assert.ok(scan.shardCoverageProblems(without, whole).length > 0, 'A missing shard is refused');
	assert.ok(
		scan.shardCoverageProblems({ ...shards, again: shards[first] }, whole).length > 0,
		'A repeated shard is refused'
	);
	assert.ok(
		scan.shardCoverageProblems(
			{ ...shards, [second]: { ...shards[second], exercise: true } },
			whole
		).length > 0,
		'The behaviour checks run once'
	);
	assert.ok(
		scan.shardCoverageProblems(
			{ ...shards, [first]: { ...shards[first], scans: shards[first].scans.slice(1) } },
			whole
		).length > 0,
		'A dropped page scan is refused'
	);

	// One shard's unrendered error, settled by the element another shard rendered.
	const where = { locale: 'en', route: '/', scheme: 'light', frame: 'page' };
	const rule = 'htmlcs:X' + htmlcs.UNRENDERED_SUFFIX;
	const error = (paths) => ({
		rule,
		impact: 'serious',
		nodes: paths.length,
		targets: paths,
		elements: paths.map((p) => ({ path: p, target: p }))
	});
	const empty = () => ({
		findings: [],
		navigation: [],
		htmlcsScans: [],
		htmlcsOthers: [],
		reading: []
	});
	const raws = Object.fromEntries(Object.keys(shards).map((name) => [name, empty()]));
	raws[first].htmlcsScans.push({
		group: '/ | page',
		where,
		errors: [error(['a', 'b'])],
		rendered: []
	});
	raws[second].htmlcsScans.push({ group: '/ | page', where: null, errors: [], rendered: ['a'] });
	const owned = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'ergopti-a11y-shards-'));
	try {
		const write = (name, change = {}) =>
			fs.writeFileSync(
				path.join(owned, name + '.json'),
				JSON.stringify({
					shard: name,
					base_path: '/dev',
					work: shards[name],
					raw: raws[name],
					...change
				})
			);
		for (const name of Object.keys(shards)) write(name);
		const judged = scan.judgeShards(owned, '/dev');
		assert.deepEqual(
			judged.htmlcs.map((row) => [row.rule, row.nodes]),
			[[rule, 1]],
			'Another shard settles what it rendered'
		);
		assert.throws(() => scan.judgeShards(owned, ''), /another site/, 'A foreign base path refuses');
		write(second, { work: shards[first] });
		assert.throws(() => scan.judgeShards(owned, '/dev'), /differs from its plan/);
		write(second, { shard: first });
		assert.throws(() => scan.judgeShards(owned, '/dev'), /another shard/);
		fs.rmSync(path.join(owned, second + '.json'));
		assert.throws(() => scan.judgeShards(owned, '/dev'), /Every accessibility shard/);
		write(second);
		fs.writeFileSync(path.join(owned, 'foreign.json'), '{}');
		assert.throws(() => scan.judgeShards(owned, '/dev'), /Every accessibility shard/);
	} finally {
		fs.rmSync(owned, { recursive: true, force: true });
	}
}

checkComparison();
checkShards();
checkUnfoldedDisclosures();
checkLocales();
/**
 * The dev banner's white label sits alone in its element: its signs are
 * decorative emoji of their own, hidden from assistive technology. A colour
 * emoji keeps its paint under the probe's transparent fill, so inside the
 * label the pixel check read its grey as the label's background (2.69:1).
 */
function checkBannerLabelHoldsNoEmoji() {
	const layout = fs.readFileSync(
		repoPaths.abs('site.lib', 'components/LegacyShell.svelte'),
		'utf8'
	);
	const start = layout.indexOf('<aside class="banner"');
	const banner = layout.slice(start, layout.indexOf('</aside>', start));
	assert.ok(banner.includes('VERSION DE DEV'), 'the dev banner label is where this check reads it');
	// The shared scanner drops the comments and the hidden spans in one pass;
	// a chain of replacements could splice a new "<!--" (CodeQL alert 178).
	const visible = stripHtmlBlocks(
		banner,
		(name, tag) => name === 'span' && /aria-hidden="true"/.test(tag),
		{ names: ['span'] }
	).replace(/<[^>]*>/g, ' ');
	const emoji = visible.match(/\p{Extended_Pictographic}/gu) || [];
	assert.deepEqual(emoji, [], 'the banner labels hold no emoji outside their own hidden spans');
}

checkBannerLabelHoldsNoEmoji();
checkCognitive();
checkTargetMinimum();
checkBaseline();
checkHtmlcs();
checkStatementTarget();
checkRouteCoverage();
checkPreferences();
checkNoButtonInLink();
checkHeroPause();
checkReadingRatchet();
checkNoJustifiedText();
checkHeaderOffset();
console.log(
	'ok - site accessibility ratchet, both languages, 44 px targets, baseline, HTML_CodeSniffer, statement target, page coverage, preferences, links, hero pause, reading ratchet, no justified text, header offset, unfolded disclosures, CI shards and cognitive checks'
);
