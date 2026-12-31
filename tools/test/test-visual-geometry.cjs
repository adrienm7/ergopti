// tools/test/test-visual-geometry.cjs

/**
 * ==============================================================================
 * MODULE: Visual Geometry Gate Contract
 * DESCRIPTION:
 * The visual geometry gate (browser/visual-geometry.playwright.cjs) opens a
 * browser in CI; this check runs everywhere, without one, and proves what a
 * passing walk cannot: every rule has its planted page, a defect seen in many
 * renderings is one row, a new defect and a fixed one both fail, an exception
 * that excuses nothing is told, the list of what is left names screens that
 * are walked and rules that exist, and every exception written in the source
 * names its rule and gives a reason.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { readArguments, readLeft } = require('./browser/visual-geometry.playwright.cjs');
const { WINDOWS } = require('./browser/app-windows-fixtures.cjs');
const { AUDITED_ROUTES } = require('./browser/site-accessibility.playwright.cjs');
const { RULES } = require('./lib/visual-geometry/index.cjs');
const { PROOFS, ruleOf } = require('./lib/visual-geometry/proofs.cjs');
const { dropReplacedNavigations, loadSitePage, settleRequests } = require('./lib/site-visit.cjs');
const { LANGUAGES, TEXT_CHECKS } = require('./lib/visual-geometry/views.cjs');
const { addressesIn, dealViews, together } = require('./lib/visual-geometry/walks.cjs');
const {
	REPEATED,
	collector,
	compareWithList,
	listOf
} = require('./lib/visual-geometry/findings.cjs');

const ALL_RULES = [...RULES, ...TEXT_CHECKS];
const INTENDED = 'data-geometry-intended';

const finding = (over = {}) => ({
	rule: 'shared-edge',
	element: 'details#help',
	region: 'page',
	text: 'How it works',
	detail: 'starts 22 px beside « header »',
	boxes: [],
	...over
});
const seenIn = (view, over = {}) => ({
	screen: 'layout_optimizer',
	state: 'loaded',
	language: 'fr',
	view,
	...over
});

function checkProofs() {
	const proven = new Set(Object.keys(PROOFS).map(ruleOf));
	assert.deepEqual([...proven].sort(), [...RULES].sort(), 'A planted page for every rule');
	for (const [rule, { bad, good }] of Object.entries(PROOFS))
		assert.notEqual(bad, good, rule + ' plants a defect');
}

function checkGathering() {
	const defects = collector();
	const first = defects.add(seenIn('computer'), { found: [finding()], excuses: [] });
	const again = defects.add(seenIn('phone', { language: 'de' }), {
		found: [finding({ detail: 'starts 20 px beside « header »', text: 'So geht es' })],
		excuses: []
	});
	assert.equal(first.length, 1, 'A defect is told the first time');
	assert.equal(again.length, 0, 'and not again in another language and size');
	assert.deepEqual(defects.rows()[0].seen, ['loaded/fr/computer', 'loaded/de/phone']);
	defects.add(seenIn('phone', { screen: '/learn' }), {
		found: [finding({ region: 'header' })],
		excuses: []
	});
	defects.add(seenIn('phone', { screen: '/compare' }), {
		found: [finding({ region: 'header' })],
		excuses: []
	});
	const screens = defects.rows().map((row) => row.screen);
	assert.deepEqual(screens, ['layout_optimizer', REPEATED.header], 'The site bar is one screen');
}

function checkExcuses() {
	const defects = collector();
	const id = 'two-looks|select#move';
	defects.add(seenIn('computer'), { found: [], excuses: [{ id, used: false }] });
	assert.deepEqual(defects.staleExcuses(), ['layout_optimizer | ' + id], 'Of no use so far');
	defects.add(seenIn('phone'), { found: [], excuses: [{ id, used: true }] });
	defects.add(seenIn('tablet'), { found: [], excuses: [{ id, used: false }] });
	assert.deepEqual(defects.staleExcuses(), [], 'Of use in one view is of use');
}

function checkList() {
	const defects = collector();
	defects.add(seenIn('computer'), { found: [finding()], excuses: [] });
	const rows = defects.rows();
	const left = listOf(rows);
	assert.deepEqual(left, { layout_optimizer: ['shared-edge | details#help'] });
	assert.deepEqual(compareWithList(rows, left), { added: [], fixed: [] });
	assert.deepEqual(compareWithList(rows, {}).added.length, 1, 'A new defect is refused');
	assert.deepEqual(compareWithList([], left).fixed.length, 1, 'A fixed one leaves the list');
}

function checkArguments() {
	const listOfRun = (...args) => readArguments(args).list;
	assert.equal(listOfRun('app'), 'app');
	assert.equal(listOfRun('app', '--language=fr'), null, 'The app is judged in every language');
	assert.equal(listOfRun('app', '--only=changelog'), null);
	assert.equal(listOfRun('site', 'build', '--language=de'), 'site-de');
	assert.equal(listOfRun('site', 'build'), null, 'The site is judged one language at a time');
	assert.equal(listOfRun('app', '--fonts=wide'), null, 'The list is written in the measured fonts');
	assert.throws(() => readArguments(['app', '--fonts=xx']), /Unknown fonts/);
	assert.throws(() => readArguments(['app', '--language=xx']), /Unknown language/);
	assert.throws(() => readArguments(['site']), /site directory/);
}

/** Every page is looked at: the English page of a route and the French one, each once. */
function checkAddresses() {
	const site = fs.mkdtempSync(path.join(os.tmpdir(), 'site-geometry-'));
	try {
		for (const page of ['/fr', '/fr/download/linux']) {
			fs.mkdirSync(path.dirname(path.join(site, page)), { recursive: true });
			fs.writeFileSync(path.join(site, `${page}.html`), '');
		}
		const walked = addressesIn(site, 'fr');
		for (const page of ['/', '/fr', '/download/linux', '/fr/download/linux', '/docs'])
			assert.ok(walked.includes(page), page + ' is walked');
		assert.equal(walked.length, AUDITED_ROUTES.length + 2, 'and no page is walked twice');
		for (const language of ['en', 'de'])
			assert.deepEqual(addressesIn(site, language), [...AUDITED_ROUTES]);
	} finally {
		fs.rmSync(site, { recursive: true, force: true });
	}
}

