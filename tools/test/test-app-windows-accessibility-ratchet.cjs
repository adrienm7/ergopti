// tools/test/test-app-windows-accessibility-ratchet.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Accessibility Ratchet Contract
 * DESCRIPTION:
 * The browser scan of the Ergopti+ WebView windows
 * ({tools.test}/browser/app-windows-accessibility.playwright.cjs) runs in CI in
 * Chromium; this check runs everywhere, without a browser, and proves what a
 * passing scan cannot: the ratchet refuses a new or higher count, the
 * committed baseline is well formed, every window page under common/ui/ is
 * audited unless a stated reason exempts it, and each fixture posts to the
 * bridge its page really uses, so the fake host answers the right messages.
 * The HTML_CodeSniffer baseline only names audited windows, states, both
 * schemes and HTML_CodeSniffer codes. The shared theme gives every control
 * the 44 px minimum the scan measures (WCAG 2.5.5). The zoom and reflow
 * gate (app-windows-zoom.playwright.cjs) keeps WCAG 1.4.10's sizes and its
 * baseline names audited windows, states, modes and checks only.
 * ==============================================================================
 */

'use strict';

const { abs: repoAbs } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const scan = require('./browser/app-windows-accessibility.playwright.cjs');
const { WINDOWS } = require('./browser/app-windows-fixtures.cjs');
const htmlcs = require('./lib/htmlcs.cjs');
const targetSize = require('./lib/target-size.cjs');
const zoom = require('./browser/app-windows-zoom.playwright.cjs');
const readingGate = require('./browser/app-windows-reading.playwright.cjs');
const cognitive = require('./lib/cognitive-checks.cjs');
const reading = require('./browser/site-reading.cjs');

const UI = repoAbs('lab.ui');
const MANIFEST = JSON.parse(fs.readFileSync(path.join(UI, 'apps.manifest.json'), 'utf8'));

// Pages under common/ui/ that are not app windows of their own, or are
// audited by another gate, each with the reason.
const NOT_AUDITED_HERE = Object.freeze({
	// The Studio pages the site frames: site-accessibility.playwright.cjs scans
	// them and studio-keyboard.playwright.cjs walks them.
	layout_editor: 'Studio page, scanned and walked by the site gates',
	layout_analysis: 'Studio page, scanned and walked by the site gates',
	layout_optimizer: 'Studio page, scanned and walked by the site gates',
	layout_try: 'Studio page, scanned and walked by the site gates',
	ergotype: 'Studio page, scanned and walked by the site gates',
	// The app's Studio window frames the same three pages under one host page.
	layout_editor_window: 'Studio window, its pages are the Studio pages above'
});

