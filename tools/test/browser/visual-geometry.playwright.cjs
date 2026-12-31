// tools/test/browser/visual-geometry.playwright.cjs

/**
 * ==============================================================================
 * MODULE: Visual Geometry Gate
 * DESCRIPTION:
 * Opens every window of the app and every page of the built site in headless
 * Chromium and measures where things stand: panels of one column that miss
 * their common edge, a radio button above its label, an « i » alone on its
 * line, room kept for nothing, cards spaced or filled unevenly, numbers that
 * do not line up, two looks for one kind of element. No picture is compared:
 * each rule (lib/visual-geometry/page/) states what a reader would call a
 * mistake, and proofs.cjs proves it on a page planted with it before each run.
 * The maintainer asked for it on 2026-12-23, when the Optimiser page shipped
 * with a panel shifted by 30 px that no test had seen.
 *
 * FEATURES & RATIONALE:
 * 1. A departure made on purpose is written in the page's own source with its
 *    reason (report.js), never tolerated here; one that excuses nothing any
 *    more fails.
 * 2. What is left to fix is listed by screen in visual-geometry-left.json. A
 *    defect missing from the list fails, and so does a listed defect that is
 *    gone: the list can only shrink (--shrink rewrites it, and refuses while
 *    a new defect exists).
 *
 * Usage: visual-geometry.playwright.cjs app|site [site-directory base-path]
 * [--only=screen,…] [--language=fr,…] [--report=file.json] [--shots=folder]
 * [--fonts=wide] [--shrink]. The app is judged in every language at once, the site in one
 * (--language=fr); any other run prints without comparing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { name } = require('../../lib/product/products.cjs');
const { SETS, proveFonts, withMeasuredFonts } = require('../lib/measured-fonts.cjs');
const { LANGUAGES, measureDocument } = require('../lib/visual-geometry/views.cjs');
const { checkClosedPanels } = require('./site-reading-check.cjs');
const { proveRules } = require('../lib/visual-geometry/proofs.cjs');
const { walkApp, walkSite } = require('../lib/visual-geometry/walks.cjs');
const {
	collector,
	compareWithList,
	listOf,
	nameOf
} = require('../lib/visual-geometry/findings.cjs');
const { shoot } = require('../lib/visual-geometry/shots.cjs');

const LEFT_PATH = path.join(__dirname, 'visual-geometry-left.json');
// The addresses of the app's pages hold its name: the list keeps a placeholder,
// so renaming the app does not rewrite it.
const APP_ROUTE = `/${name('app', 'route')}/`;
const APP_ROUTE_IN_LIST = '/{app.route}/';
// Each rendering waits little and lays out a lot: one worker per core of a
// hosted runner.
const WORKERS = 4;
const SLOWEST = 8;

/**
 * The list a run is judged by: the app's, or the site's in the one language it
 * walked (CI walks them side by side); none for a run of some screens only
 * or in other fonts.
 */
function listName(part, { only, fonts, language = '' }) {
	if (only || fonts || (part === 'app') === Boolean(language) || language.includes(','))
		return null;
	return language ? `${part}-${language}` : part;
}

function readArguments(args) {
	const flags = Object.fromEntries(
		args
			.filter((arg) => arg.startsWith('--'))
			.map((arg) => {
				const [, name, value] = /^--([a-z]+)(?:=(.*))?$/.exec(arg) || [];
				assert.ok(
					['only', 'language', 'fonts', 'report', 'shots', 'shrink'].includes(name),
					'Unknown argument ' + arg
				);
				return [name, value ?? true];
			})
	);
	const [part, site, basePath = ''] = args.filter((arg) => !arg.startsWith('--'));
	assert.ok(part === 'app' || part === 'site', 'Expected app or site');
	assert.equal(part === 'site', site !== undefined, 'Expected a site directory for « site » alone');
	const languages = flags.language ? flags.language.split(',') : Object.keys(LANGUAGES);
	for (const language of languages)
		assert.ok(Object.hasOwn(LANGUAGES, language), 'Unknown language ' + language);
	const { fonts = 'measured' } = flags;
	assert.ok(Object.hasOwn(SETS, fonts), 'Unknown fonts ' + fonts);
	return {
		part,
		fonts,
		site: site && path.resolve(site),
		basePath,
		languages,
		only: flags.only ? flags.only.split(',') : null,
		list: listName(part, flags),
		report: flags.report,
		shots: flags.shots,
		shrink: Boolean(flags.shrink)
	};
}