/** The committed list names only screens that are walked and rules that exist. */
function checkCommittedList() {
	const { lists: left, renderings } = readLeft();
	const parts = ['app', ...Object.keys(LANGUAGES).map((language) => 'site-' + language)];
	assert.deepEqual(Object.keys(left).sort(), parts.sort(), 'One list per judged walk');
	assert.deepEqual(Object.keys(renderings).sort(), parts, 'and the renderings it was judged on');
	for (const count of Object.values(renderings)) assert.ok(count > 0, 'A walk sees something');
	const windows = new Set(WINDOWS.map((target) => target.id));
	const pages = fs.readdirSync(repoPaths.abs('lab.ui'));
	const known = new Set([...windows, ...pages, ...AUDITED_ROUTES, ...Object.values(REPEATED)]);
	for (const [part, screens] of Object.entries(left))
		for (const [screen, entries] of Object.entries(screens)) {
			assert.ok(known.has(screen), `${part}: unknown screen ${screen}`);
			assert.ok(part !== 'app' || windows.has(screen), `${part}: ${screen} is not a window`);
			assert.ok(entries.length > 0, `${part}: ${screen} has nothing left, remove it`);
			for (const entry of entries)
				assert.ok(ALL_RULES.includes(entry.split(' | ')[0]), `${part}, ${screen}: ${entry}`);
		}
}

/** Every exception of the source names a rule and says why. */
function checkWrittenExceptions() {
	const files = execFileSync('git', ['grep', '-l', INTENDED, '--', 'apps', 'packages'], {
		cwd: repoPaths.REPO_ROOT,
		encoding: 'utf8'
	});
	const found = files
		.split('\n')
		.filter(Boolean)
		.flatMap((file) =>
			Array.from(
				// In a page (="…") or in the code that builds one (': '…').
				fs
					.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8')
					.matchAll(/data-geometry-intended(?:="([^"]*)"|':\s*'([^']*)')/g),
				([, inPage, inCode]) => ({ file, written: inPage ?? inCode })
			)
		);
	assert.ok(found.length > 0, 'The search reads the source');
	for (const { file, written } of found)
		for (const part of written.split(';')) {
			const [, rule, reason] = /^\s*([a-z-]+):\s*(\S.*)$/.exec(part) || [];
			assert.ok(ALL_RULES.includes(rule), `${file}: « ${part} » names no rule`);
			assert.ok(reason.split(' ').length > 3, `${file}: « ${part} » gives no reason`);
		}
}

