// tools/test/screen-reader/run.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Walk
 * DESCRIPTION:
 * Starts a real screen reader (NVDA on the Windows runner, VoiceOver on the
 * macOS runner, Orca on the Linux runner, all through Guidepup) beside a
 * headed browser, and walks what a blind user reaches: the Studio pages,
 * every WebView window of Ergopti+ (the fake host and fixture data of
 * app-windows-fixtures.cjs, in English) and, given a built site, every page
 * of the site. On each it asserts what the reader SAID, against the page's
 * accessibility tree (Playwright's aria snapshot):
 *   headings  — the next-heading walk announces each heading, its level and
 *               its name, in order (WCAG 1.3.1, 2.4.6, 2.4.10);
 *   landmarks — the next-landmark walk announces each landmark with its name
 *               (1.3.1, 2.4.1); not on VoiceOver, whose command is the auto
 *               web spot;
 *   controls  — the first TAB_STOPS Tab stops are announced with their name,
 *               a role word and their checked, expanded, pressed or disabled
 *               state (4.1.2, 2.5.3), and a field that filters a list says
 *               the choice an arrow moves to;
 *   live      — each fixture state of a window that changes a live region
 *               (a status, an alert, the progress lines) is said without a
 *               focus move (4.1.3).
 * Each problem is a row of the ratchet baseline.json beside this file, per
 * reader and target: a new row fails, a row that is gone is reported to be
 * removed. A target whose first walk finds a new row is walked again and
 * only the rows both walks found count, so a reader's timing hiccup does
 * not fail the run; a target where the reader says nothing at all fails
 * outright (the reader is not reading).
 *
 * Usage: node tools/test/screen-reader/run.cjs --reader=nvda|voiceover|orca|dry
 *   [--site=<built site folder>] [--only=<target,…>] [--part=<n>/<parts>]
 *   [--report=<file.json>]
 *   [--update-baseline] [--baseline-from=<report.json of each part of a CI run,…>]
 * The dry reader speaks the aria snapshot itself: it proves the walk on any
 * machine, without a reader, and is what the JS gate runs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const controls = require('./control-phrases.cjs');
const phrases = require('./phrases.cjs');
const { activeChoice, focusedControl } = require('./dry-reader.cjs');
const { readerHealth } = require('./reader-health.cjs');
const { provenReader, readerProof, silentState } = require('./reader-proof.cjs');
const { openReader } = require('./readers.cjs');
const {
	APP_FOLDER,
	APP_SERVE_ROOT,
	serveStatic,
	installFakeHost
} = require('../lib/app-window-host.cjs');
const { WINDOWS } = require('../browser/app-windows-fixtures.cjs');

const ROOT = path.resolve(__dirname, '..', '..', '..');
const STATIC_ROOT = APP_SERVE_ROOT;
const UI = `/${APP_FOLDER}/common/ui/`;
const MANIFEST = JSON.parse(
	fs.readFileSync(path.join(STATIC_ROOT, APP_FOLDER, 'common', 'ui', 'apps.manifest.json'), 'utf8')
);
const BASELINE_PATH = path.join(__dirname, 'baseline.json');
// Tab stops announced per target: enough to meet each kind of control a
// window opens with, few enough to keep a reader run within its job.
const TAB_STOPS = 12;
// More moves than the tree has headings or landmarks, to hear the reader say
// it found no more; past this the walk stops. The readers also walk into the
// page's frames (the site's Studio demos) and reach items the tree snapshot
// folds, so the cap counts the frames' items and doubles the count: with the
// page's own count alone, the NVDA walk of the site's benchmarks page stopped
// inside its Studio frame, before the page's last headings and landmarks.
const EXTRA_MOVES = 4;
// The Studio pages the site frames, served from static/ as the site does.
const STUDIO_PAGES = Object.freeze([
	{
		id: 'studio/editor',
		path: UI + 'layout_editor/index.html',
		ready: '#le-board [data-code="KeyA"]'
	},
	{
		id: 'studio/comparer',
		path: UI + 'layout_analysis/index.html',
		ready: '#la-results[aria-busy="false"]'
	},
	{
		id: 'studio/optimiser',
		path: UI + 'layout_optimizer/index.html',
		ready: '.layout-optimizer h1'
	},
	{ id: 'studio/try', path: UI + 'layout_try/index.html', ready: 'main' }
]);
const VIEWPORT = Object.freeze({ width: 1280, height: 900 });
// Silent moves in a row that end a walk: Orca lands on an empty search field without a
// word, and the landmarks after it are still to come.
const MAX_SILENT_MOVES = 2;
// Walks of one target before it counts as not reached.
const HARNESS_ATTEMPTS = 3;

/** All a move said: Orca says a name and its « heading 3 » apart. */
const whole = (said) => said.join(', ');
/**
 * Whether a move's phrases say the walk reached its end. The whole move is compared
 * with the one before: by their last phrases, two headings of one level in a row were
 * the same, and the walk of 22 targets of 144 stopped there (2026-12-25).
 * @param {string[]} said
 * @param {string|null} previous The whole of the previous move.
 * @returns {boolean}
 */
const ended = (said, previous) =>
	/\bno (next|more) (heading|landmark)s?\b|\bwrapping to (top|bottom)\b/i.test(said.join(' ')) ||
	(previous !== null && whole(said) === previous);

/**
 * Repeats a move until the reader says the walk is over, or says nothing twice.
 * @param {function(): Promise<string[]>} move
 * @param {number} most Moves after which the walk stops anyway.
 * @returns {Promise<{phrases: string[], spoken: number, end: string}>} One phrase per
 *   spoken move, and what ended the walk, to tell a page's end from a reader stuck on it.
 */
async function walkMoves(move, most) {
	const phrases = [];
	let spoken = 0;
	let silent = 0;
	let end = 'silence';
	for (let count = 0; count < most && silent < MAX_SILENT_MOVES; count++) {
		const said = await move();
		spoken += said.length;
		if (said.length === 0) {
			silent++;
			continue;
		}
		if (ended(said, phrases.at(-1) ?? null)) {
			end = whole(said);
			break;
		}
		silent = 0;
		phrases.push(whole(said));
	}
	return { phrases, spoken, end };
}

/**
 * Walks one opened target with the reader and returns its problems per check.
 * @returns {Promise<{spoken: number, problems: Object<string, string[]>}>}
 */
async function walkTarget(reader, page, target) {
	const outline = phrases.outlineOfSnapshot(await page.locator('body').ariaSnapshot());
	const framed = { headings: 0, landmarks: 0 };
	for (const frame of page.frames()) {
		if (frame === page.mainFrame()) continue;
		const inner = phrases.outlineOfSnapshot(await frame.locator('body').ariaSnapshot());
		framed.headings += inner.headings.length;
		framed.landmarks += inner.landmarks.length;
	}
	const maxMoves = (kind) => 2 * (outline[kind].length + framed[kind]) + EXTRA_MOVES;
	const entered = await reader.toContent(page);
	const problems = { headings: [], landmarks: [], controls: [], live: [] };
	// What the reader said per check, kept in the report to read a mismatch.
	const heard = { headings: [], landmarks: [], controls: [], live: [] };
	let spoken = 0;

	const headings = await walkMoves(() => reader.nextHeading(), maxMoves('headings'));
	spoken += headings.spoken;
	problems.headings = phrases.headingProblems(headings.phrases, outline.headings, reader.name);
	heard.headings = headings.phrases;
	heard.ends = { headings: headings.end };
	// A first heading the walk missed was under the cursor before it began, or never said.
	if (entered) heard.entered = entered;

	if (reader.landmarks) {
		await reader.toContent(page);
		const landmarks = await walkMoves(() => reader.nextLandmark(), maxMoves('landmarks'));
		spoken += landmarks.spoken;
		problems.landmarks = phrases.landmarkProblems(
			landmarks.phrases,
			outline.landmarks,
			reader.name
		);
		heard.landmarks = landmarks.phrases;
		heard.ends.landmarks = landmarks.end;
	}

	// The Tab walk last: it leaves NVDA and Orca in focus mode on a field.
	await reader.toContent(page);
	const seen = new Set();
	const fields = new Set();
	for (let stop = 0; stop < TAB_STOPS; stop++) {
		const said = await reader.tab();
		spoken += said.length;
		const control = await focusedControl(page);
		if (!control) break;
		const key = control.role + ' ' + control.name;
		if (seen.has(key)) continue;
		seen.add(key);
		heard.controls.push(key + ' ← ' + said.join(' | '));
		const mismatch = controls.controlMismatch(said.join(', '), control, reader.name);
		if (mismatch) problems.controls.push(key + ': ' + mismatch);
		if ((await activeChoice(page)).drives) fields.add(key);
	}

	// A field that filters a list keeps the focus while the arrows move through it. The arrow
	// waits for a walk of its own: it takes the reader into the list, which then says nothing
	// at its own stop, because the reader already is there.
	if (fields.size) await reader.toContent(page);
	for (let stop = 0; stop < TAB_STOPS && fields.size; stop++) {
		spoken += (await reader.tab()).length;
		const control = await focusedControl(page);
		if (!control) break;
		const key = control.role + ' ' + control.name;
		if (!fields.delete(key)) continue;
		const moved = await reader.arrow();
		spoken += moved.length;
		heard.controls.push(key + ', arrow down ← ' + moved.join(' | '));
		const unsaid = controls.choiceMismatch(
			moved.join(', '),
			control.role,
			(await activeChoice(page)).choice
		);
		if (unsaid) problems.controls.push(key + ': ' + unsaid);
	}
	for (const key of fields) problems.controls.push(key + ': not reached again to hear its choices');
	return { spoken, problems, outline, heard };
}

/**
 * Runs one fixture state of a window while the reader listens, and returns
 * the live-region texts it changed that the reader did not say.
 */
async function liveTarget(reader, page, state) {
	// A region is owed an announcement only for a text it showed while it was
	// rendered: one filled while hidden (a closed panel's count) is read as
	// plain text once shown, by every reader, and WCAG 4.1.3 asks no more.
	await page.evaluate(() => {
		const selector =
			'[aria-live]:not([aria-live="off"]), [role="status"], [role="alert"], [role="log"], output';
		// Whether the region is in a reader's tree: rendered and not inert. A
		// region made inert under a modal dialog leaves the tree, so a text it
		// gets as the dialog closes, in the same task, enters the tree with it
		// and is not said (the typing dashboard's period status was silent as
		// its app filter closed).
		const rendered = (region) => region.checkVisibility() && !region.closest('[inert]');
		// Each region's text and state as last seen: a text filled while hidden
		// is not owed once shown, and the next change is compared with it.
		const last = new Map(
			Array.from(document.querySelectorAll(selector), (region) => [
				region,
				{ text: region.textContent, rendered: rendered(region) }
			])
		);
		window.__srShown = new Map();
		window.__srAppeared = new Map();
		window.__srObserver = new MutationObserver(() => {
			for (const region of document.querySelectorAll(selector)) {
				const text = region.textContent;
				const now = rendered(region);
				const seen = last.get(region);
				last.set(region, { text, rendered: now });
				if (!now || (seen && seen.text === text) || !text.trim()) continue;
				window.__srShown.set(region, text);
				// A polite region that enters the reader's tree together with its
				// text (created or shown with it) is never
				// announced: NVDA and Orca hear a change only inside a region they
				// already hold. An alert is announced by its own event when shown.
				if ((!seen || !seen.rendered) && region.getAttribute('role') !== 'alert')
					window.__srAppeared.set(region, text);
			}
		});
		window.__srObserver.observe(document.body, {
			subtree: true,
			childList: true,
			characterData: true,
			attributes: true
		});
	});
	const said = await reader.during((speech) => state.enter(page, speech));
	const { texts, appeared } = await page.evaluate(() => {
		window.__srObserver.disconnect();
		const flat = (text) => text.replace(/\s+/g, ' ').trim();
		return {
			texts: Array.from(window.__srShown.values(), flat),
			appeared: Array.from(window.__srAppeared.values(), flat)
		};
	});
	return {
		texts,
		said,
		problems: [
			...phrases.liveRegionProblems(said.join(' '), texts),
			// A property of the page, not of a reader's speech: the tree walk
			// (CI's « Walk (tree reader) ») fails on it, so it is fixed before
			// the readers spend an hour proving it.
			...(reader.name === 'dry' ? phrases.liveRegionAppearedProblems(appeared) : [])
		]
	};
}

// The calibration page: a polite status and an alert, each filled once.
const CALIBRATION_PAGE =
	'<!doctype html><html lang="en"><head><title>Live calibration</title></head><body><main>' +
	'<h1>Live calibration</h1><p id="polite" role="status"></p><p id="alert" role="alert"></p>' +
	'</main></body></html>';
const CALIBRATION_TEXTS = {
	polite: 'The polite calibration region was filled.',
	alert: 'The alert calibration region was filled.'
};

/**
 * Whether the reader's transcript holds live-region announcements at all: a
 * polite status and an alert are filled on a page of their own. A reader
 * whose transcript is known to miss them (liveUnheard, VoiceOver's last
 * phrase) is told apart from a page that does not announce: its live states
 * are then reported as not measured, never as rows. It is measured only once
 * it told both texts: VoiceOver's last phrase held the alert once and none of
 * the polite texts the windows write (run 51802845256). Any other reader that
 * hears neither fails the run, as a deaf reader would.
 * @returns {Promise<{measurable: boolean, said: string[]}>}
 */
async function liveCalibration(reader, browser, origin) {
	// Served from the walk's own origin, as every window is: a page set on
	// about:blank was never read by Orca, which did not reach its top.
	const url = origin + '/__screen-reader-live-calibration__.html';
	let said = [];
	let failure = null;
	const mostMissed = reader.liveUnheard ? 0 : Object.keys(CALIBRATION_TEXTS).length - 1;
	for (let attempt = 0; attempt < HARNESS_ATTEMPTS; attempt++) {
		const context = await browser.newContext({
			viewport: { ...VIEWPORT },
			reducedMotion: 'reduce'
		});
		try {
			await context.route(url, (route) =>
				route.fulfill({ contentType: 'text/html', body: CALIBRATION_PAGE })
			);
			const page = await context.newPage();
			await page.goto(url);
			await reader.toContent(page);
			said = await reader.during(() =>
				page.evaluate((texts) => {
					for (const [id, text] of Object.entries(texts))
						document.getElementById(id).textContent = text;
				}, CALIBRATION_TEXTS)
			);
			failure = null;
		} catch (error) {
			// A reader that lost the window is given a fresh one, as for a target.
			failure = error;
			console.log(`  live calibration: attempt ${attempt + 1} failed: ${error.message}`);
			continue;
		} finally {
			await context.close();
		}
		const missed = phrases.liveRegionProblems(said.join(' '), Object.values(CALIBRATION_TEXTS));
		if (missed.length <= mostMissed) return { measurable: true, said };
	}
	if (failure) throw failure;
	if (!reader.liveUnheard)
		throw new Error(
			reader.name + ' said no live region of the calibration page: ' + said.join(' | ')
		);
	return { measurable: false, said };
}

// The text the Windows probe announces: a preview row as the bubble's notice
// words it, the category glyph read by its name first (_TooltipAnnouncementText).
const NATIVE_PREVIEW_NOTICE = 'Autocorrection, ça va';

/**
 * The Windows driver's own live region (windows-live-region.ahk, through
 * A11ySystem_Announce) said by NVDA while no focus moves.
 * @param {object} reader
 * @param {string} ahk - AutoHotkey64.exe.
 * @returns {Promise<string[]>} The problems.
 */
async function nativeLiveRegion(reader, ahk) {
	const { spawn } = require('node:child_process');
	const probe = path.join(__dirname, 'windows-live-region.ahk');
	let code = null;
	let stderr = '';
	const said = await reader.during(
		() =>
			new Promise((resolve, reject) => {
				const child = spawn(ahk, ['/ErrorStdOut', probe, NATIVE_PREVIEW_NOTICE], {
					stdio: ['ignore', 'ignore', 'pipe']
				});
				child.stderr.on('data', (chunk) => (stderr += chunk));
				child.once('error', reject);
				child.once('close', (exit) => {
					code = exit;
					resolve();
				});
			})
	);
	if (code === 4)
		return ['Windows reports no screen reader running: the driver would announce nothing'];
	if (code !== 0) throw new Error('The live-region probe failed (exit ' + code + '): ' + stderr);
	return phrases.liveRegionProblems(said.join(' '), [NATIVE_PREVIEW_NOTICE]);
}

/** Opens one app window (fake host, English, fixture data) in a fresh context. */
async function openWindow(browser, origin, target) {
	const app = MANIFEST.apps[target.id];
	const size = target.size || { width: app.width, height: app.height };
	const context = await browser.newContext({ viewport: size, reducedMotion: 'reduce' });
	context.setDefaultTimeout(30000);
	await context.route(
		(url) => !url.href.startsWith(origin + '/'),
		(route) => route.abort()
	);
	const page = await context.newPage();
	await page.addInitScript(installFakeHost, {
		bridge: target.bridge,
		family: process.platform === 'win32' ? 'windows' : 'webkit',
		locale: 'en',
		host: target.host ? target.host.toString() : null
	});
	if (target.seed) await page.addInitScript(target.seed.script, target.seed.arg);
	await page.goto(origin + UI + target.id + '/index.html');
	if (target.fill) await target.fill(page);
	await page.locator(target.ready).first().waitFor({ state: 'visible' });
	return { context, page };
}

/** Opens a page of the Studio or the site in a fresh context. */
async function openPage(browser, url, ready) {
	const context = await browser.newContext({ viewport: { ...VIEWPORT }, reducedMotion: 'reduce' });
	context.setDefaultTimeout(30000);
	const origin = new URL(url).origin;
	await context.route(
		(request) => !request.href.startsWith(origin + '/'),
		(route) => route.abort()
	);
	const page = await context.newPage();
	await page.goto(url, { waitUntil: 'load' });
	await page.locator(ready).first().waitFor({ state: 'visible' });
	return { context, page };
}

/** Serves a built site on loopback as the site artifact smoke gate does. */
async function serveSite(site) {
	const smoke = require('../browser/site-artifact-smoke.playwright.cjs');
	const server = http.createServer((request, response) =>
		smoke.serveRequest(site, '', request, response, [])
	);
	await new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(0, '127.0.0.1', resolve);
	});
	return server;
}

