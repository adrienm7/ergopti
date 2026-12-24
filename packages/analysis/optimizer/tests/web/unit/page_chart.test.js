// packages/analysis/optimizer/tests/web/unit/page_chart.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Chart Tests
 * DESCRIPTION:
 * Holds the progress chart of a run: which reports become points, the drawing
 * at the width of its box, the same said in words and as a table, and the
 * point under the pointer (a run long enough to thin its points is in
 * page_chart_long.test.js). The test answers for the workers and moves the
 * clock, so every time, score and evaluation is a number it chose.
 *
 * FEATURES & RATIONALE:
 * 1. The box is 684 px wide, so the plot runs from x = 64 to x = 664: 600 px
 *    for the run's seconds.
 * 2. The start's line sits at y = 182 and the best score at y = 16. A best of
 *    116.6 on a start of 100 makes ten pixels a point of the mark.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { fire, openPage, plain, said } = require('../support/optimizer_page.js');

const NBSP = '\u00a0';
const POINTS = `${NBSP}${said('layout_analysis.unit.points')}`;
const SECONDS = `${NBSP}${said('layout_optimizer.unit.seconds')}`;
const WAITING = said('layout_optimizer.chart.waiting');
const BOX_WIDTH = 684;

// ============================
// ======= 1/ A run ===========
// ============================

const pages = new Map();
/** The page a run starts on, one per number of threads (one is left to the page). */
function pageFor(threads) {
	if (!pages.has(threads))
		pages.set(threads, openPage({ workers: true, threads, library: ['azerty', 'qwerty'] }));
	return pages.get(threads);
}

/**
 * Starts a run whose workers the test answers for; one still going fails first.
 * report(mark, evaluations, at?) is a worker's progress without a new layout,
 * so only the chart follows it.
 */
async function startRun({ workers = 1 } = {}) {
	const page = pageFor(workers + 1);
	if (page.fail) page.fail();
	page.document.boxWidth = BOX_WIDTH;
	const before = page.workers.length;
	page.$('lo-run').click();
	await page.clock.advance(0);
	const started = page.workers.slice(before);
	assert.equal(started.length, workers);
	const { request } = started[0].sent[0];
	const { reference } = page.E.analyse(request.start, request.tables, request.analysis).score;
	/** The engine's total that reads as a mark, QWERTY's total reading 100. */
	const total = (mark) => reference * (2 - mark / 100);
	const send = (data, at = 0) => started[at].onmessage({ data });
	page.fail = () => send({ type: 'error', code: '', message: 'the next test starts' });
	page.report = (mark, evaluations, at = 0, startMark = 100) =>
		send(
			{
				type: 'progress',
				progress: {
					restart: at,
					iteration: 1,
					evaluations,
					best: total(mark),
					bestEngine: total(mark),
					startScore: total(startMark)
				},
				layout: null,
				change: null
			},
			at
		);
	page.done = (mark, evaluations, at = 0) =>
		send(
			{
				type: 'done',
				result: {
					method: page.O.DEFAULT_METHOD,
					score: total(mark),
					searchScore: total(mark),
					engineScore: total(mark),
					restart: at,
					evaluations,
					layout: plain(request.start),
					change: { share: 0, count: 0, units: [] }
				}
			},
			at
		);
	return page;
}

/** A text whose numbers are cut to a thousandth of a pixel, float noise aside. */
const rounded = (text) =>
	text.replace(/-?\d+\.\d+/g, (number) => String(Math.round(Number(number) * 1000) / 1000));

/** The drawing: each node as « tag class attributes: text ». */
const drawing = ({ $ }) =>
	$('lo-chart-svg').children.map((node) => {
		const { class: name, ...attributes } = Object.fromEntries(node.attributes);
		const written = Object.entries(attributes).map(([key, value]) => `${key}=${value}`);
		const text = node.textContent ? `: ${node.textContent}` : '';
		return rounded([node.localName, name, ...written].join(' ')) + text;
	});

/** The values written on an axis: the marks end at the axis, the seconds are centred. */
const axis = ({ $ }, anchor) =>
	$('lo-chart-svg')
		.querySelectorAll('.lo-chart-tick')
		.filter((node) => node.getAttribute('text-anchor') === anchor)
		.map((node) => node.textContent);