/** A walk waits for its page while requests move, and fails when none does. */
async function checkSettling() {
	const page = {};
	const ask = (name, { on = page, gone = false } = {}) => ({
		url: () => name,
		isNavigationRequest: () => false,
		frame: () => ({ page: () => on, isDetached: () => gone, url: () => '' })
	});
	const limits = { quietMs: 60, stallMs: 400 };
	const slow = new Set([ask('0')]);
	// Each request ends well before a stall; together they last longer than one.
	let count = 0;
	const feed = setInterval(() => {
		slow.clear();
		if (++count < 7) slow.add(ask(String(count)));
		else clearInterval(feed);
	}, 120);
	const begun = Date.now();
	await settleRequests(page, slow, limits);
	assert.ok(Date.now() - begun > limits.stallMs, 'A slow page that moves is waited for');
	const others = [ask('another page', { on: {} }), ask('a removed frame', { gone: true })];
	await settleRequests(page, new Set(others), limits);
	await assert.rejects(
		() => settleRequests(page, new Set([ask('stuck.js')]), limits),
		/No request moved .*stuck\.js/
	);
	// A pressed link was still leaving when the page was opened again: its request
	// never ends, and only the page's own newer navigation counts.
	const frame = { page: () => page, isDetached: () => false, url: () => '/lab/comparer' };
	page.mainFrame = () => frame;
	const leaving = (name) => ({
		url: () => name,
		isNavigationRequest: () => true,
		frame: () => frame
	});
	const [pressed, shown, script] = [
		leaving('/lab/optimiser'),
		leaving('/lab/comparer'),
		ask('a.js')
	];
	const inflight = new Set([pressed, shown, script]);
	dropReplacedNavigations(page, inflight, shown);
	assert.deepEqual([...inflight], [shown, script], 'Only the replaced navigation is forgotten');
}

for (const check of [
	checkProofs,
	checkGathering,
	checkExcuses,
	checkList,
	checkArguments,
	checkAddresses,
	checkCommittedList,
	checkWrittenExceptions,
	checkDealtViews
])
	check();
/** A page that never answers fails its walk by name instead of holding it. */
const checkFrozenPage = () =>
	assert.rejects(
		() => together([{ route: '/frozen', language: 'en' }], 1, () => new Promise(() => {}), 50),
		/Walk of \/frozen, en: no answer in 50 ms/
	);

/** Each view is looked at once, by whichever worker reaches it first. */
function checkDealtViews() {
	const takes = dealViews();
	const views = [0, 1, 2, 3, 4];
	assert.ok(takes(0, 0), 'the first worker takes the first view');
	const second = views.filter((view) => takes(0, view));
	assert.deepEqual(second, [1, 2, 3, 4], 'the others go on while it is looked at');
	assert.ok(!views.some((view) => takes(0, view)), 'no view is looked at twice');
	assert.ok(takes(1, 0), 'another document of the page has views of its own');
}

/** A page is opened by its own requests: the browser's « networkidle » may never come. */
async function checkOpening() {
	const waits = [];
	const reached = (state) => {
		waits.push(state);
		return state === 'networkidle' ? new Promise(() => {}) : Promise.resolve();
	};
	const page = {
		goto: (_address, { waitUntil }) =>
			reached(waitUntil).then(() => ({ ok: () => true, request: () => null })),
		waitForLoadState: reached,
		locator: () => ({ first: () => ({ waitFor: async () => {} }) }),
		mainFrame: () => null,
		frames: () => [],
		evaluate: async () => {}
	};
	const limitMs = 5000;
	await together(
		[{ route: '/lab', language: 'en' }],
		1,
		() => loadSitePage(page, new Set(), '/lab'),
		limitMs
	);
	assert.deepEqual(waits, ['load']);
}

checkSettling()
	.then(checkOpening)
	.then(checkFrozenPage)
	.then(() =>
		console.log(`Visual geometry: ${ALL_RULES.length} rules, their proofs and the list hold.`)
	)
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