/** Rows of the ratchet: « target | check | problem ». */
function rowsOf(results) {
	const rows = [];
	for (const [target, checks] of Object.entries(results))
		for (const [check, problems] of Object.entries(checks))
			for (const problem of problems) rows.push(target + ' | ' + check + ' | ' + problem);
	return rows.sort();
}

/**
 * The baseline a hosted run's report sets: the rows of each target it walked,
 * and the previous rows of each target it could not reach, which it did not
 * measure. Dropping those would make them new problems on the first run that
 * reaches the target again.
 * @param {Object} walked A run's report.json: { target: { problems } | { unreached } }.
 * @param {string[]} previous The reader's committed baseline rows.
 * @returns {string[]}
 */
function baselineFromReport(walked, previous) {
	const problems = {};
	const unreached = new Set();
	for (const [target, entry] of Object.entries(walked))
		if (entry.problems) problems[target] = entry.problems;
		else if (entry.unreached) unreached.add(target);
	const kept = previous.filter((row) => unreached.has(row.split(' | ')[0]));
	return [...rowsOf(problems), ...kept].sort();
}

/**
 * One part of a walk, so that several machines share it: the site alone has over a
 * hundred pages, and one reader hears them in seven hours. The parts take the targets
 * in turn, so each holds as many windows and pages as the others.
 * @param {object[]} targets Every target of the walk.
 * @param {string} [part] `<n>/<parts>`, from 1; none for the whole walk.
 * @returns {object[]}
 */
