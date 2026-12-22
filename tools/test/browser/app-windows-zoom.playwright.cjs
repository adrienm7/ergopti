// tools/test/browser/app-windows-zoom.playwright.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Zoom And Reflow
 * DESCRIPTION:
 * Opens every WebView window of Ergopti+ in every fixture state
 * (app-windows-fixtures.cjs) in three reading modes and measures, with the
 * site's own measuring function (site-reading.cjs, measureReading), what a
 * reader who enlarges the text or widens its spacing loses:
 *   reflow-320 — the window narrowed to the 320 CSS px WCAG 1.4.10 names, at
 *                its manifest height (a reader who docks it beside a magnified
 *                document);
 *   zoom-4x    — a 400 % zoom of the window (WCAG 1.4.4, 1.4.10): its manifest
 *                size divided by four, device scale 4. A window smaller than
 *                the criterion's 1280 × 1024 reference would come out under
 *                320 × 256 CSS px, a size 1.4.10 does not ask content to fit:
 *                each side is raised to 320 and 256 (zoomViewport). Every
 *                window of the manifest is smaller than 1280 × 1024, so all of
 *                them are measured at 320 × 256;
 *   spacing    — the WCAG 1.4.12 user style sheet (line height 1.5, paragraph
 *                spacing 2 em, letter spacing 0.12 em, word spacing 0.16 em)
 *                at the window's manifest size.
 * Checks: « reflow » (the window scrolls sideways), « text-clipped » (a line
 * outside a box that hides its overflow) and « text-overlap » (two lines
 * drawn over each other). Two-dimensional content, which 1.4.10 lets scroll
 * both ways (drawings, charts, keyboards, data tables), is exempt from the
 * reflow check only (TWO_DIMENSIONAL): its text must still not be clipped or
 * overlap. The site's other checks are left out: justification, line length
 * and sentence length do not depend on the zoom (the site gate measures the
 * shared theme's prose), and the header cover needs the site's sticky header.
 *
 * A state that cannot be entered in a mode, because a control it needs is
 * hidden or covered there, counts once under « state-unreachable ».
 * Offending elements are counted per window, state, mode and check against
 * app-windows-zoom-baseline.json: a new row or a higher count fails, a lower
 * one asks for --update-baseline. test-app-windows-accessibility-ratchet.cjs
 * checks the modes and the baseline's rows without a browser.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const reading = require('./site-reading.cjs');
const { WINDOWS } = require('./app-windows-fixtures.cjs');
const {
	APP_FOLDER,
	APP_SERVE_ROOT,
	serveStatic,
	installFakeHost
} = require('../lib/app-window-host.cjs');

const STATIC_ROOT = APP_SERVE_ROOT;
const UI = `/${APP_FOLDER}/_shared/ui/`;
const MANIFEST = JSON.parse(
	fs.readFileSync(path.join(STATIC_ROOT, APP_FOLDER, '_shared', 'ui', 'apps.manifest.json'), 'utf8')
);
const BASELINE_PATH = path.join(__dirname, 'app-windows-zoom-baseline.json');

// WCAG 1.4.10: content reflows at 320 CSS px wide (vertical text) and 256
// CSS px high (horizontal text), a 400 % zoom of 1280 × 1024.
const REFLOW_WIDTH = 320;
const REFLOW_HEIGHT = 256;
const ZOOM_FACTOR = 4;
const CHECKS = Object.freeze(['reflow', 'text-clipped', 'text-overlap']);
// A state whose controls the narrow or zoomed window hides (a field under a
// toolbar, a button past the edge) cannot be entered at all: counted under
// its own check with the step that failed, instead of the measures.
const UNREACHABLE = 'state-unreachable';
const ALL_CHECKS = Object.freeze([...CHECKS, UNREACHABLE]);
// How long a state's step may wait for a control in the narrowed window; the
// filled window keeps the 30 s the hosted runners need to load a page.
const STEP_TIMEOUT_MS = 8000;

/**
 * Selectors of the two-dimensional content WCAG 1.4.10 exempts from reflow,
 * each with the reason; matched with closest(), so their content too.
 */
const TWO_DIMENSIONAL = Object.freeze({
	svg: 'a drawing or a chart: its meaning is its two-dimensional layout',
	canvas: 'a drawn chart or heat map',
	table: 'a data table: its rows and columns are read across both axes',
	'[role="img"]': 'an image built of elements, read as one picture',
	'[role="grid"]': 'a data grid: its rows and columns are read across both axes'
});

/** The CSS viewport of a 400 % zoom of a window of this size (see the header). */
function zoomViewport(size) {
	return {
		width: Math.max(REFLOW_WIDTH, Math.round(size.width / ZOOM_FACTOR)),
		height: Math.max(REFLOW_HEIGHT, Math.round(size.height / ZOOM_FACTOR))
	};
}

/** The reading modes: each one's window for a manifest size, scale and style sheet. */
const MODES = Object.freeze({
	'reflow-320': Object.freeze({
		viewport: (size) => ({ width: REFLOW_WIDTH, height: size.height }),
		deviceScaleFactor: 1,
		styleSheet: null
	}),
	'zoom-4x': Object.freeze({
		viewport: zoomViewport,
		deviceScaleFactor: ZOOM_FACTOR,
		styleSheet: null
	}),
	spacing: Object.freeze({
		viewport: (size) => ({ width: size.width, height: size.height }),
		deviceScaleFactor: 1,
		styleSheet: reading.TEXT_SPACING_CSS
	})
});

// Windows opened at once: each has its own context, so they do not share
// state, and four keep a CI runner's two cores busy without starving them.
const CONCURRENCY = 4;

/** The size a window opens at: its manifest entry, or a pane's own size. */
function sizeOf(target) {
	const size = target.size || MANIFEST.apps[target.id];
	assert.ok(size, 'Unknown app window: ' + target.id);
	return size;
}

/** The states of a window: the filled window, then each fixture state. */
function statesOf(target) {
	return [{ name: 'filled', enter: null }, ...(target.states || [])];
}

/** Resolves after two frames, once a style change is laid out. */
function settle() {
	return new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
}

/**
 * Opens one window in one state and mode and measures it.
 * @returns {Promise<Object<string, string[]>>} Per check, the offending elements.
 */
async function measureState(browser, origin, target, state, mode) {
	const settings = MODES[mode];
	const context = await browser.newContext({
		viewport: settings.viewport(sizeOf(target)),
		deviceScaleFactor: settings.deviceScaleFactor,
		reducedMotion: 'reduce'
	});
	try {
		context.setDefaultTimeout(30000);
		await context.route(
			(url) => !url.href.startsWith(origin + '/'),
			(route) => route.abort()
		);
		const page = await context.newPage();
		const errors = [];
		page.on('pageerror', (error) => errors.push(error.message));
		page.on('dialog', (dialog) => {
			errors.push('native dialog: ' + dialog.message());
			dialog.dismiss().catch(() => {});
		});
		await page.addInitScript(installFakeHost, {
			bridge: target.bridge,
			family: 'windows',
			locale: 'fr',
			host: target.host ? target.host.toString() : null
		});
		if (target.seed) await page.addInitScript(target.seed.script, target.seed.arg);
		await page.goto(origin + UI + target.id + '/index.html');
		if (target.fill) await target.fill(page);
		await page.locator(target.ready).first().waitFor({ state: 'visible' });
		await page.waitForFunction(() => !document.querySelector('[aria-busy="true"]'));
		if (state.enter) {
			page.setDefaultTimeout(STEP_TIMEOUT_MS);
			try {
				await state.enter(page);
			} catch (error) {
				// A control out of reach times out; a step the fixture checks (the
				// focus moving on, a panel opening) fails its assertion.
				if (error.name !== 'TimeoutError' && error.code !== 'ERR_ASSERTION') throw error;
				const step = error.message.split('\n')[0];
				return { [UNREACHABLE]: ['the state cannot be entered: ' + step] };
			}
			page.setDefaultTimeout(30000);
		}
		if (settings.styleSheet) await page.addStyleTag({ content: settings.styleSheet });
		await page.evaluate(() => document.fonts.ready);
		await page.evaluate(settle);
		const measured = await page.evaluate(reading.measureReading, {
			...reading.optionsFor('zoom'),
			checks: [...CHECKS],
			reflowExempt: Object.keys(TWO_DIMENSIONAL),
			// A box scrolling sideways is no way out of reflow either.
			reflowScrollers: true
		});
		assert.deepEqual(errors, [], `${target.id} (${state.name}, ${mode}): page errors`);
		return measured;
	} finally {
		await context.close();
	}
}

// The overlap measure's own proof: a page line under a dialog's line, both
// made inert (no hit test reaches them) under a confirmation laid over them,
// is drawn nowhere and must not count, nor two of the dialog's lines drawn
// over each other there; two lines drawn over each other in the open must
// count once.
const OVERLAP_PROOF_PAGE = `<!doctype html><html lang="en"><body style="margin:0;font:16px sans-serif">
<p inert style="position:absolute;top:10px;left:10px;margin:0">Page text under both overlays</p>
<div role="dialog" inert style="position:fixed;top:0;left:0;width:100%;height:300px;background:#fff">
<p style="position:absolute;top:10px;left:10px;margin:0">Dialog text over the page</p>
<p style="position:absolute;top:60px;left:10px;margin:0">Dialog line one</p>
<p style="position:absolute;top:60px;left:10px;margin:0">Dialog line two</p></div>
<div role="alertdialog" style="position:fixed;top:0;left:0;width:100%;height:300px;background:#fff">
<p style="position:absolute;top:200px;left:10px;margin:0">Confirmation</p></div>
<p style="position:absolute;top:400px;left:10px;margin:0">Left words drawn</p>
<p style="position:absolute;top:400px;left:10px;margin:0">Right words drawn</p>
</body></html>`;

// The clipping measure's own proof: a list whose rows are laid out only as
// they come into view cuts none of their text, though the placeholder of the
// last one is shorter than its lines, while a line past a box that hides it is
// cut, in a row out of view too.
const CLIP_PROOF_PAGE = `<!doctype html><html lang="en"><body style="margin:0;font:16px/20px sans-serif">
<div style="height:4000px"></div>
<ul style="margin:0;overflow:hidden">
<li style="content-visibility:auto;contain-intrinsic-size:10px"><p style="margin:0;width:1px">A row of several lines</p></li></ul>
<ul style="margin:0;overflow:hidden">
<li style="content-visibility:auto;contain-intrinsic-size:10px"><p style="margin:0;width:20px;overflow:hidden;white-space:nowrap">Words cut short</p></li></ul>
</body></html>`;

/** Fails unless the clipping measure tells a row out of view from a cut line. */
async function checkClipMeasure(browser) {
	const context = await browser.newContext({ viewport: { width: 640, height: 600 } });
	try {
		const page = await context.newPage();
		await page.setContent(CLIP_PROOF_PAGE);
		// A row is left out from the frame after it is drawn.
		await page.waitForFunction(() =>
			Array.from(document.querySelectorAll('li > p')).every(
				(row) => !row.checkVisibility({ contentVisibilityAuto: true })
			)
		);
		const styles = () =>
			page.locator('li').evaluateAll((rows) => rows.map((row) => row.style.contentVisibility));
		const before = await styles();
		const measured = await page.evaluate(reading.measureReading, {
			...reading.optionsFor('zoom'),
			checks: ['text-clipped']
		});
		const found = measured['text-clipped'];
		assert.equal(found.length, 1, 'clipping measure proof: ' + JSON.stringify(found));
		assert.match(found[0], /« Words cut short », line /);
		assert.deepEqual(await styles(), before, 'The measure leaves the page as it was');
	} finally {
		await context.close();
	}
}

/** Fails unless the overlap measure tells hidden lines from drawn ones. */
async function checkOverlapMeasure(browser) {
	const context = await browser.newContext({ viewport: { width: 640, height: 600 } });
	try {
		const page = await context.newPage();
		await page.setContent(OVERLAP_PROOF_PAGE);
		const measured = await page.evaluate(reading.measureReading, {
			...reading.optionsFor('zoom'),
			checks: ['text-overlap']
		});
		const found = measured['text-overlap'];
		assert.equal(found.length, 1, 'overlap measure proof: ' + JSON.stringify(found));
		assert.match(
			found[0],
			/Left words drawn.*Right words drawn|Right words drawn.*Left words drawn/
		);
	} finally {
		await context.close();
	}
}

/**
 * Measures every window, state and mode.
 * @returns {Promise<Array<{window: string, state: string, mode: string, check: string, elements: string[]}>>}
 */
async function measureWindows(chromium, windows, modes = Object.keys(MODES)) {
	const server = await serveStatic(STATIC_ROOT, 0);
	const origin = `http://127.0.0.1:${server.address().port}`;
	const browser = await chromium.launch({
		...(process.env.CHROMIUM_EXECUTABLE ? { executablePath: process.env.CHROMIUM_EXECUTABLE } : {})
	});
	const jobs = [];
	for (const target of windows)
		for (const state of statesOf(target))
			for (const mode of modes) jobs.push({ target, state, mode });
	const findings = [];
	const durations = [];
	try {
		await checkOverlapMeasure(browser);
		await checkClipMeasure(browser);
		let next = 0;
		const worker = async () => {
			while (next < jobs.length) {
				const { target, state, mode } = jobs[next++];
				const begun = Date.now();
				const measured = await measureState(browser, origin, target, state, mode);
				durations.push({
					job: target.id + ' | ' + state.name + ' | ' + mode,
					ms: Date.now() - begun
				});
				for (const check of ALL_CHECKS)
					findings.push({
						window: target.id,
						state: state.name,
						mode,
						check,
						elements: measured[check] || []
					});
			}
		};
		await Promise.all(Array.from({ length: CONCURRENCY }, worker));
	} finally {
		await browser.close();
		await new Promise((resolve) => server.close(resolve));
	}
	// The slowest renderings, so a window that slows the gate shows itself.
	for (const { job, ms } of durations.sort((a, b) => b.ms - a.ms).slice(0, 5))
		console.log('  slowest: ' + job + ' ' + ms + ' ms');
	return findings;
}

/**
 * Key of one counted row.
 * @param {{window: string, state: string, mode: string, check: string}} row
 * @returns {string}
 */
function rowKey(row) {
	return [row.window, row.state, row.mode, row.check].join(' | ');
}

/**
 * The baseline shape: key to number of offending elements, rows at zero left out.
 * @returns {Object<string, number>} Sorted by key so the file diff stays readable.
 */
function countsOf(findings) {
	const counts = {};
	for (const finding of findings)
		if (finding.elements.length) counts[rowKey(finding)] = finding.elements.length;
	return Object.fromEntries(Object.entries(counts).sort(([a], [b]) => a.localeCompare(b)));
}

/**
 * Compare the measured counts with the baseline.
 * @returns {{regressions: string[], improvements: string[]}}
 */
function compareWithBaseline(current, baseline) {
	const regressions = [];
	const improvements = [];
	for (const [key, count] of Object.entries(current)) {
		const allowed = Object.hasOwn(baseline, key) ? baseline[key] : 0;
		if (count > allowed) regressions.push(key + ': ' + count + ' element(s), baseline ' + allowed);
		else if (count < allowed) improvements.push(key + ': ' + count + ' < ' + allowed);
	}
	for (const [key, allowed] of Object.entries(baseline))
		if (!Object.hasOwn(current, key)) improvements.push(key + ': 0 < ' + allowed);
	return { regressions, improvements };
}

/**
 * Read the committed baseline; a missing or malformed file, or a row naming
 * an unknown window, state, mode or check, is an error.
 * @returns {Object<string, number>}
 */
function readBaseline(file = BASELINE_PATH) {
	const baseline = JSON.parse(fs.readFileSync(file, 'utf8'));
	assert.ok(baseline && typeof baseline === 'object' && !Array.isArray(baseline), 'Baseline shape');
	for (const [key, count] of Object.entries(baseline)) {
		const [id, state, mode, check, ...rest] = key.split(' | ');
		assert.equal(rest.length, 0, 'Baseline key: ' + key);
		const target = WINDOWS.find((candidate) => candidate.id === id);
		assert.ok(target, 'Baseline window not audited: ' + key);
		assert.ok(
			statesOf(target).some((candidate) => candidate.name === state),
			'Baseline state unknown: ' + key
		);
		assert.ok(Object.hasOwn(MODES, mode), 'Baseline mode unknown: ' + key);
		assert.ok(ALL_CHECKS.includes(check), 'Baseline check unknown: ' + key);
		assert.ok(Number.isSafeInteger(count) && count > 0, 'Baseline count: ' + key);
	}
	return baseline;
}

/** Print each finding of the given rows (all when keys is null). */
function printFindings(findings, keys = null) {
	for (const finding of findings)
		if (keys === null || keys.has(rowKey(finding)))
			for (const element of finding.elements) console.log('  ' + rowKey(finding) + ': ' + element);
}

/**
 * Usage: [--only=id[,id]] [--mode=name[,name]] [--update-baseline]
 * [--report=file.json]. --only and --mode measure a subset while fixing a
 * window and print every finding without comparing.
 */
async function main(args = process.argv.slice(2)) {
	for (const flag of args)
		assert.ok(
			flag === '--update-baseline' || /^--(report|only|mode)=/.test(flag),
			'Unknown argument ' + flag
		);
	const value = (name) => {
		const flag = args.find((arg) => arg.startsWith('--' + name + '='));
		return flag ? flag.slice(name.length + 3) : null;
	};
	const ids = value('only') ? value('only').split(',') : null;
	for (const id of ids || [])
		assert.ok(
			WINDOWS.some((target) => target.id === id),
			'Unknown window ' + id
		);
	const modes = value('mode') ? value('mode').split(',') : Object.keys(MODES);
	for (const mode of modes) assert.ok(Object.hasOwn(MODES, mode), 'Unknown mode ' + mode);
	const partial = ids !== null || value('mode') !== null;
	assert.ok(
		!(partial && args.includes('--update-baseline')),
		'A partial run cannot set the baseline'
	);
	const windows = ids ? WINDOWS.filter((target) => ids.includes(target.id)) : WINDOWS;
	const started = Date.now();
	const findings = await measureWindows(require('playwright').chromium, windows, modes);
	const seconds = ((Date.now() - started) / 1000).toFixed(0);
	const report = value('report');
	if (report) fs.writeFileSync(report, JSON.stringify(findings, null, '\t') + '\n');
	const current = countsOf(findings);
	const total = Object.values(current).reduce((sum, count) => sum + count, 0);
	const opened = findings.length / ALL_CHECKS.length;
	if (partial) {
		printFindings(findings);
		console.log(`App windows zoom: ${total} element(s) in ${opened} renderings (${seconds} s).`);
		return;
	}
	if (args.includes('--update-baseline')) {
		fs.writeFileSync(BASELINE_PATH, JSON.stringify(current, null, '\t') + '\n');
		console.log(`App windows zoom: baseline written (${total} element(s)).`);
		return;
	}
	const { regressions, improvements } = compareWithBaseline(current, readBaseline());
	if (improvements.length)
		console.log(
			'App windows zoom: fewer problems than the baseline; lower it with --update-baseline:\n  ' +
				improvements.join('\n  ')
		);
	printFindings(findings, new Set(regressions.map((line) => line.split(':')[0])));
	assert.deepEqual(
		regressions,
		[],
		'New reflow, clipped or overlapping text in the app windows (the ratchet only goes down)'
	);
	console.log(
		`App windows zoom: ${windows.length} windows, ${opened} renderings, ${total} element(s), ` +
			`within the baseline, PASS in Chromium (${seconds} s).`
	);
}

module.exports = {
	ALL_CHECKS,
	BASELINE_PATH,
	CHECKS,
	MODES,
	REFLOW_HEIGHT,
	REFLOW_WIDTH,
	TWO_DIMENSIONAL,
	UNREACHABLE,
	ZOOM_FACTOR,
	compareWithBaseline,
	countsOf,
	readBaseline,
	rowKey,
	statesOf,
	zoomViewport,
	main
};
if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
