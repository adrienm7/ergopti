// tools/test/browser/app-windows-accessibility.playwright.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Accessibility Ratchet
 * DESCRIPTION:
 * Opens every WebView window of Ergopti+ (the pages under
 * apps/ergoptia/src/common/ui/ that a driver shows in its own window, not
 * the Studio pages the site frames) in headless Chromium, from a loopback
 * server that serves static/ as the hosts' virtual hosts do. A fake host
 * answers the page's bridge messages and fills it with fixture data
 * (app-windows-fixtures.cjs), so the scan sees the window as a user does.
 * Each window, in each of its fixture states, is then:
 * 1. scanned by axe-core (WCAG 2.0, 2.1 and 2.2, levels A, AA and AAA) in the light
 *    and the dark colour schemes;
 * 2. walked with Tab to the end and back with Shift+Tab (WCAG 2.1.2 no
 *    keyboard trap, 2.4.3 focus order, 2.4.7 focus visible), every stop
 *    showing a focus indicator of its own;
 * 3. read as an outline (heading-landmarks.cjs): one h1, no skipped heading
 *    level, one main landmark, every other landmark named.
 * 4. searched for an unresolved locale key in any visible text or accessible
 *    name (lib/raw-locale-keys.cjs), which fails the run outright;
 * 5. checked for keyboard operability (lib/app-window-checks.cjs): no
 *    element a mouse can click or hover that the keyboard cannot reach, no
 *    control role without focus, arrow keys that move inside every tab list,
 *    list box, menu, grid, tree and radio group, and Escape that closes an
 *    open modal dialog;
 * 6. checked for text alternatives: every image, drawing and chart canvas
 *    named or hidden from assistive technology;
 * 7. measured for the 44 px pointer targets of WCAG 2.5.5 (lib/target-size.cjs),
 *    which axe's target-size rule (24 px, 2.5.8) does not check;
 * 8. scanned by HTML_CodeSniffer's WCAG2AAA standard (lib/htmlcs.cjs) in
 *    both schemes, right after axe in the same document: its errors are
 *    counted per window, scheme, state and code in a ratchet of their own
 *    (app-windows-htmlcs-baseline.json); its warnings and notices only go to
 *    the report. An error on an element a state hides (a hidden screen, a
 *    closed dialog) counts unless another state of the same window shows
 *    that element, so every hidden screen has a fixture state; SVG labels
 *    are measured on the pixels, not by the tool.
 * Every axe rule's node count and every window's walk problems are counted
 * and compared with the committed baseline beside this file: a new row or a
 * higher count fails, so the violations can only go down. The maintainer
 * asked for a totally accessible project on 2026-11-16 (TODO « Full
 * accessibility »).
 *
 * The page posts over the Windows bridge (window.chrome.webview) by default;
 * --bridge=webkit posts over window.webkit.messageHandlers instead, the
 * macOS and Linux hosts' bridge, and must give the same counts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
	collectFooterStatus,
	collectOutline,
	collectStuckStarts,
	outlineProblems
} = require('../lib/heading-landmarks.cjs');
const { walkProblems } = require('../lib/keyboard-walk.cjs');
const operability = require('../lib/keyboard-operability.cjs');
// The app windows' own checks: hover-only content, control roles without
// focus, arrow keys in composite widgets, Escape in modals, text alternatives.
const appChecks = require('../lib/app-window-checks.cjs');
const { catalogueShape, pageRawKeys } = require('../lib/raw-locale-keys.cjs');
const { WINDOWS } = require('./app-windows-fixtures.cjs');
// The loopback server and the fake native host every app window test shares.
const { APP_FOLDER, APP_SERVE_ROOT, serveStatic } = require('../lib/app-window-host.cjs');
const { fillWindow, statesOf } = require('../lib/app-window-visit.cjs');
// WCAG 2.2 level AAA is the target: the tags axe runs (A, AA and AAA).
const { WCAG_TAGS } = require('../lib/wcag-tags.cjs');
// The 44 px targets of WCAG 2.5.5, which axe does not measure.
const targetSize = require('../lib/target-size.cjs');
// HTML_CodeSniffer's WCAG2AAA errors, the second automated AAA scanner.
const htmlcs = require('../lib/htmlcs.cjs');
const { runScenarios } = require('../lib/browser-scenarios.cjs');
const cognitive = require('../lib/cognitive-checks.cjs');
const { assertInstantColours } = require('../lib/reduced-motion.cjs');
const { rel } = require('#paths');

// --root=dir serves another copy of static/ (an older commit's, to prove a fix
// by scanning the code it replaced); the fixtures and the baseline stay these.
const ROOT_FLAG = process.argv.find((arg) => arg.startsWith('--root='));
const STATIC_ROOT = ROOT_FLAG ? path.resolve(ROOT_FLAG.slice('--root='.length)) : APP_SERVE_ROOT;
const UI = `/${APP_FOLDER}/common/ui/`;
const MANIFEST = JSON.parse(
	fs.readFileSync(path.join(STATIC_ROOT, APP_FOLDER, 'common', 'ui', 'apps.manifest.json'))
);
const BASELINE_PATH = path.join(__dirname, 'app-windows-accessibility-baseline.json');
// The HTML_CodeSniffer ratchet: error messages per window, scheme, state and
// code, the rule written « htmlcs:<code> ».
const HTMLCS_BASELINE_PATH = path.join(__dirname, 'app-windows-htmlcs-baseline.json');
// What a raw locale key looks like on screen (the catalogue's keys and namespaces).
const RAW_KEY_SHAPE = catalogueShape();
const COLOR_SCHEMES = Object.freeze(['light', 'dark']);
const BRIDGES = Object.freeze(['windows', 'webkit']);
// The rule name under which a window's keyboard-walk problems are counted.
const WALK_RULE = 'keyboard-walk';
// The rule name under which a window's heading and landmark problems are counted.
const OUTLINE_RULE = 'heading-landmarks';
// The rule name under which a window's controls only a mouse can use are
// counted (lib/keyboard-operability.cjs): the ratchet refuses a new one.
const OPERABILITY_RULE = 'keyboard-operability';
// The rule names of the keyboard operability and text alternative checks.
const OPERABLE_RULE = 'keyboard-operable';
const IMAGES_RULE = 'text-alternatives';
// The virtual time the light scheme's pass runs on once a state is walked,
// so that a notice a timer hides within this delay is seen to go (WCAG
// 2.2.1, 2.2.3, 2.2.4) without the gate waiting for it.
const DISMISSAL_WINDOW_MS = 60000;