/** The ratchet: new rows and higher counts fail, lower counts are reported. */
function checkComparison() {
	const baseline = { 'a | light | filled | rule': 3, 'b | dark | open | rule': 1 };
	assert.deepEqual(scan.compareWithBaseline({ ...baseline }, baseline), {
		regressions: [],
		improvements: []
	});
	const worse = scan.compareWithBaseline({ ...baseline, 'a | light | filled | rule': 4 }, baseline);
	assert.equal(worse.regressions.length, 1, 'A higher count is a regression');
	const added = scan.compareWithBaseline({ ...baseline, 'c | light | filled | new': 1 }, baseline);
	assert.equal(added.regressions.length, 1, 'A rule absent from the baseline is a regression');
	const walk = scan.compareWithBaseline(
		{ ...baseline, ['a | light | filled | ' + scan.WALK_RULE]: 1 },
		baseline
	);
	assert.equal(walk.regressions.length, 1, 'A keyboard-walk problem is a regression');
	// The scan reads each window's outline and counts its problems under their own rule.
	assert.equal(scan.OUTLINE_RULE, 'heading-landmarks', 'The outline has its counted rule');
	assert.match(
		fs.readFileSync(
			path.join(__dirname, 'browser', 'app-windows-accessibility.playwright.cjs'),
			'utf8'
		),
		/outlineProblems\(\{\s*\.\.\.\(await page\.evaluate\(collectOutline\)\),\s*footerStatus: await page\.evaluate\(collectFooterStatus\),\s*stuckStarts: await page\.evaluate\(collectStuckStarts\)\s*\}\)/,
		'The scan judges every window state by its outline'
	);
	const outline = scan.compareWithBaseline(
		{ ...baseline, ['a | light | filled | ' + scan.OUTLINE_RULE]: 1 },
		baseline
	);
	assert.equal(outline.regressions.length, 1, 'A heading or landmark problem is a regression');
	// The keyboard operability and text alternative checks run on every state
	// and count under their own rules; their self check runs before any window.
	const source = fs.readFileSync(
		path.join(__dirname, 'browser', 'app-windows-accessibility.playwright.cjs'),
		'utf8'
	);
	assert.equal(scan.OPERABLE_RULE, 'keyboard-operable');
	assert.equal(scan.IMAGES_RULE, 'text-alternatives');
	// The 44 px targets of WCAG 2.5.5 (axe stops at the 24 px of 2.5.8).
	assert.equal(scan.TARGET_SIZE_RULE, 'target-size-enhanced');
	for (const call of [
		/page\.evaluate\(\s*targetSize\.targetSizeProblems,\s*targetSize\.MINIMUM_PX\s*\)/,
		/page\.evaluate\(appChecks\.operabilityProblems\)/,
		/appChecks\.arrowProblems\(page\)/,
		/appChecks\.escapeProblems\(page\)/,
		/page\.evaluate\(appChecks\.imageProblems\)/,
		/addInitScript\(appChecks\.recordListeners\)/,
		/await selfCheck\(require\('playwright'\)\.chromium\);\s+if \(args\.includes\('--self-check'\)\)/
	])
		assert.match(source, call, 'The scan wires ' + call.source);
	for (const rule of [scan.OPERABLE_RULE, scan.IMAGES_RULE, scan.TARGET_SIZE_RULE]) {
		const row = scan.compareWithBaseline(
			{ ...baseline, ['a | light | filled | ' + rule]: 1 },
			baseline
		);
		assert.equal(row.regressions.length, 1, rule + ' problems are regressions');
	}
	const better = scan.compareWithBaseline({ 'a | light | filled | rule': 2 }, baseline);
	assert.deepEqual(better.regressions, []);
	assert.equal(better.improvements.length, 2, 'A lower or vanished count asks to lower it');
	assert.deepEqual(
		scan.countsOf([
			{ window: 'b', scheme: 'dark', state: 'filled', rule: 'r', nodes: 2 },
			{ window: 'a', scheme: 'light', state: 'filled', rule: 'r', nodes: 5 }
		]),
		{ 'a | light | filled | r': 5, 'b | dark | filled | r': 2 }
	);
}

/** The committed baseline only names audited windows, known schemes and states. */
function checkBaseline() {
	const baseline = scan.readBaseline();
	for (const key of Object.keys(baseline)) {
		const [id, , state] = key.split(' | ');
		const target = WINDOWS.find((each) => each.id === id);
		const states = ['filled', ...(target.states || []).map((each) => each.name)];
		assert.ok(states.includes(state), 'Baseline names an unknown state: ' + key);
	}
	assert.deepEqual([...scan.COLOR_SCHEMES], ['light', 'dark']);
	// The target is WCAG 2.2 AAA (maintainer, 2026-11-23): every level of every version.
	for (const tag of ['wcag22aa', 'wcag2aaa', 'wcag21aaa', 'wcag22aaa'])
		assert.ok(scan.WCAG_TAGS.includes(tag), 'The app windows scan runs ' + tag);
}

/** The HTML_CodeSniffer baseline names audited windows, their states and both schemes. */
function checkHtmlcsBaseline() {
	const baseline = scan.readHtmlcsBaseline();
	for (const key of Object.keys(baseline)) {
		const [id, scheme, state, rule] = key.split(' | ');
		const target = WINDOWS.find((each) => each.id === id);
		const states = ['filled', ...(target.states || []).map((each) => each.name)];
		assert.ok(states.includes(state), 'HTML_CodeSniffer baseline state: ' + key);
		assert.ok(scan.COLOR_SCHEMES.includes(scheme), 'HTML_CodeSniffer baseline scheme: ' + key);
		assert.ok(rule.startsWith(htmlcs.HTMLCS_RULE_PREFIX), 'HTML_CodeSniffer baseline rule: ' + key);
	}
	const row = scan.compareWithBaseline(
		{ ['a | light | filled | ' + htmlcs.HTMLCS_RULE_PREFIX + 'WCAG2AAA.X']: 1 },
		{}
	);
	assert.equal(row.regressions.length, 1, 'A new HTML_CodeSniffer error is a regression');
	assert.match(
		fs.readFileSync(
			path.join(__dirname, 'browser', 'app-windows-accessibility.playwright.cjs'),
			'utf8'
		),
		/htmlcs\.scanHtmlcs\(page, sources\.htmlcs\)/,
		'The app windows scan runs HTML_CodeSniffer in each state'
	);
	assert.match(
		fs.readFileSync(
			path.join(__dirname, 'browser', 'app-windows-accessibility.playwright.cjs'),
			'utf8'
		),
		/htmlcs\.settleUnrendered\(htmlcsScans\)/,
		"A hidden element is settled across the window's states, and counted otherwise"
	);
}