const marksAxis = (page) => axis(page, 'end');
const secondsAxis = (page) => axis(page, 'middle').map((text) => text.replace(SECONDS, ''));

const line = ({ $ }) =>
	rounded($('lo-chart-svg').querySelector('.lo-chart-line').getAttribute('d'));
const summary = ({ $ }) => $('lo-chart-summary').textContent;
const summed = (best, at, gain, rate) =>
	said('layout_optimizer.chart.summary', {
		best,
		at: `${at}${SECONDS}`,
		gain: `${gain}${POINTS}`,
		rate
	});

/** The table's rows: [seconds, mark, gain], their units checked and cut. */
const rows = ({ $ }) =>
	$('lo-chart-rows').children.map((row) => {
		assert.deepEqual(
			row.children.map((cell) => cell.className),
			['lo-num', 'lo-num la-cell-mark', 'lo-num']
		);
		const [at, mark, gain] = row.children.map((cell) => cell.textContent);
		assert.ok(at.endsWith(SECONDS) && gain.endsWith(POINTS));
		return [at.slice(0, -SECONDS.length), mark, gain.slice(0, -POINTS.length)];
	});

// ============================
// ======= 2/ The drawing =====
// ============================

test('the chart waits in words, at the width of its box, until a first report', async () => {
	assert.equal(pageFor(2).$('lo-chart').hidden, true);
	const page = await startRun();
	assert.equal(page.$('lo-chart').hidden, false);
	assert.equal(page.$('lo-chart-svg').getAttribute('viewBox'), '0 0 684 240');
	assert.deepEqual(drawing(page), []);
	assert.equal(summary(page), WAITING);
	assert.deepEqual(rows(page), []);
});

test('a step line climbs from the start, over its area, between two labelled axes', async () => {
	const page = await startRun();
	await page.clock.advance(1000);
	page.report(108.3, 100);
	await page.clock.advance(3000);
	page.report(116.6, 400);
	const seconds = (value) => `: ${value}${SECONDS}`;
	assert.deepEqual(drawing(page), [
		'line lo-chart-grid x1=64 x2=664 y1=182 y2=182',
		'text lo-chart-tick x=56 y=186 text-anchor=end: 100',
		'line lo-chart-grid x1=64 x2=664 y1=82 y2=82',
		'text lo-chart-tick x=56 y=86 text-anchor=end: 110',
		`text lo-chart-tick x=64 y=228 text-anchor=middle${seconds(0)}`,
		`text lo-chart-tick x=364 y=228 text-anchor=middle${seconds(2)}`,
		`text lo-chart-tick x=664 y=228 text-anchor=middle${seconds(4)}`,
		'line lo-chart-axis x1=64 x2=664 y1=206 y2=206',
		'line lo-chart-start x1=64 x2=664 y1=182 y2=182',
		`text lo-chart-label x=664 y=198 text-anchor=end: ${said('layout_optimizer.result.start')}`,
		'path lo-chart-area d=M 64 182 H 214 V 99 H 664 V 16 H 664 V 182 Z',
		'path lo-chart-line d=M 64 182 H 214 V 99 H 664 V 16',
		'circle lo-chart-dot cx=664 cy=16 r=5'
	]);
});

test('a best below the start is drawn under its line', async () => {
	const page = await startRun();
	await page.clock.advance(2000);
	page.report(83.4, 100);
	assert.equal(line(page), 'M 64 16 H 664 V 182');
	assert.deepEqual(marksAxis(page), ['90', '100']);
	assert.equal(summary(page), summed('83.40', '2.0', '-16.60', '50'));
});

test('a chart in a box not laid out yet is drawn 640 wide', async () => {
	const page = await startRun();
	page.document.boxWidth = 0;
	await page.clock.advance(1000);
	page.report(110, 100);
	assert.equal(page.$('lo-chart-svg').getAttribute('viewBox'), '0 0 640 240');
	assert.equal(line(page), 'M 64 182 H 620 V 16');
});