/**
 * Describes the focused element, or null when the focus is outside the
 * window's content. Also reads whether the element shows a focus indicator:
 * its outline, shadow, border, background or underline while focused,
 * compared with the same element blurred (the focus is put back at once, and
 * stays keyboard-visible). Each read waits two frames, then for the
 * element's and its wrapper's CSS transitions to end: a read before one ends
 * sees the start value (an outline 0 px wide). theme.css runs none under
 * reduced motion; an older --root tree does. Two frames alone do not
 * bound it in the light pass: page.clock fakes requestAnimationFrame there,
 * so its callbacks no longer wait for a painted frame, and a field whose
 * ring is a box-shadow transition read the same look focused and blurred.
 */
async function focusedStop() {
	const element = document.activeElement;
	if (!element || element === document.body || element === document.documentElement) return null;
	// A ring drawn on the wrapper (:focus-within, the action picker's search
	// bar) is the field's indicator too.
	const ring = element.parentElement;
	const settle = async () => {
		await new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
		const transitions = [element, ring]
			.filter(Boolean)
			.flatMap((node) => node.getAnimations())
			.filter((animation) => animation instanceof CSSTransition);
		// A transition the next focus change replaces is cancelled, and its
		// finished promise rejects: the look is read after its replacement.
		await Promise.all(transitions.map((animation) => animation.finished.catch(() => null)));
	};
	// The rank leaves out what assistive technology never meets: a drawing that adds
	// or drops a decoration when the focus moves does not send the reader back up.
	const all = Array.from(
		document.querySelectorAll('*:not([aria-hidden="true"], [aria-hidden="true"] *)')
	);
	const order = all.indexOf(element);
	const label = (
		element.getAttribute('aria-label') ||
		element.getAttribute('title') ||
		element.textContent ||
		element.getAttribute('placeholder') ||
		''
	)
		.replace(/\s+/g, ' ')
		.trim()
		.slice(0, 40);
	await settle();
	const rect = element.getBoundingClientRect();
	const style = getComputedStyle(element);
	const visible =
		rect.width > 0 &&
		rect.height > 0 &&
		style.visibility !== 'hidden' &&
		rect.right > 0 &&
		rect.bottom > 0 &&
		rect.left < innerWidth &&
		rect.top < innerHeight;
	// An SVG control (a keyviz key) draws its ring as the stroke of the shapes
	// it holds: their stroke is part of its look.
	const svgRing = (node) =>
		node instanceof SVGElement
			? Array.from(node.children, (child) => {
					const css = getComputedStyle(child);
					return css.stroke + css.strokeWidth;
				}).join(',')
			: '';
	const look = (css, node = element) =>
		[
			css.outlineStyle === 'none' || parseFloat(css.outlineWidth) === 0
				? 'none'
				: css.outlineStyle + css.outlineWidth + css.outlineColor,
			css.boxShadow,
			css.borderColor,
			css.backgroundColor,
			css.textDecorationLine,
			svgRing(node)
		].join('|');
	const around = () => (ring ? '#' + look(getComputedStyle(ring), ring) : '');
	// A focus that scrolls its element into view can paint its ring a few
	// frames late (a scrolling table box): the focused look is read until it
	// shows a ring, for at most ten frames.
	let focused = look(style) + around();
	for (let frame = 0; frame < 10 && focused.startsWith('none|none|'); frame++) {
		await settle();
		focused = look(getComputedStyle(element)) + around();
	}
	// A date or time field takes one Tab per segment while it stays the active
	// element: blurring it would send the focus back to its first segment and
	// loop the walk, so its indicator is read from its focused look alone.
	const segmented = /^(date|time|datetime-local|month|week)$/.test(element.type || '');
	let indicated = !focused.startsWith('none|none|');
	if (!segmented) {
		element.blur();
		await settle();
		indicated = focused !== look(getComputedStyle(element)) + around();
		element.focus();
		await settle();
	}
	const name = `${element.tagName.toLowerCase()}${element.id ? '#' + element.id : ''}`;
	return {
		id: `${name}@${order} «${label}»`,
		key: `${name} «${label}»`,
		order,
		visible,
		tabindex: element.tabIndex,
		indicated
	};
}

/**
 * Presses one key until the focus leaves the window's content.
 * @returns {Promise<{stops: object[], left: boolean}>}
 */
async function walk(page, key) {
	// The walk starts from the matching end of the document whatever a state
	// clicked: a focused element removed at once leaves the browser's
	// sequential focus starting point where it stood.
	await page.evaluate((atEnd) => {
		const mark = document.createElement('span');
		mark.tabIndex = -1;
		if (atEnd) document.body.append(mark);
		else document.body.prepend(mark);
		mark.focus();
		mark.remove();
	}, key !== 'Tab');
	const stops = [];
	const seen = new Set();
	// Every stop is an element: a walk that neither leaves nor meets a stop
	// twice ends within the document's elements, so their count bounds it.
	const elements = () => page.evaluate(() => document.getElementsByTagName('*').length);
	for (let step = 0; step <= (await elements()); step++) {
		await page.keyboard.press(key);
		const stop = await page.evaluate(focusedStop);
		if (stop === null) {
			if (stops.length > 0) return { stops, left: true };
			continue;
		}
		// The next segment of the same date field is the same stop.
		if (stops.length && stops[stops.length - 1].id === stop.id) continue;
		stops.push(stop);
		// A stop met twice before the focus left: the focus is held.
		if (seen.has(stop.id)) break;
		seen.add(stop.id);
	}
	return { stops, left: false };
}

/**
 * Walks the window both ways; the problems of the walk and every stop
 * without a focus indicator of its own.
 */
async function walkWindow(page) {
	const forward = await walk(page, 'Tab');
	const backward = await walk(page, 'Shift+Tab');
	const problems = walkProblems({
		forward: forward.stops,
		forwardLeft: forward.left,
		backward: backward.stops,
		backwardLeft: backward.left
	});
	const unmarked = new Set();
	for (const stop of forward.stops)
		if (!stop.indicated && !unmarked.has(stop.key)) {
			unmarked.add(stop.key);
			problems.push(stop.id + ' shows no focus indicator');
		}
	return { problems, stops: forward.stops.length };
}