/** Walks one part of the product in an open browser and gathers its defects. */
async function measure(options, browser) {
	const defects = collector();
	let renderings = 0;
	await proveFonts(browser, options.fonts);
	await proveRules(browser);
	await checkClosedPanels(browser);
	const walk = options.part === 'app' ? walkApp : walkSite;
	const times = await walk({ ...options, browser, workers: WORKERS }, async (rendering) => {
		renderings++;
		const added = defects.add(rendering, await measureDocument(rendering.frame));
		if (options.shots) await shoot(rendering, added, options.shots);
	});
	return { defects, renderings, times };
}

/** Opens a browser with the same fonts on every Linux host while a function uses it. */
function withBrowser(chromium, fonts, use) {
	return withMeasuredFonts(async (env) => {
		const executablePath = process.env.CHROMIUM_EXECUTABLE;
		const browser = await chromium.launch({ env, ...(executablePath && { executablePath }) });
		try {
			return await use(browser);
		} finally {
			await browser.close();
		}
	}, fonts);
}

const describeRow = (row) =>
	`${nameOf(row)}\n      ${row.detail}${row.text ? ` « ${row.text} »` : ''}\n      in ${row.seen.slice(0, 4).join(', ')}${row.seen.length > 4 ? ` and ${row.seen.length - 4} more` : ''}`;

/** The committed list of what is left to fix, with the app's name filled in. */
const readLeft = () =>
	JSON.parse(fs.readFileSync(LEFT_PATH, 'utf8').replaceAll(APP_ROUTE_IN_LIST, APP_ROUTE));

/** Writes the list of what is left to fix, the app's name taken out. */
const writeLeft = (left) =>
	fs.writeFileSync(
		LEFT_PATH,
		JSON.stringify(left, null, '\t').replaceAll(APP_ROUTE, APP_ROUTE_IN_LIST) + '\n'
	);

/**
 * Compares with the committed list; with --shrink, rewrites it when nothing is
 * new. A walk that saw fewer renderings than the list was written from is
 * refused too: a tab it no longer reaches would read as a defect fixed.
 */
function judge({ rows, stale, renderings }, { list, shrink }) {
	const left = readLeft();
	const { added, fixed } = compareWithList(rows, left.lists[list]);
	for (const row of rows.filter((each) => added.includes(nameOf(each))))
		console.error('  new: ' + describeRow(row));
	for (const name of stale) console.error('  exception that excuses nothing: ' + name);
	assert.deepEqual(
		added,
		[],
		'New visual defects; fix them, the list of what is left only shrinks'
	);
	assert.deepEqual(stale, [], 'Remove the exceptions that excuse nothing');
	if (shrink) {
		left.lists[list] = listOf(rows);
		left.renderings[list] = renderings;
		writeLeft(left);
		return;
	}
	const least = left.renderings[list];
	assert.ok(
		renderings >= least,
		`Only ${renderings} renderings of ${least}: a view was not reached; if it is gone, use --shrink`
	);
	assert.deepEqual(fixed, [], 'Fixed: remove them from the list with --shrink');
}

async function main(args = process.argv.slice(2)) {
	const options = readArguments(args);
	const started = Date.now();
	const { defects, renderings, times } = await withBrowser(
		require('playwright').chromium,
		options.fonts,
		(browser) => measure(options, browser)
	);
	const rows = defects.rows();
	const seconds = ((Date.now() - started) / 1000).toFixed(0);
	const total = `${rows.length} defect(s) in ${renderings} renderings (${seconds} s)`;
	// The slowest jobs, so a screen that slows the gate shows itself.
	for (const { job, ms } of times.sort((a, b) => b.ms - a.ms).slice(0, SLOWEST))
		console.log(`  slowest: ${job} ${(ms / 1000).toFixed(1)} s`);
	if (options.report) fs.writeFileSync(options.report, JSON.stringify(rows, null, '\t') + '\n');
	if (!options.list) {
		for (const row of rows) console.log('  ' + describeRow(row));
		console.log(`Visual geometry, partial: ${total}.`);
		return;
	}
	console.log(`Visual geometry of the ${options.part}: ${total}.`);
	judge({ rows, stale: defects.staleExcuses(), renderings }, options);
}

module.exports = { main, readArguments, readLeft };
if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