function partOf(targets, part = '1/1') {
	const [, number, parts] = /^([1-9]\d*)\/([1-9]\d*)$/.exec(part)?.map(Number) ?? [];
	assert.ok(number <= parts, `--part=<n>/<parts> is expected, not ${part}`);
	return targets.filter((_, index) => index % parts === number - 1);
}

/**
 * Compares a reader's rows with its baseline.
 * @returns {{added: string[], gone: string[]}}
 */
function compare(rows, baseline) {
	const known = new Set(baseline);
	const now = new Set(rows);
	return {
		added: rows.filter((row) => !known.has(row)),
		gone: baseline.filter((row) => !now.has(row))
	};
}

/** Reads the committed baseline: { reader: [rows] }. */
function readBaseline() {
	return fs.existsSync(BASELINE_PATH) ? JSON.parse(fs.readFileSync(BASELINE_PATH, 'utf8')) : {};
}

async function main(args = process.argv.slice(2)) {
	const flag = (name) => args.find((arg) => arg.startsWith('--' + name + '='))?.split('=')[1];
	for (const arg of args)
		assert.ok(
			/^--(reader|site|only|part|report|ahk|baseline-from)=/.test(arg) ||
				arg === '--update-baseline',
			'Unknown argument ' + arg
		);
	const readerName = flag('reader');
	assert.ok(readerName, '--reader=nvda|voiceover|orca|dry is required');
	// A reader's run on a hosted runner seeds its baseline: the rows of its
	// report, which a new row had to show on two walks to enter, and the
	// committed rows of the targets it did not reach.
	if (flag('baseline-from')) {
		const reports = flag('baseline-from').split(',');
		const walked = Object.assign(
			{},
			...reports.map((file) => JSON.parse(fs.readFileSync(path.resolve(file), 'utf8')))
		);
		const baseline = readBaseline();
		baseline[readerName] = baselineFromReport(walked, baseline[readerName] || []);
		fs.writeFileSync(BASELINE_PATH, JSON.stringify(baseline, null, '\t') + '\n');
		console.log(
			`screen-reader (${readerName}): baseline seeded with ${baseline[readerName].length} row(s).`
		);
		return;
	}
	const only = flag('only') ? flag('only').split(',') : null;
	const site = flag('site') ? path.resolve(flag('site')) : null;
	const ahk = flag('ahk') || null;
	assert.ok(!ahk || readerName === 'nvda', '--ahk drives the Windows probe, read by NVDA');
	const { reader, browser: engine } = openReader(readerName);
	const playwright = require('playwright');
	const server = await serveStatic(STATIC_ROOT, 0);
	const siteServer = site ? await serveSite(site) : null;
	const origin = 'http://127.0.0.1:' + server.address().port;
	const every = [
		...STUDIO_PAGES.map((page) => ({ kind: 'page', ...page, url: origin + page.path })),
		...WINDOWS.map((window) => ({ kind: 'window', id: 'window/' + window.id, window })),
		...(siteServer
			? require('../../ci/release/site-artifact.cjs').SITE_ROUTES.map((route) => ({
					kind: 'page',
					id: 'site' + route,
					url: 'http://127.0.0.1:' + siteServer.address().port + route,
					ready: 'main'
				}))
			: []),
		...(ahk ? [{ kind: 'native', id: 'native/windows-preview-live-region' }] : [])
	].filter((target) => !only || only.includes(target.id));
	const targets = partOf(every, flag('part'));
	assert.ok(targets.length > 0, 'No target selected');
	const walkedIds = new Set(targets.map((target) => target.id));

	const started = Date.now();
	// The reader first, then the browser: a browser started before the
	// accessibility bus and the reader are up (Orca's AT-SPI registry) is
	// registered late or not at all, and the reader misses its first windows.
	let browser;
	const startBoth = async () => {
		await reader.start();
		try {
			// Screen readers do not read a headless browser.
			browser = await playwright[engine].launch({
				headless: readerName === 'dry',
				args: engine === 'chromium' ? ['--force-renderer-accessibility'] : []
			});
		} catch (error) {
			await reader.stop();
			throw error;
		}
	};
	await startBoth();
	const restartBoth = async () => {
		await browser.close();
		await reader.end();
		await startBoth();
	};
	const results = {};
	const report = {};
	const health = readerHealth(readerName, targets.length);
	const reportFile = flag('report');
	// Written after each target, so a run that stops still leaves its report.
	const writeReport = () => {
		if (reportFile) fs.writeFileSync(reportFile, JSON.stringify(report, null, '\t') + '\n');
	};
	try {
		await provenReader({
			name: readerName,
			restart: restartBoth,
			prove: (start) =>
				readerProof(reader, browser, origin, {
					viewport: VIEWPORT,
					describe: () => {
						const picture = reportFile?.replace(/\.json$/, `-start-${start}.png`);
						report['calibration/start ' + start] = silentState(reader, picture);
						writeReport();
					}
				})
		});
		// Calibrated before the first window, once the reader has read pages:
		// the first page of a fresh browser is the one a reader most often
		// misses.
		let calibration = null;
		const calibrate = async () => {
			if (calibration) return calibration;
			calibration = await liveCalibration(reader, browser, origin);
			report['calibration/live'] = calibration;
			if (!calibration.measurable)
				console.log(
					`  ${readerName}: its transcript held no live-region announcement on the calibration page; live states not measured`
				);
			return calibration;
		};
		for (const target of targets) {
			if (target.kind === 'native') {
				const problems = await nativeLiveRegion(reader, ahk);
				results[target.id] = { live: problems };
				report[target.id] = { problems: results[target.id] };
				console.log(`  ${target.id}: ${problems.length} problem(s)`);
				continue;
			}
			const open = () =>
				target.kind === 'window'
					? openWindow(browser, origin, target.window)
					: openPage(browser, target.url, target.ready);
			const walkOnce = async () => {
				const { context, page } = await open();
				try {
					return await walkTarget(reader, page, target);
				} finally {
					await context.close();
				}
			};
			const begun = Date.now();
			// A reader that loses the browser window (VoiceOver's item chooser
			// missing the web content) is given a fresh window again; a target it
			// still cannot reach is reported, and too many of them fail the run.
			const attempt = async () => {
				let failure = null;
				for (let tries = 0; tries < HARNESS_ATTEMPTS; tries++)
					try {
						return await walkOnce();
					} catch (error) {
						failure = error;
						console.log(`  ${target.id}: attempt ${tries + 1} failed: ${error.message}`);
					}
				throw failure;
			};
			let walked;
			try {
				walked = await attempt();
			} catch (error) {
				report[target.id] = { unreached: error.message };
				writeReport();
				health.missed(target.id, error.message);
				continue;
			}
			health.reached();
			const firstRows = rowsOf({ [target.id]: walked.problems });
			const baseline = new Set(readBaseline()[readerName] || []);
			if (firstRows.some((row) => !baseline.has(row))) {
				// A new row must survive a second walk to count.
				const again = await attempt().catch(() => null);
				if (again) {
					for (const check of Object.keys(walked.problems))
						walked.problems[check] = walked.problems[check].filter((problem) =>
							again.problems[check].includes(problem)
						);
					walked.spoken = Math.max(walked.spoken, again.spoken);
				}
			}
			if (walked.spoken === 0 && readerName !== 'dry')
				throw new Error(
					readerName + ' said nothing on ' + target.id + ': the reader is not reading'
				);
			// Live regions: each fixture state of a window, from a fresh window. A
			// state whose own steps fail with the reader running (a reader in
			// browse mode takes the arrow keys) is reported, not counted. A state
			// that moves the focus races the reader's focus speech against the
			// polite region (Orca said the hotstring editor's « 1 selected » on one
			// of two runs of one commit), so a new row, as for the walk, must come
			// back on a second run of the state to count.
			let liveTexts = 0;
			const liveSkipped = [];
			const known = new Set(readBaseline()[readerName] || []);
			const liveOnce = async (state) => {
				let context = null;
				try {
					let page;
					({ context, page } = await open());
					await reader.toContent(page);
					return await liveTarget(reader, page, state);
				} finally {
					if (context) await context.close();
				}
			};
			if (target.kind === 'window') await calibrate();
			if (target.kind === 'window' && !calibration.measurable)
				for (const state of target.window.states || [])
					liveSkipped.push(
						state.name + ': not measured, the transcript holds no live-region announcement'
					);
			if (target.kind === 'window' && calibration.measurable)
				for (const state of target.window.states || []) {
					try {
						const live = await liveOnce(state);
						liveTexts += live.texts.length;
						const isNew = (problem) =>
							!known.has(target.id + ' | live | ' + state.name + ': ' + problem);
						let problems = live.problems;
						if (problems.some(isNew)) {
							const again = await liveOnce(state);
							problems = problems.filter(
								(problem) => !isNew(problem) || again.problems.includes(problem)
							);
						}
						walked.heard.live.push(state.name + ' ← ' + live.said.join(' | '));
						for (const problem of problems) walked.problems.live.push(state.name + ': ' + problem);
					} catch (error) {
						liveSkipped.push(state.name + ': ' + error.message.split('\n')[0]);
					}
				}
			results[target.id] = walked.problems;
			report[target.id] = {
				seconds: Math.round((Date.now() - begun) / 1000),
				headings: walked.outline.headings.length,
				landmarks: walked.outline.landmarks.length,
				liveTexts,
				liveSkipped,
				problems: walked.problems,
				heard: walked.heard
			};
			writeReport();
			const count = Object.values(walked.problems).reduce((sum, list) => sum + list.length, 0);
			console.log(
				`  ${target.id}: ${walked.outline.headings.length} heading(s), ` +
					`${walked.outline.landmarks.length} landmark(s), ${liveTexts} live text(s), ` +
					`${liveSkipped.length} live state(s) not run, ${count} problem(s), ` +
					`${report[target.id].seconds} s`
			);
		}
	} finally {
		await reader.stop().catch(() => {});
		await browser.close();
		server.close();
		if (siteServer) siteServer.close();
	}
	writeReport();
	for (const line of health.unreached) console.log('  not reached: ' + line);
	const rows = rowsOf(results);
	const seconds = Math.round((Date.now() - started) / 1000);
	if (args.includes('--update-baseline')) {
		assert.ok(!only && !flag('part'), 'A partial walk cannot set the baseline');
		const baseline = readBaseline();
		baseline[readerName] = rows;
		fs.writeFileSync(BASELINE_PATH, JSON.stringify(baseline, null, '\t') + '\n');
		console.log(
			`screen-reader (${readerName}): baseline written, ${rows.length} row(s), ${seconds} s.`
		);
		return;
	}
	const { added, gone } = compare(
		rows,
		(readBaseline()[readerName] || []).filter((row) => walkedIds.has(row.split(' | ')[0]))
	);
	for (const row of gone) console.log('  gone (remove from baseline.json): ' + row);
	for (const row of added) console.log('  NEW: ' + row);
	if (added.length) {
		console.error(
			`screen-reader (${readerName}): ${added.length} new problem(s) in ${targets.length} target(s).`
		);
		process.exitCode = 1;
		return;
	}
	console.log(
		`screen-reader (${readerName}): ${targets.length} target(s) walked, ${rows.length} known row(s), ${seconds} s.`
	);
}

module.exports = {
	CALIBRATION_TEXTS,
	baselineFromReport,
	compare,
	ended,
	liveCalibration,
	partOf,
	rowsOf,
	walkMoves
};

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exit(1);
	});