test('the axes step by 1, 2 or 5 times a power of ten, with the digits a step needs', async () => {
	const page = await startRun();
	// No gain yet: the plot spans 214 / 166 of a mark around the start.
	page.report(100, 0);
	assert.deepEqual(marksAxis(page), ['100.0', '100.5', '101.0']);
	assert.deepEqual(secondsAxis(page), ['0.0', '0.5', '1.0']);
	const seen = [];
	let now = 0;
	for (const at of [3, 6, 7, 15, 21, 30, 40]) {
		await page.clock.advance((at - now) * 1000);
		now = at;
		page.report(100, 0);
		seen.push([at, secondsAxis(page).join(' ')]);
	}
	assert.deepEqual(seen, [
		[3, '0 1 2 3'],
		[6, '0 2 4 6'],
		[7, '0 5'],
		[15, '0 5 10 15'],
		[21, '0 10 20'],
		[30, '0 10 20 30'],
		[40, '0 20 40']
	]);
});

test('a gain of hundredths gets marks of two decimals', async () => {
	const page = await startRun();
	await page.clock.advance(1000);
	page.report(100.083, 10);
	// The plot spans 99.988 to 100.095.
	assert.deepEqual(marksAxis(page), ['100.00', '100.05']);
});

// ============================
// ======= 3/ The points ======
// ============================

test('a best that holds adds a point a second, a better one adds its own at once', async () => {
	const page = await startRun();
	const steps = [
		[0, 100],
		[500, 100],
		[499, 100],
		[1, 100],
		[100, 104],
		[999, 104],
		[1, 104]
	];
	for (const [wait, mark] of steps) {
		await page.clock.advance(wait);
		page.report(mark, 10);
	}
	assert.deepEqual(rows(page), [
		['0.0', '100.00', '0.00'],
		['1.0', '100.00', '0.00'],
		['1.1', '104.00', '+4.00'],
		['2.1', '104.00', '+4.00']
	]);
});

test('the end of a run is a point, however soon after the last', async () => {
	const page = await startRun();
	await page.clock.advance(1000);
	page.report(104, 10);
	await page.clock.advance(100);
	page.done(104, 22);
	assert.deepEqual(rows(page), [
		['1.0', '104.00', '+4.00'],
		['1.1', '104.00', '+4.00']
	]);
	// The best came at 1 s; 22 evaluations in 1.1 s.
	assert.equal(summary(page), summed('104.00', '1.0', '+4.00', '20'));
});

test('a run that ends before any report leaves the chart waiting', async () => {
	const page = await startRun();
	page.done(104, 20);
	assert.equal(summary(page), WAITING);
	assert.deepEqual(drawing(page), []);
});

test('a new run empties the chart of the run before', async () => {
	const page = await startRun();
	await page.clock.advance(1000);
	page.report(104, 10);
	page.done(104, 20);
	assert.notDeepEqual(rows(page), []);
	await startRun();
	assert.deepEqual(drawing(page), []);
	assert.equal(summary(page), WAITING);
	assert.deepEqual(rows(page), []);
});

test('several workers make one line: the best of those that reported', async () => {
	const page = await startRun({ workers: 2 });
	await page.clock.advance(1000);
	page.report(108, 100, 1);
	await page.clock.advance(1000);
	page.report(103, 300, 0);
	await page.clock.advance(1000);
	page.report(110, 500, 0);
	assert.deepEqual(rows(page), [
		['1.0', '108.00', '+8.00'],
		['2.0', '108.00', '+8.00'],
		['3.0', '110.00', '+10.00']
	]);
	// 500 + 100 evaluations in three seconds.
	assert.equal(summary(page), summed('110.00', '3.0', '+10.00', '200'));
});

test('the start stays the one first reported', async () => {
	const page = await startRun();
	await page.clock.advance(1000);
	page.report(104, 10);
	await page.clock.advance(1000);
	page.report(106, 20, 0, 90);
	assert.equal(summary(page), summed('106.00', '2.0', '+6.00', '10'));
});

// ============================
// ======= 4/ In words ========
// ============================

test('the summary says when the best came, not when it was last seen', async () => {
	const page = await startRun();
	for (const [mark, evaluations] of [
		[104, 100],
		[107.5, 200],
		[107.5, 300],
		[107.5, 1000]
	]) {
		await page.clock.advance(1000);
		page.report(mark, evaluations);
	}
	assert.equal(summary(page), summed('107.50', '2.0', '+7.50', '250'));
});

test('a report at the very start gives no rate rather than an endless one', async () => {
	const page = await startRun();
	page.report(104, 300);
	assert.equal(summary(page), summed('104.00', '0.0', '+4.00', '0'));
});