/** Every window page is audited once, or named above with its reason. */
function checkCoverage() {
	const pages = fs
		.readdirSync(UI, { withFileTypes: true })
		.filter(
			(entry) => entry.isDirectory() && fs.existsSync(path.join(UI, entry.name, 'index.html'))
		)
		.map((entry) => entry.name);
	assert.ok(pages.length >= 20, 'The page walk found the windows');
	const audited = WINDOWS.map((target) => target.id);
	assert.equal(new Set(audited).size, audited.length, 'A window is audited twice');
	for (const page of pages) {
		const exempt = Object.hasOwn(NOT_AUDITED_HERE, page);
		assert.ok(
			exempt !== audited.includes(page),
			page + (exempt ? ' is both exempt and audited' : ' is missing from the app windows audit')
		);
	}
	for (const id of audited) {
		assert.ok(pages.includes(id), 'Audited window without a page: ' + id);
		const target = WINDOWS.find((each) => each.id === id);
		assert.ok(
			MANIFEST.apps[id] ? !target.size : target.size,
			id +
				': the size comes from apps.manifest.json, or from the fixture when the page has no window'
		);
	}
}

/** Each fixture is well formed and posts to the bridge name its page's scripts use. */
function checkFixtures() {
	for (const target of WINDOWS) {
		assert.equal(typeof target.ready, 'string', target.id + ': ready selector');
		assert.ok(
			target.host || target.fill || target.seed,
			target.id + ': a fixture fills the window'
		);
		if (target.host) {
			const source = target.host.toString();
			assert.match(
				source,
				/^(async )?function\b/,
				target.id + ': host must be a function expression'
			);
		}
		const names = (target.states || []).map((state) => state.name);
		assert.equal(new Set(names).size, names.length, target.id + ': state names are unique');
		assert.ok(!names.includes('filled'), target.id + ': « filled » is the base state');
		const scripts = fs
			.readdirSync(path.join(UI, target.id), { recursive: true })
			.filter((name) => name.endsWith('.js'))
			.map((name) => fs.readFileSync(path.join(UI, target.id, name), 'utf8'))
			.join('\n');
		const used = [...scripts.matchAll(/makeHostBridge\('([^']+)'\)/g)].map((match) => match[1]);
		if (used.length)
			assert.ok(
				used.includes(target.bridge),
				target.id + ' posts to ' + used.join(', ') + ', not ' + target.bridge
			);
		else
			assert.ok(
				new RegExp('\\b' + target.bridge + '\\b').test(scripts),
				target.id + ': its scripts never name the bridge ' + target.bridge
			);
	}
}

/**
 * Every app window outside the Studio loads the reading preferences
 * (a11y_prefs.js) in its head, before its stylesheets, so a host's seeded
 * font, spacing or motion choice applies from the first paint.
 */
function checkReadingPreferences() {
	for (const target of WINDOWS) {
		if (target.id === 'layout_manager') continue;
		const html = fs.readFileSync(path.join(UI, target.id, 'index.html'), 'utf8');
		const head = html.slice(0, html.indexOf('</head>'));
		const script = head.indexOf('<script src="../a11y_prefs.js"></script>');
		assert.ok(script !== -1, target.id + ' does not load ../a11y_prefs.js in its head');
		const sheet = head.search(/<link rel="stylesheet"/);
		assert.ok(
			sheet === -1 || script < sheet,
			target.id + ' loads a11y_prefs.js after a stylesheet'
		);
	}
}

/**
 * Every app window links theme.css, so its one rule gives each control the
 * scan measures its 44 px: a window drawn with the browser's 20 px buttons
 * counted 391 kinds of small target before the rule.
 */
function checkTargetMinimum() {
	const theme = fs.readFileSync(path.join(UI, 'theme.css'), 'utf8');
	assert.deepEqual(targetSize.stylesheetTargetProblems(theme, '--theme-target-min'), []);
	const minimum = `${targetSize.MINIMUM_PX / targetSize.ROOT_FONT_PX}rem`;
	assert.ok(theme.includes(`--theme-target-min: ${minimum};`), `theme.css sets ${minimum}`);
	const bare = theme.replace(`--theme-target-min: ${minimum};`, '--theme-target-min: 1.5rem;');
	assert.notDeepEqual(
		targetSize.stylesheetTargetProblems(bare, '--theme-target-min'),
		[],
		'A smaller minimum is refused'
	);
}

/**
 * The zoom and reflow gate (app-windows-zoom.playwright.cjs): its three
 * modes keep WCAG's sizes, a window smaller than 1280 x 1024 at 400 % is
 * measured at 320 x 256 rather than below, the spacing mode applies the
 * 1.4.12 sheet, the ratchet refuses a new or higher row and its baseline
 * names audited windows, states, modes and checks only.
 */
function checkZoom() {
	assert.deepEqual(Object.keys(zoom.MODES), ['reflow-320', 'zoom-4x', 'spacing']);
	assert.equal(zoom.REFLOW_WIDTH, 320);
	assert.equal(zoom.REFLOW_HEIGHT, 256);
	assert.equal(zoom.ZOOM_FACTOR, 4);
	assert.deepEqual(zoom.zoomViewport({ width: 1280, height: 1024 }), { width: 320, height: 256 });
	assert.deepEqual(zoom.zoomViewport({ width: 2000, height: 1600 }), { width: 500, height: 400 });
	assert.deepEqual(zoom.zoomViewport({ width: 720, height: 155 }), { width: 320, height: 256 });
	assert.equal(zoom.MODES['zoom-4x'].deviceScaleFactor, 4);
	assert.deepEqual(zoom.MODES['reflow-320'].viewport({ width: 960, height: 660 }), {
		width: 320,
		height: 660
	});
	assert.equal(zoom.MODES.spacing.styleSheet, reading.TEXT_SPACING_CSS);
	assert.deepEqual(zoom.CHECKS, ['reflow', 'text-clipped', 'text-overlap']);
	for (const reason of Object.values(zoom.TWO_DIMENSIONAL))
		assert.ok(reason.length > 20, 'Two-dimensional exemption explained');
	const baseline = { 'error_dialog | filled | zoom-4x | text-clipped': 2 };
	assert.deepEqual(zoom.compareWithBaseline({ ...baseline }, baseline).regressions, []);
	assert.equal(
		zoom.compareWithBaseline({ 'error_dialog | filled | zoom-4x | text-clipped': 3 }, baseline)
			.regressions.length,
		1,
		'A higher count is a regression'
	);
	assert.equal(
		zoom.compareWithBaseline({ 'error_dialog | filled | spacing | reflow': 1 }, {}).regressions
			.length,
		1,
		'A new row is a regression'
	);
	assert.deepEqual(
		zoom.countsOf([
			{ window: 'a', state: 'filled', mode: 'spacing', check: 'reflow', elements: [] },
			{ window: 'a', state: 'filled', mode: 'spacing', check: 'text-clipped', elements: ['x'] }
		]),
		{ 'a | filled | spacing | text-clipped': 1 },
		'Rows without an element are left out'
	);
	// Every row names a real window, state, mode and check (readBaseline asserts).
	zoom.readBaseline();
	assert.throws(
		() => zoom.readBaseline(path.join(__dirname, 'fixtures', 'missing-zoom-baseline.json')),
		/ENOENT/,
		'A missing baseline is an error, not an empty one'
	);
}

/**
 * The dyslexia font pass (app-windows-reading.playwright.cjs): both
 * deliveries, no window exempt from the font without a reason, and a
 * baseline naming audited windows, states, deliveries and checks only.
 */
function checkReadingGate() {
	assert.deepEqual(readingGate.DELIVERIES, ['linked', 'inline']);
	assert.deepEqual(readingGate.LAYOUT_CHECKS, ['text-clipped', 'text-overlap']);
	for (const reason of Object.values(readingGate.FONT_EXEMPT))
		assert.ok(reason.length > 20, 'Font exemption explained');
	readingGate.readBaseline();
	assert.equal(
		readingGate.compareWithBaseline({ 'a | filled | linked | text-clipped': 1 }, {}).regressions
			.length,
		1,
		'A new clipped row in OpenDyslexic is a regression'
	);
}

/**
 * The accessibility scan counts the cognitive rules (lib/cognitive-checks.cjs)
 * of every state, the time limits on a clock it moves forward.
 */
function checkCognitiveWiring() {
	const source = fs.readFileSync(
		path.join(__dirname, 'browser', 'app-windows-accessibility.playwright.cjs'),
		'utf8'
	);
	for (const needle of [
		'cognitive.collectLabels',
		'cognitive.LABEL_RULE',
		'cognitive.observeDismissals',
		'cognitive.readDismissals',
		'cognitive.DISMISSAL_RULE',
		'page.clock.install()',
		'page.clock.fastForward('
	])
		assert.ok(source.includes(needle), 'The scan runs ' + needle);
	assert.equal(cognitive.LABEL_RULE, 'visible-label');
	assert.equal(cognitive.DISMISSAL_RULE, 'timed-dismissal');
}

checkComparison();
checkZoom();
checkReadingGate();
checkCognitiveWiring();
checkTargetMinimum();
checkReadingPreferences();
checkBaseline();
checkHtmlcsBaseline();
checkCoverage();
checkFixtures();
console.log('PASS app windows accessibility ratchet contract');