/** Runs axe on the window and returns its violations as counted rows. */
async function scanPage(page, axeSource) {
	await page.evaluate(axeSource);
	return page.evaluate(async (tags) => {
		const result = await window.axe.run(document, {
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
	}, WCAG_TAGS);
}

/**
 * Opens one window with its fake host in one colour scheme, fills it, and
 * returns the page with the errors seen so far.
 */
async function openWindow(browser, origin, target, scheme, family) {
	// A pane with no window of its own (the release notes inside the Windows
	// update prompt) states its size in the fixture.
	const app = target.size || MANIFEST.apps[target.id];
	assert.ok(app, 'Unknown app window: ' + target.id);
	const context = await browser.newContext({
		viewport: { width: app.width, height: app.height },
		colorScheme: scheme,
		reducedMotion: 'reduce'
	});
	context.setDefaultTimeout(30000);
	const page = await context.newPage();
	const errors = [];
	// The addresses the fixture of this window answers itself; every other one is refused.
	const served = target.served || {};
	page.on('pageerror', (error) => errors.push('page error: ' + error.message));
	page.on('request', (request) => {
		const url = request.url();
		if (Object.hasOwn(served, url)) return;
		if (!url.startsWith(origin + '/') && !url.startsWith('blob:') && !url.startsWith('data:'))
			errors.push('unexpected request: ' + url);
	});
	page.on('dialog', (dialog) => {
		errors.push('native dialog: ' + dialog.message());
		dialog.dismiss().catch(() => {});
	});
	await context.route(
		(url) => !url.href.startsWith(origin + '/'),
		(route) => {
			const url = route.request().url();
			return Object.hasOwn(served, url) ? route.fulfill(served[url]) : route.abort();
		}
	);
	// Records every pointer and key listener, so the operability check sees
	// what only a mouse could use (lib/keyboard-operability.cjs).
	await page.addInitScript(operability.instrumentListeners, {
		pointer: operability.POINTER_EVENTS,
		keys: operability.KEY_EVENTS
	});
	await page.addInitScript(appChecks.recordListeners);
	// The light scheme's pass runs the page's timers on a clock it can move
	// forward, and records each notice a timer hides (lib/cognitive-checks.cjs).
	if (scheme === 'light') await page.clock.install();
	await page.addInitScript(cognitive.observeDismissals, {
		selector: cognitive.NOTICE_SELECTOR,
		minTimedMs: cognitive.MIN_TIMED_MS
	});
	const address = origin + UI + target.id + '/index.html';
	await fillWindow(page, address, target, { locale: 'fr', family });
	return { context, page, errors };
}

/**
 * Scans one window in one state and one scheme, on a page of its own.
 * @returns {Promise<{findings: object[], scan: object, others: object[]}>}
 */
async function auditState(browser, origin, { target, state, scheme }, family, sources) {
	const findings = [];
	const htmlcsOthers = [];
	let scan;
	const { context, page, errors } = await openWindow(browser, origin, target, scheme, family);
	try {
		if (state.enter) await state.enter(page);
		for (const violation of await scanPage(page, sources.axe))
			findings.push({ window: target.id, scheme, state: state.name, ...violation });
		// Contrast depends on the scheme: both schemes, like axe.
		const where = { window: target.id, scheme, state: state.name };
		const sniffed = await htmlcs.scanHtmlcs(page, sources.htmlcs);
		// A hidden element is settled across the window's states (below).
		scan = {
			group: target.id + ' | ' + scheme,
			where,
			errors: sniffed.errors,
			rendered: sniffed.rendered
		};
		for (const other of sniffed.others) htmlcsOthers.push({ ...where, ...other });
		// The walk and the texts do not depend on the colours: once per state.
		if (scheme === 'light') {
			// An unresolved locale key read as a name is no name at all: a
			// window that shows one fails outright, outside the ratchet.
			assert.deepEqual(
				await page.evaluate(pageRawKeys, RAW_KEY_SHAPE),
				[],
				`${target.id} (${state.name}) shows raw locale keys`
			);
			// Read as drawn: the walk below fills the live regions of the controls it reaches.
			const outline = outlineProblems({
				...(await page.evaluate(collectOutline)),
				footerStatus: await page.evaluate(collectFooterStatus),
				stuckStarts: await page.evaluate(collectStuckStarts)
			});
			// Anything a mouse can use, the keyboard must use too.
			const rows = await page.evaluate(operability.collectOperability, {
				pointer: operability.POINTER_EVENTS,
				keys: operability.KEY_EVENTS,
				roles: operability.INTERACTIVE_ROLES
			});
			const mouseOnly = operability.operabilityProblems(rows);
			if (mouseOnly.length)
				findings.push({
					window: target.id,
					scheme,
					state: state.name,
					rule: OPERABILITY_RULE,
					impact: 'serious',
					help: 'Controls only a mouse can use',
					nodes: mouseOnly.length,
					targets: mouseOnly
				});
			const { problems, stops } = await walkWindow(page);
			if (problems.length)
				findings.push({
					window: target.id,
					scheme,
					state: state.name,
					rule: WALK_RULE,
					impact: 'serious',
					help: 'Tab and Shift+Tab walk',
					nodes: problems.length,
					targets: problems
				});
			assert.ok(stops >= 1, target.id + ' (' + state.name + ') offers no keyboard stop');
			if (outline.length)
				findings.push({
					window: target.id,
					scheme,
					state: state.name,
					rule: OUTLINE_RULE,
					impact: 'moderate',
					help: 'Heading order and landmarks',
					nodes: outline.length,
					targets: outline
				});
			const images = await page.evaluate(appChecks.imageProblems);
			if (images.length)
				findings.push({
					window: target.id,
					scheme,
					state: state.name,
					rule: IMAGES_RULE,
					impact: 'serious',
					help: 'Images, drawings and charts have a text alternative',
					nodes: images.length,
					targets: images
				});
			const small = await page.evaluate(targetSize.targetSizeProblems, targetSize.MINIMUM_PX);
			if (small.length)
				findings.push({
					window: target.id,
					scheme,
					state: state.name,
					rule: targetSize.TARGET_SIZE_RULE,
					impact: 'minor',
					help: 'Pointer targets of at least 44 by 44 px (WCAG 2.5.5)',
					nodes: small.length,
					targets: small
				});
			// The arrow keys and Escape change the state: they come last.
			const operable = [
				...(await page.evaluate(appChecks.operabilityProblems)),
				...(await appChecks.arrowProblems(page)),
				...(await appChecks.escapeProblems(page))
			];
			if (operable.length)
				findings.push({
					window: target.id,
					scheme,
					state: state.name,
					rule: OPERABLE_RULE,
					impact: 'serious',
					help: 'Everything a mouse can do, the keyboard can do',
					nodes: operable.length,
					targets: operable
				});
			// Every control shows a label its name holds (WCAG 3.3.2, 2.5.3).
			const unlabelled = cognitive.labelProblems(
				await page.evaluate(cognitive.collectLabels, cognitive.CONTROL_SELECTOR)
			);
			if (unlabelled.length)
				findings.push({
					window: target.id,
					scheme,
					state: state.name,
					rule: cognitive.LABEL_RULE,
					impact: 'serious',
					help: 'Visible labels held by the accessible name (WCAG 3.3.2, 2.5.3)',
					nodes: unlabelled.length,
					targets: unlabelled
				});
			// Last, as it moves time on: a notice a timer hides within a
			// minute of the state, or a refresh.
			await page.clock.fastForward(DISMISSAL_WINDOW_MS);
			const timed = cognitive.dismissalProblems(await page.evaluate(cognitive.readDismissals));
			if (timed.length)
				findings.push({
					window: target.id,
					scheme,
					state: state.name,
					rule: cognitive.DISMISSAL_RULE,
					impact: 'serious',
					help: 'No refresh and no notice hidden by a timer (WCAG 2.2.1, 2.2.4)',
					nodes: timed.length,
					targets: timed
				});
			console.log(`  ${target.id} (${state.name}): ${stops} stops`);
		}
		assert.deepEqual(errors, [], target.id + ' (' + state.name + ', ' + scheme + ')');
	} finally {
		await context.close();
	}
	return { findings, scan, others: htmlcsOthers };
}

/**
 * Scans and walks every window in every state and scheme.
 * @returns {Promise<{findings: object[], htmlcs: object[], htmlcsOthers: object[]}>}
 *   Rows {window, scheme, state, rule, nodes}: the axe and own checks' rows,
 *   the HTML_CodeSniffer error rows, and its warnings and notices (reported,
 *   not counted).
 */
async function auditWindows(chromium, windows, family, port) {
	const sources = {
		axe: fs.readFileSync(require.resolve('axe-core/axe.min.js'), 'utf8'),
		htmlcs: htmlcs.htmlcsSource()
	};
	const units = windows.flatMap((target) =>
		statesOf(target).flatMap((state) => COLOR_SCHEMES.map((scheme) => ({ target, state, scheme })))
	);
	// Kept by place: the rows come out in the order of the windows whatever
	// browser ends first.
	const audited = new Array(units.length);
	const server = await serveStatic(STATIC_ROOT, port);
	const origin = `http://127.0.0.1:${server.address().port}`;
	try {
		await runScenarios(
			units.map((unit, at) =>
				Object.defineProperty(
					async (browser) => {
						audited[at] = await auditState(browser, origin, unit, family, sources);
					},
					'name',
					{ value: `${unit.target.id} (${unit.state.name}, ${unit.scheme})` }
				)
			),
			{ launch: () => chromium.launch(), origin }
		);
	} finally {
		await new Promise((resolve) => server.close(resolve));
	}
	const findings = audited.flatMap((unit) => unit.findings);
	const htmlcsScans = audited.map((unit) => unit.scan);
	const htmlcsOthers = audited.flatMap((unit) => unit.others);
	// An error on an element a state hides counts unless another state of the
	// window renders it: that state judges it (lib/htmlcs.cjs).
	const settled = htmlcs.settleUnrendered(htmlcsScans);
	const htmlcsFindings = htmlcsScans.flatMap((scan, index) =>
		settled[index].map((error) => ({ ...scan.where, ...error, elements: undefined }))
	);
	return { findings, htmlcs: htmlcsFindings, htmlcsOthers };
}

/**
 * The cognitive collectors (lib/cognitive-checks.cjs) see what they count,
 * on a small page: a field named by its placeholder alone and a field whose
 * name drops its visible label fail, a labelled field passes; a notice a
 * 1.5 s timer hides is recorded once the clock moves on, one the reader's
 * key hides is not, and a meta refresh is read.
 * @param {object} browser - A launched Playwright browser.
 */
async function cognitiveSelfCheck(browser) {
	const page = await browser.newPage();
	try {
		await page.clock.install();
		await page.addInitScript(cognitive.observeDismissals, {
			selector: cognitive.NOTICE_SELECTOR,
			minTimedMs: cognitive.MIN_TIMED_MS
		});
		await page.goto('about:blank');
		await page.setContent(`<html lang="en"><head><title>Check</title>
			<meta http-equiv="refresh" content="300"></head><body><main><h1>Check</h1>
			<label for="good">Name</label><input id="good">
			<input id="placeholder" placeholder="Search">
			<label for="dropped">First name</label><input id="dropped" aria-label="Field 1">
			<p id="timed" role="status">Saved</p><p id="kept" role="alert">Error</p></main></body></html>`);
		await page.evaluate(() => {
			setTimeout(() => (document.getElementById('timed').hidden = true), 1500);
			document.addEventListener('keydown', () => (document.getElementById('kept').hidden = true));
		});
		const labels = cognitive.labelProblems(
			await page.evaluate(cognitive.collectLabels, cognitive.CONTROL_SELECTOR)
		);
		assert.equal(labels.length, 2, 'Two unlabelled fields: ' + labels.join('; '));
		assert.ok(labels.some((line) => line.includes('input#placeholder')));
		assert.ok(labels.some((line) => line.includes('input#dropped')));
		await page.keyboard.press('Escape');
		await page.clock.fastForward(DISMISSAL_WINDOW_MS);
		const timed = cognitive.dismissalProblems(await page.evaluate(cognitive.readDismissals));
		assert.equal(timed.length, 2, 'The timed notice and the refresh: ' + timed.join('; '));
		assert.ok(timed.some((line) => line.includes('#timed') && line.includes('1500 ms')));
		assert.ok(timed.some((line) => line.startsWith('meta refresh')));
	} finally {
		await page.close();
	}
}

/**
 * Proves, on a small page, that the operability and text alternative checks
 * see each failure they count, so a window counted at zero was really read.
 */
/**
 * HTML_CodeSniffer's contrast and rendering (lib/htmlcs.cjs): a color-mix()
 * text and a translucent text are measured, black text on a translucent wash
 * passes once composited, text on a translucent layer over a gradient is
 * measured on its pixels (black over a darkening gradient fails, over a light
 * one passes, and a pale link inside it is read on its own glyphs), glyphs
 * painted by a background-clip: text gradient are read in its colours, an SVG label is measured on the pixels it covers
 * (a failing one counts, a passing one and a large one at 4.5:1 do not, a
 * label over a gradient is read where it is drawn, one under an inert
 * subtree or clipped away by an overflow is not read), and an empty heading in
 * a hidden section counts until a scan of the same group renders it.
 * @param {object} browser - A launched Playwright browser.
 * @returns {Promise<void>}
 */
async function htmlcsSelfCheck(browser) {
	const page = await browser.newPage();
	await page.setContent(`<html lang="en"><head><title>Contrast</title></head>
		<body style="background: #fff"><main><h1>Contrast</h1>
		<p id="mixed" style="color: color-mix(in srgb, #777 50%, #888)">Mixed grey</p>
		<p id="faint" style="color: rgba(0, 0, 0, 0.3)">Faint text</p>
		<p id="wash" style="color: #000; background: rgba(255, 0, 0, 0.1)">On a wash</p>
		<div style="background: linear-gradient(90deg, #fff, #000); width: 220px"><p id="dusk" style="color: #000; background: rgba(255, 255, 255, 0.2); margin: 0; padding: 4px">Over a darkening gradient</p></div>
		<div style="background: linear-gradient(90deg, #fff, #eee)"><p id="day" style="color: #000; background: rgba(255, 255, 255, 0.2); margin: 0; padding: 4px">Over a light gradient <a href="#x" style="color: #777">pale link</a></p></div>
		<p style="margin: 0; width: max-content; background: linear-gradient(90deg, #000, #333); -webkit-background-clip: text; background-clip: text; color: transparent">Dark gradient glyphs</p>
		<p style="margin: 0; width: max-content; background: linear-gradient(90deg, #888, #ddd); -webkit-background-clip: text; background-clip: text; color: transparent">Pale gradient glyphs</p>
		<div style="background: #123"><p style="margin: 0; width: max-content; background: linear-gradient(90deg, #fff, #eee); -webkit-background-clip: text; background-clip: text; color: #fff">White over its own clipped gradient</p></div>
		<div style="background: #123"><p style="margin: 0; width: max-content; background: linear-gradient(90deg, #fff, #eee); -webkit-background-clip: text; background-clip: text; color: transparent">Light outer <span style="background: linear-gradient(90deg, #fff, #ddd); -webkit-background-clip: text; background-clip: text">light inner</span></p></div>
		<div style="background: linear-gradient(90deg, #123, #134)"><p style="margin: 0; -webkit-text-fill-color: transparent; text-shadow: 0 0 0 #fff, 0 0 12px #39f">Shadow-drawn glyphs</p></div>
		<div style="position: relative; background: linear-gradient(90deg, #123, #134)"><p style="margin: 0; color: #fff">Partly covered white line</p><div style="position: absolute; left: 60px; top: 0; width: 50px; height: 100%; background: rgba(255, 255, 255, 0.8)"></div></div>
		<p style="margin: 0; background: linear-gradient(90deg, #fff, #eee)">🌱</p>
		<div style="background: linear-gradient(90deg, #fff, #eee)"><label>Pick <select style="color: #000; background: transparent"><option>One</option><option>Two</option></select></label></div>
		<svg role="img" aria-label="Keys" width="320" height="60" style="display: block">
			<defs><linearGradient id="fade"><stop offset="0" stop-color="#000"/><stop offset="1" stop-color="#fff"/></linearGradient></defs>
			<rect width="320" height="60" fill="#fff"/>
			<rect x="100" width="60" height="60" fill="#222"/>
			<rect x="200" width="120" height="60" fill="url(#fade)"/>
			<text id="weak" x="4" y="30" font-size="16" fill="#ccc">Weak</text>
			<text id="strong" x="30" y="30" font-size="16" fill="#000">Strong</text>
			<text id="dark-weak" x="105" y="30" font-size="16" fill="#555">Dim</text>
			<text id="dark-strong" x="130" y="30" font-size="16" fill="#fff">Lit</text>
			<text id="large-ok" x="4" y="56" font-size="26" fill="#767676">Big</text>
			<text id="faded" x="282" y="30" font-size="16" fill="#fff">Over</text>
		</svg>
		<div inert><svg width="80" height="30" style="display: block"><text x="2" y="20" font-size="16" fill="#ccc">Behind</text></svg></div>
		<div style="height: 10px; overflow: hidden"><div style="height: 40px"></div><svg width="80" height="30" style="display: block"><rect width="80" height="30" fill="#000"/><text x="2" y="20" font-size="16" fill="#ccc">Clipped</text></svg></div>
		<section hidden><h2 id="later"></h2></section></main></body></html>`);
	const { errors, others, rendered } = await htmlcs.scanHtmlcs(page, htmlcs.htmlcsSource());
	const targetsOf = (rule) => errors.find((row) => row.rule === rule)?.targets ?? [];
	const measured = htmlcs.HTMLCS_RULE_PREFIX + 'WCAG2AAA.Principle1.Guideline1_4.1_4_6.G17.Fail';
	assert.deepEqual(
		targetsOf(measured),
		['p#mixed', 'p#faint'],
		'A color-mix() and a translucent text are measured; black on a wash passes'
	);
	const washes = targetsOf(measured + htmlcs.PIXELS_SUFFIX);
	assert.ok(
		washes.some((line) => line.startsWith('«Over a darkening gradient»')),
		'Black text on a translucent layer over a darkening gradient fails on its pixels'
	);
	assert.ok(
		washes.some((line) => line.startsWith('«pale link»')),
		'A grey link inside a passing paragraph is measured on its own glyphs'
	);
	assert.ok(
		!washes.some((line) => line.startsWith('«Over a light gradient»')),
		'Black text over a light gradient passes, its link not counted against it'
	);
	assert.ok(
		washes.some((line) => line.startsWith('«Pale gradient glyphs»')),
		'Pale glyphs painted by a background-clip: text gradient fail on their pixels'
	);
	assert.ok(
		!washes.some((line) => line.startsWith('«Dark gradient glyphs»')),
		'Dark glyphs painted by a gradient pass'
	);
	assert.ok(
		!washes.some((line) => line.startsWith('«White over its own clipped gradient»')),
		'White glyphs over a gradient clipped under them are read against what lies behind'
	);
	assert.ok(
		!washes.some((line) => /^«Light (outer|inner)»/.test(line)),
		'Gradient glyphs inside gradient text are read against what lies behind both'
	);
	assert.ok(
		!washes.some((line) => line.startsWith('«Shadow-drawn glyphs»')),
		'Glyphs drawn by a sharp white text-shadow over a transparent fill read white, their glow aside'
	);
	assert.ok(
		!washes.some((line) => line.startsWith('«Partly covered white line»')),
		'Glyphs a box covers are not compared with that box'
	);
	const pixels = targetsOf(measured + htmlcs.SVG_PIXELS_SUFFIX);
	assert.ok(
		pixels.some((line) => line.startsWith('«Weak»')),
		'A pale label on white fails'
	);
	assert.ok(
		pixels.some((line) => line.startsWith('«Dim»')),
		'A grey label on a dark key fails'
	);
	assert.ok(
		pixels.some((line) => line.startsWith('«Over»')),
		'A white label over a gradient fails where it turns light'
	);
	assert.ok(
		!pixels.some((line) => /«(Strong|Lit|Big)»/.test(line)),
		'Black on white, white on a dark key and a large 4.5:1 label pass'
	);
	assert.ok(
		!pixels.some((line) => line.startsWith('«Behind»')),
		'A label in an inert subtree (the page behind a modal dialog) is an inactive component'
	);
	assert.ok(
		!pixels.some((line) => line.startsWith('«Clipped»')),
		'A label an overflow clips away is not read against the page that shows through'
	);
	assert.deepEqual(
		errors.filter((row) => row.rule.endsWith(htmlcs.UNMEASURED_SUFFIX)),
		[],
		'No SVG label, no layer over a gradient, no emoji (a picture) and no option of a closed list is left unmeasured'
	);
	// The empty heading is hidden here: it counts, and a scan that renders it settles it.
	const hiddenRow = errors.find(
		(row) => row.rule.endsWith(htmlcs.UNRENDERED_SUFFIX) && row.targets.includes('h2#later')
	);
	assert.ok(hiddenRow, 'An empty heading in a hidden section is counted as unrendered');
	assert.ok(
		!others.some((row) => row.targets.includes('h2#later')),
		'It is no longer left out of the count'
	);
	const alone = htmlcs.settleUnrendered([{ group: 'w | light', errors, rendered }])[0];
	assert.ok(
		alone.some((row) => row.rule === hiddenRow.rule),
		'Nothing settles it while no state renders it'
	);
	await page.evaluate(() => {
		document.querySelector('section').hidden = false;
		document.getElementById('later').textContent = 'Later';
	});
	const shown = await htmlcs.scanHtmlcs(page, htmlcs.htmlcsSource());
	const settled = htmlcs.settleUnrendered([
		{ group: 'w | light', errors, rendered },
		{ group: 'w | light', errors: shown.errors, rendered: shown.rendered },
		{ group: 'w | dark', errors, rendered }
	]);
	assert.ok(
		!settled[0].some((row) => row.rule === hiddenRow.rule),
		'A state that renders the heading settles the hidden state'
	);
	assert.ok(
		settled[2].some((row) => row.rule === hiddenRow.rule),
		'The other colour scheme does not settle it'
	);
	await page.close();
}

async function selfCheck(chromium) {
	const browser = await chromium.launch();
	try {
		await cognitiveSelfCheck(browser);
		// A scan right after a view change must meet the colours of that view.
		await assertInstantColours(browser, rel('ergoptia.shared', 'ui', 'theme.css'));
		const page = await browser.newPage();
		await page.addInitScript(appChecks.recordListeners);
		// The init script runs from the next navigation on.
		await page.goto('about:blank');
		await page.setContent(`<main><h1>Check</h1>
			<div id="mouse">Click me</div>
			<span id="hover">Hover me</span>
			<svg role="group" aria-label="Keys"><rect id="inline" width="1" height="1" onmouseenter="void 0"></rect><rect id="inline-focus" width="1" height="1" tabindex="0" aria-label="A" onmouseenter="void 0" onfocus="void 0"></rect><rect width="1" height="1" tabindex="-1" onfocus="void 0"></rect></svg>
			<div id="fake" role="button">Fake</div>
			<div role="tablist" id="tabs"><button role="tab" id="t1">One</button><button role="tab" id="t2" tabindex="-1">Two</button></div>
			<ul><li><button id="delegated">Inside</button></li></ul>
			<button id="real">Real</button>
			<img src="data:," id="noalt"><svg id="bare" viewBox="0 0 1 1"></svg><svg aria-hidden="true"></svg>
			<svg id="hovered" role="img" aria-label="Days"><rect width="1" height="1"><title>Monday — 3</title></rect></svg>
			<svg id="listed" role="img" aria-label="Days" data-keyboard-equivalent="#days"><rect width="1" height="1"><title>Monday — 3</title></rect></svg>
			<details><summary id="days">Chart values</summary><ul><li>Monday — 3</li></ul></details>
			<canvas id="chart" width="4" height="4"></canvas>
			<section role="dialog" aria-modal="true" aria-label="Hidden" hidden><button>Hidden</button></section>
			<section id="shown" role="dialog" aria-modal="true" aria-label="Shown" hidden><button>Close</button></section>
			<dialog id="sticky"><button>Stay</button></dialog></main>`);
		await page.evaluate(() => {
			document.getElementById('mouse').addEventListener('click', () => {});
			document.getElementById('hover').addEventListener('mouseenter', () => {});
			document.querySelector('ul').addEventListener('click', () => {});
			document.getElementById('real').onclick = () => {};
		});
		const problems = (await page.evaluate(appChecks.operabilityProblems)).join('\n');
		assert.match(
			problems,
			/mouse only \(click\): div#mouse/,
			'A clickable div the keyboard cannot reach'
		);
		assert.match(problems, /mouse only \(hover\): span#hover/, 'Content shown on hover only');
		assert.match(
			problems,
			/mouse only \(hover\): rect#inline /,
			'A hover handler written in the markup, on an SVG shape'
		);
		assert.doesNotMatch(
			problems,
			/rect#inline-focus/,
			'A focusable shape with a focus handler passes'
		);
		assert.match(problems, /role button without focus: div#fake/, 'A control role without focus');
		assert.doesNotMatch(
			problems,
			/\bul\b|button#real/,
			'A delegated list and a native button pass'
		);
		assert.deepEqual(
			await appChecks.arrowProblems(page),
			['ArrowRight does not move inside the tablist op-0'],
			'A tab list whose arrows do nothing'
		);
		await page.evaluate(() => {
			const second = document.getElementById('t2');
			document.getElementById('tabs').addEventListener('keydown', (event) => {
				if (event.key === 'ArrowRight') second.focus();
			});
		});
		assert.deepEqual(await appChecks.arrowProblems(page), [], 'Arrows that move pass');
		const images = await page.evaluate(appChecks.imageProblems);
		assert.deepEqual(
			images,
			[
				'svg has a focusable mark without a name',
				'img#noalt has no alt',
				'svg#bare is neither aria-hidden nor a named image',
				'svg#hovered has values in hover titles only',
				'canvas#chart is neither aria-hidden nor a named image'
			],
			'Images without a text alternative or with values on hover only, an unnamed mark of a drawing, a hidden svg and a listed drawing passing'
		);
		await page.evaluate(() => {
			const dialog = document.getElementById('sticky');
			dialog.addEventListener('cancel', (event) => event.preventDefault());
			dialog.showModal();
		});
		assert.deepEqual(
			await appChecks.escapeProblems(page),
			['Escape does not close the modal dialog#sticky'],
			'A modal dialog that Escape leaves open'
		);
		await page.evaluate(() => {
			const dialog = document.getElementById('sticky');
			dialog.close();
			const fresh = dialog.cloneNode(true);
			dialog.replaceWith(fresh);
			fresh.showModal();
		});
		assert.deepEqual(await appChecks.escapeProblems(page), [], 'Escape that closes passes');
		// A window keeps every dialog in its markup: the check presses Escape in
		// the one shown, after a walk that left the focus on the body.
		await page.evaluate(() => {
			document.getElementById('sticky').close();
			const shown = document.getElementById('shown');
			shown.hidden = false;
			shown.addEventListener('keydown', (event) => {
				if (event.key === 'Escape') shown.hidden = true;
			});
			document.activeElement.blur();
		});
		assert.deepEqual(
			await appChecks.escapeProblems(page),
			[],
			'Escape pressed in the shown dialog, not in the first hidden one'
		);
		// A decoration that goes when the focus moves on is no way back up the page.
		const redrawn = await browser.newPage();
		await redrawn.setContent(`<main><svg aria-hidden="true"><g><rect/><rect/><rect/></g></svg>
			<button style="width: 44px; height: 44px">A</button>
			<button style="width: 44px; height: 44px" onfocus="document.querySelector('g')?.remove()">B</button></main>`);
		const { problems: moved } = await walkWindow(redrawn);
		assert.doesNotMatch(moved.join('\n'), /goes back up/, 'A redrawn decoration');
		// The shared judgement (lib/keyboard-operability.cjs) reads a combobox's
		// options and a rich editor as the keyboard reaches them, and still
		// refuses a list box nothing drives and an editor taken out of Tab.
		const shared = await browser.newPage();
		await shared.addInitScript(operability.instrumentListeners, {
			pointer: operability.POINTER_EVENTS,
			keys: operability.KEY_EVENTS
		});
		await shared.goto('about:blank');
		await shared.setContent(`<main><h1>Shared</h1>
			<input id="field" role="combobox" aria-controls="driven" aria-activedescendant="o1" aria-expanded="true">
			<ul role="listbox" id="driven" aria-label="Driven"><li role="option" id="o1">One</li></ul>
			<ul role="listbox" id="loose" aria-label="Loose"><li role="option" id="o2">Two</li></ul>
			<div id="editor" contenteditable="true" role="textbox" aria-label="Editor">x</div>
			<div id="pulled" contenteditable="true" role="textbox" aria-label="Pulled" tabindex="-1">y</div></main>`);
		await shared.evaluate(() => {
			for (const id of ['o1', 'o2', 'editor', 'pulled'])
				document.getElementById(id).addEventListener('click', () => {});
			document.getElementById('field').addEventListener('keydown', () => {});
		});
		const judged = operability
			.operabilityProblems(
				await shared.evaluate(operability.collectOperability, {
					pointer: operability.POINTER_EVENTS,
					keys: operability.KEY_EVENTS,
					roles: operability.INTERACTIVE_ROLES
				})
			)
			.join('\n');
		assert.doesNotMatch(judged, /#o1|#editor/, 'A driven option and a rich editor pass');
		assert.match(judged, /li#o2/, 'An option no field drives fails');
		assert.match(judged, /div#pulled/, 'An editor out of the Tab order fails');
		// The 44 px targets of WCAG 2.5.5: a small button fails, a large one, a
		// link inside a sentence, a small box with its label and a hidden button
		// pass.
		const sized = await browser.newPage();
		await sized.setContent(`<main><h1>Sizes</h1>
			<button id="small" style="width: 30px; height: 30px">S</button>
			<button id="large" style="width: 48px; height: 44px">L</button>
			<p>Read <a href="#x" id="inline">the notes</a> before you start.</p>
			<label style="display: inline-block; padding: 12px 20px"><input type="checkbox" id="boxed"> A long enough label</label>
			<button id="away" hidden>H</button>
			<button class="row" style="width: 20px; height: 20px">1</button>
			<button class="row" style="width: 20px; height: 20px">2</button></main>`);
		assert.deepEqual(
			await sized.evaluate(targetSize.targetSizeProblems, targetSize.MINIMUM_PX),
			['button#small «S» 30×30', 'button «1» 20×20 (and 1 more alike)'],
			'Only the small buttons are below 44 px, the alike ones counted once'
		);
		// Stacked dialogs: Escape closes the confirmation over a form, and the
		// form that then shows is another dialog, not one Escape left open.
		const stacked = await browser.newPage();
		await stacked.setContent(`<main><h1>Stacked</h1>
			<div id="form"><section class="modal" role="dialog" aria-modal="true" aria-label="Form" inert><button>Form</button></section></div>
			<div id="ask"><section class="modal" role="alertdialog" aria-modal="true" aria-label="Ask"><button id="ok">Ok</button></section></div></main>
			<script>document.getElementById('ask').addEventListener('keydown', (event) => {
				if (event.key !== 'Escape') return;
				document.getElementById('ask').hidden = true;
				document.querySelector('#form section').inert = false;
			});</script>`);
		assert.deepEqual(
			await appChecks.escapeProblems(stacked),
			[],
			'Escape that closes the dialog on top of another is no failure'
		);
		await htmlcsSelfCheck(browser);
	} finally {
		await browser.close();
	}
}

/**
 * Key of one counted row.
 * @param {{window: string, scheme: string, state: string, rule: string}} row
 * @returns {string}
 */
function rowKey(row) {
	return [row.window, row.scheme, row.state, row.rule].join(' | ');
}

/**
 * Turn the findings into the baseline shape: key to number of nodes.
 * @returns {Object<string, number>} Sorted by key so the file diff stays readable.
 */
function countsOf(findings) {
	const counts = {};
	for (const finding of findings) counts[rowKey(finding)] = finding.nodes;
	return Object.fromEntries(Object.entries(counts).sort(([a], [b]) => a.localeCompare(b)));
}

/**
 * Compare the measured counts with the baseline.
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
 * Read a committed baseline; a missing or malformed file is an error, not
 * an empty baseline, so the gate cannot pass by losing its reference.
 * @param {string} [file] - The axe baseline by default, or the HTML_CodeSniffer one.
 * @returns {Object<string, number>}
 */
function readBaseline(file = BASELINE_PATH) {
	const baseline = JSON.parse(fs.readFileSync(file, 'utf8'));
	assert.ok(baseline && typeof baseline === 'object' && !Array.isArray(baseline), 'Baseline shape');
	const ids = new Set(WINDOWS.map((target) => target.id));
	for (const [key, nodes] of Object.entries(baseline)) {
		const parts = key.split(' | ');
		assert.equal(parts.length, 4, 'Baseline key: ' + key);
		assert.ok(ids.has(parts[0]), 'Baseline window not audited: ' + key);
		assert.ok(COLOR_SCHEMES.includes(parts[1]), 'Baseline scheme: ' + key);
		assert.ok(Number.isSafeInteger(nodes) && nodes > 0, 'Baseline count: ' + key);
	}
	return baseline;
}

/**
 * Read the HTML_CodeSniffer baseline: rows keyed like the axe ones, each rule
 * an HTML_CodeSniffer code (lib/htmlcs.cjs), so an axe row cannot hide there.
 * @returns {Object<string, number>}
 */
function readHtmlcsBaseline() {
	const baseline = readBaseline(HTMLCS_BASELINE_PATH);
	for (const key of Object.keys(baseline))
		assert.ok(
			key.split(' | ')[3].startsWith(htmlcs.HTMLCS_RULE_PREFIX),
			'HTML_CodeSniffer baseline row without its prefix: ' + key
		);
	return baseline;
}

/**
 * Usage: [--bridge=windows|webkit] [--only=id[,id]] [--update-baseline]
 * [--report=file.json] [--port=n] [--root=static-dir] [--self-check]. --self-check
 * only proves the operability and image checks on their small page. The server takes any free port unless
 * --port names one. --only audits a subset while fixing a window and
 * prints every finding without comparing.
 */
async function main(args = process.argv.slice(2)) {
	for (const flag of args)
		assert.ok(
			flag === '--update-baseline' ||
				flag === '--self-check' ||
				/^--(report|only|bridge|port|root)=/.test(flag),
			'Unknown argument ' + flag
		);
	const value = (name) => {
		const flag = args.find((arg) => arg.startsWith('--' + name + '='));
		return flag ? flag.slice(name.length + 3) : null;
	};
	const family = value('bridge') || 'windows';
	assert.ok(BRIDGES.includes(family), 'Unknown bridge ' + family);
	const only = value('only');
	const ids = only ? only.split(',') : null;
	for (const id of ids || [])
		assert.ok(
			WINDOWS.some((target) => target.id === id),
			'Unknown window ' + id
		);
	assert.ok(
		!(only && args.includes('--update-baseline')),
		'A partial scan cannot set the baseline'
	);
	assert.ok(
		!(ROOT_FLAG && args.includes('--update-baseline')),
		'Another tree cannot set the baseline'
	);
	const windows = ids ? WINDOWS.filter((target) => ids.includes(target.id)) : WINDOWS;
	const port = Number(value('port') || 0);
	assert.ok(Number.isSafeInteger(port) && port >= 0 && port < 65536, 'Bad port');
	await selfCheck(require('playwright').chromium);
	if (args.includes('--self-check')) {
		console.log(
			'App windows accessibility: the operability, image and target size checks see each failure.'
		);
		return;
	}
	const audited = await auditWindows(require('playwright').chromium, windows, family, port);
	const findings = audited.findings;
	const report = value('report');
	if (report)
		fs.writeFileSync(
			report,
			JSON.stringify(
				{
					axe: findings,
					htmlcs: { errors: audited.htmlcs, warningsAndNotices: audited.htmlcsOthers }
				},
				null,
				'\t'
			) + '\n'
		);
	const current = countsOf(findings);
	const total = Object.values(current).reduce((sum, nodes) => sum + nodes, 0);
	const currentHtmlcs = countsOf(audited.htmlcs);
	const htmlcsTotal = Object.values(currentHtmlcs).reduce((sum, nodes) => sum + nodes, 0);
	if (only) {
		for (const finding of [...findings, ...audited.htmlcs])
			console.log(
				'  ' +
					rowKey(finding) +
					' [' +
					finding.impact +
					'] ' +
					finding.nodes +
					': ' +
					finding.targets.join(', ')
			);
		console.log('App windows accessibility: ' + total + ' node(s) in ' + ids.join(', ') + '.');
		return;
	}
	if (args.includes('--update-baseline')) {
		fs.writeFileSync(BASELINE_PATH, JSON.stringify(current, null, '\t') + '\n');
		fs.writeFileSync(HTMLCS_BASELINE_PATH, JSON.stringify(currentHtmlcs, null, '\t') + '\n');
		console.log(
			'App windows accessibility: baselines written (' +
				total +
				' node(s), ' +
				htmlcsTotal +
				' HTML_CodeSniffer error(s)).'
		);
		return;
	}
	const axe = compareWithBaseline(current, readBaseline());
	const sniff = compareWithBaseline(currentHtmlcs, readHtmlcsBaseline());
	const improvements = [...axe.improvements, ...sniff.improvements];
	if (improvements.length)
		console.log(
			'App windows accessibility: fewer violations than the baseline; lower it with --update-baseline:\n  ' +
				improvements.join('\n  ')
		);
	// A regression names only its row; print the nodes behind it, since a
	// hosted run's fonts can expose a node no local run reproduces.
	for (const regression of axe.regressions)
		for (const finding of findings)
			if (regression.startsWith(rowKey(finding) + ':'))
				console.log('  ' + rowKey(finding) + ': ' + finding.targets.join(', '));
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
	console.log(
		`App windows accessibility: ${windows.length} windows, ${total} node(s) and ` +
			`${htmlcsTotal} HTML_CodeSniffer error(s), within the baselines, ` +
			`PASS in Chromium over the ${family} bridge.`
	);
}

module.exports = {
	BASELINE_PATH,
	HTMLCS_BASELINE_PATH,
	COLOR_SCHEMES,
	WCAG_TAGS,
	WALK_RULE,
	OUTLINE_RULE,
	OPERABILITY_RULE,
	OPERABLE_RULE,
	IMAGES_RULE,
	TARGET_SIZE_RULE: targetSize.TARGET_SIZE_RULE,
	selfCheck,
	rowKey,
	countsOf,
	compareWithBaseline,
	readBaseline,
	readHtmlcsBaseline,
	main
};
if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