test('the table keeps a dozen points at most between the first and the last', async () => {
	const page = await startRun();
	const add = async (count) => {
		for (let i = 0; i < count; i++) {
			await page.clock.advance(1000);
			page.report(100, 10);
		}
		return rows(page).map(([at]) => Number(at));
	};
	assert.deepEqual(await add(12), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]);
	assert.deepEqual(await add(1), [1, 3, 5, 7, 9, 11, 13]);
	assert.deepEqual(await add(1), [1, 3, 5, 7, 9, 11, 13, 14]);
});

// ============================
// ======= 5/ The pointer =====
// ============================

/** Lays the drawing out on screen, then moves the pointer over it. */
function point(page, clientX, box = { left: 0, width: BOX_WIDTH }) {
	const node = page.$('lo-chart-svg');
	node.getBoundingClientRect = () => ({ top: 0, height: 240, ...box });
	fire(node, 'pointermove', { clientX });
	delete node.getBoundingClientRect;
}
const guides = (page) =>
	page
		.$('lo-chart-svg')
		.querySelectorAll('.lo-chart-guide')
		.map((node) => ['x1', 'x2', 'y1', 'y2'].map((name) => Number(node.getAttribute(name))));
/** The words beside the point and where they sit, or null when none are shown. */
function tip({ $ }) {
	const node = $('lo-chart-tip');
	if (node.hidden) return null;
	return [node.textContent, rounded(node.style.left), rounded(node.style.top)];
}

/** A run of two points: 108.3 at 1 s (x = 214, y = 99), 116.6 at 4 s (x = 664, y = 16). */
async function twoPoints() {
	const page = await startRun();
	await page.clock.advance(1000);
	page.report(108.3, 100);
	await page.clock.advance(3000);
	page.report(116.6, 400);
	return page;
}
const FIRST = [`1.0${SECONDS} · 108.30`, `${rounded(String((214 / 684) * 100))}%`, '41.25%'];
const LAST = [`4.0${SECONDS} · 116.60`, `${rounded(String((664 / 684) * 100))}%`, '6.667%'];

test('the pointer shows the last point it has passed, on one guide line', async () => {
	const page = await twoPoints();
	assert.equal(tip(page), null);
	point(page, 300);
	assert.deepEqual(tip(page), FIRST);
	assert.deepEqual(guides(page), [[214, 214, 16, 206]]);
	point(page, 664);
	assert.deepEqual(tip(page), LAST);
	assert.deepEqual(guides(page), [[664, 664, 16, 206]]);
	point(page, 663);
	assert.deepEqual(tip(page), FIRST);
	// Before the first point, that point.
	point(page, 10);
	assert.deepEqual(tip(page), FIRST);
	assert.equal(guides(page).length, 1);
});

test('the pointer is read where the drawing is, at the size it is shown', async () => {
	const page = await twoPoints();
	// Shown at half its size, 100 px from the left: x = 664 is at 432.
	const box = { left: 100, width: BOX_WIDTH / 2 };
	point(page, 431, box);
	assert.deepEqual(tip(page), FIRST);
	point(page, 433, box);
	assert.deepEqual(tip(page), LAST);
});

test('the point under the pointer goes when the pointer leaves', async () => {
	const page = await twoPoints();
	point(page, 300);
	fire(page.$('lo-chart-svg'), 'pointerleave');
	assert.equal(tip(page), null);
	assert.deepEqual(guides(page), []);
	fire(page.$('lo-chart-svg'), 'pointerleave');
	assert.equal(tip(page), null);
});

test('a new point redraws the chart without the one under the pointer', async () => {
	const page = await twoPoints();
	point(page, 300);
	await page.clock.advance(1000);
	page.report(116.6, 500);
	assert.equal(tip(page), null);
	assert.deepEqual(guides(page), []);
});

test('nothing is pointed at without a point, or on a drawing not shown', async () => {
	const fresh = openPage({ workers: true, library: ['azerty', 'qwerty'] });
	point(fresh, 300);
	assert.equal(tip(fresh), null);
	const waiting = await startRun();
	point(waiting, 300);
	assert.equal(tip(waiting), null);
	const page = await twoPoints();
	point(page, 300, { left: 0, width: 0 });
	assert.equal(tip(page), null);
	assert.deepEqual(guides(page), []);
});
