// packages/analysis/optimizer/tests/web/unit/page_result.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Result Tests
 * DESCRIPTION:
 * Holds what the result view shows of the best layout so far: its marks beside
 * the start's, what the change costs, and the metrics against the start (the boards are in
 * page_result_boards.test.js). The test answers for the worker, so every score
 * is a number it chose. QWERTY is the start: its mark is 100 by definition.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, plain, said } = require('../support/optimizer_page.js');

const NBSP = '\u00a0';
const POINTS = `${NBSP}${said('layout_analysis.unit.points')}`;
const NO_CHANGE = { share: 0, count: 0, units: [] };

// ============================
// ======= 1/ A run ===========
// ============================

const pages = new Map();
/** The page a run starts on: one for every run that asks for no change of the window. */
function pageFor(before) {
	if (!pages.has(before))
		pages.set(
			before,
			openPage({ workers: true, threads: 2, library: ['azerty', 'qwerty'], before })
		);
	return pages.get(before);
}

/** Starts a one-worker run, whose messages the test sends; one still going fails first. */
async function startRun({ start = 'qwerty', keyboard = 'iso', weight = 0, before } = {}) {
	const page = pageFor(before);
	const choose = (id, value) => {
		if (page.$(id).value !== value) change(page.$(id), value);
	};
	if (page.fail) page.fail();
	// Past the pause between two measures, so the start's are shown at once.
	await page.clock.advance(1000);
	choose('lo-start', start);
	choose('lo-keyboard', keyboard);
	choose('lo-change-weight', String(weight));
	page.$('lo-run').click();
	await page.clock.advance(0);
	const worker = page.workers.at(-1);
	const { request } = worker.sent[0];
	page.start = request.start;
	const { reference } = page.E.analyse(request.start, request.tables, request.analysis).score;
	page.reference = reference;
	/** The engine's total that reads as a mark, QWERTY's total reading 100. */
	const total = (mark) => reference * (2 - mark / 100);
	const send = (data) => worker.onmessage({ data });
	page.fail = () => send({ type: 'error', code: '', message: 'the next test starts' });
	page.progress = (mark, layout, moved = NO_CHANGE) =>
		send({
			type: 'progress',
			progress: {
				restart: 0,
				iteration: 1,
				evaluations: 10,
				best: total(mark),
				bestEngine: total(mark),
				startScore: total(100)
			},
			layout,
			change: moved
		});
	page.done = (mark, layout, moved = NO_CHANGE) =>
		send({
			type: 'done',
			result: {
				method: page.O.DEFAULT_METHOD,
				score: total(mark),
				searchScore: total(mark),
				engineScore: total(mark),
				restart: 0,
				evaluations: 20,
				layout,
				change: moved
			}
		});
	return page;
}

/** A copy of a layout with other rows, under the name a run gives its result. */
const withRows = (layout, rows, id = `${layout.id}_optimized`) => ({
	...plain(layout),
	id,
	name: 'Best',
	rows: { ...plain(layout.rows), ...plain(rows) }
});

/** The start with the characters of Q and W traded. */
const tradedQW = ({ start }) => withRows(start, { KeyQ: start.rows.KeyW, KeyW: start.rows.KeyQ });

const texts = (nodes) => nodes.map((node) => node.textContent);

// ============================
// ======= 2/ The marks =======
// ============================

/** The three tiles, and which verdict the change wears. */
const tiles = ({ $ }) => ({
	start: $('lo-score-start').value,
	best: $('lo-score-best').value,
	gain: $('lo-score-gain').value,
	good: $('lo-score-change').classList.contains('lo-tile-good'),
	bad: $('lo-score-change').classList.contains('lo-tile-bad')
});

test('a run opens on the start as its own best, neither gain nor loss', async () => {
	const page = await startRun();
	assert.deepEqual(tiles(page), {
		start: '100.00',
		best: '100.00',
		gain: `0.00${POINTS}`,
		good: false,
		bad: false
	});
});

test('the tiles follow the best mark, a gain as good and a loss as bad', async () => {
	const page = await startRun();
	page.progress(112.5, tradedQW(page));
	assert.deepEqual(tiles(page), {
		start: '100.00',
		best: '112.50',
		gain: `+12.50${POINTS}`,
		good: true,
		bad: false
	});
	page.done(97, tradedQW(page));
	assert.deepEqual(tiles(page), {
		start: '100.00',
		best: '97.00',
		gain: `-3.00${POINTS}`,
		good: false,
		bad: true
	});
});

test('each new best refreshes the answer of the view', async () => {
	const page = await startRun();
	page.progress(112.5, tradedQW(page));
	assert.equal(page.root.querySelector('.answer-figure strong').textContent, '112.5');
});

test('the result opens and downloads once the run has ended, not before', async () => {
	const page = await startRun();
	const disabled = () =>
		['lo-open-editor', 'lo-open-comparer', 'lo-get-download'].map((id) => page.$(id).disabled);
	page.progress(112.5, tradedQW(page));
	assert.deepEqual(disabled(), [true, true, true]);
	page.done(112.5, tradedQW(page));
	assert.deepEqual(disabled(), [false, false, false]);
});

test('the swaps found before are dropped once a run ends, not while it goes', async () => {
	let found;
	const page = await startRun({
		before: (window) => {
			const { mount } = window.LAYOUT_ANALYSIS_SWAPS;
			window.LAYOUT_ANALYSIS_SWAPS.mount = (box, options) => {
				found = options.onFound;
				return mount(box, options);
			};
		}
	});
	const status = () => page.root.querySelector('.la-swaps-status').textContent;
	const title = () => page.root.querySelector('.answer-title').textContent;
	page.$('lo-step-swaps').click();
	page.$('lo-swaps-run').click();
	found({ swaps: [{ keys: ['e', 'k'], gain: 2 }], total: 5 });
	page.progress(112.5, tradedQW(page));
	assert.equal(title(), said('layout_optimizer.answer.swap', { a: 'e', b: 'k' }));
	assert.equal(status(), said('layout_analysis.swaps.preparing'));
	page.done(112.5, tradedQW(page));
	assert.equal(status(), said('layout_analysis.swaps.stale'));
	page.$('lo-step-swaps').click();
	assert.equal(title(), said('layout_optimizer.answer.swaps'));
});

// ============================
// ======= 3/ The trade-off ===
// ============================

/** The facts as [term, value] pairs. */
function facts({ $ }) {
	const nodes = $('lo-tradeoff-facts').children;
	assert.deepEqual(
		nodes.map((node) => node.localName),
		nodes.map((_, i) => (i % 2 === 0 ? 'dt' : 'dd'))
	);
	const words = texts(nodes);
	return words.flatMap((word, i) => (i % 2 === 0 ? [[word, words[i + 1]]] : []));
}

const percent = (value) => said('layout_optimizer.library.percent', { value });

test('the trade-off says the gain, the characters moved and their share', async () => {
	const page = await startRun();
	page.progress(104.25, tradedQW(page), { share: 3.25, count: 12, units: [] });
	assert.deepEqual(facts(page), [
		[said('layout_optimizer.tradeoff.gain'), `+4.25${POINTS}`],
		[said('layout_optimizer.tradeoff.moved'), '12'],
		[said('layout_optimizer.tradeoff.share'), percent('3.3')]
	]);
	assert.equal(page.$('lo-tradeoff-meter').value, 3.25);
});

test('a run that makes changes cost says the penalty its best pays', async () => {
	const page = await startRun({ weight: 2 });
	// Two points of total per % moved: this share costs 5 % of QWERTY's total, 5 marks.
	const share = (-page.reference * 0.05) / 2;
	page.progress(110, tradedQW(page), { share, count: 1, units: [] });
	assert.deepEqual(facts(page)[3], [said('layout_optimizer.tradeoff.penalty'), `-5.00${POINTS}`]);
	assert.equal(facts(page).length, 4);
});

/** The moved characters: each item's words and its bar. */
const movedItems = ({ $ }) =>
	$('lo-tradeoff-list').children.map((item) => {
		assert.equal(item.className, 'lo-tradeoff-item');
		const [chars, bar] = item.children;
		assert.equal(`${chars.localName} ${chars.className}`, 'strong lo-tradeoff-chars');
		assert.equal(`${bar.localName} ${bar.className}`, 'meter lo-tradeoff-bar');
		assert.equal(bar.getAttribute('aria-hidden'), 'true');
		return [chars.textContent, item.textContent, bar.min, bar.value, bar.max];
	});

test('the moved characters are listed with a bar of their share of the most typed', async () => {
	const page = await startRun({ start: 'azerty' });
	const [circumflex, diaeresis] = page.start.rows.BracketLeft;
	page.progress(110, tradedQW(page), {
		share: 9,
		count: 5,
		units: [
			{ cells: ['e', 'E'], share: 6 },
			{ cells: ['é', null], share: 1.5 },
			{ cells: ['-', '-'], share: 1 },
			{ cells: [circumflex, diaeresis], share: 0.5 },
			{ cells: [{ dead: 'unknown' }, null], share: 0 }
		]
	});
	const dead = (name) => said('layout_editor.board.dead_key', { name });
	const line = (words, share, value) => [words, `${words} ${percent(share)} `, '0', value, '6'];
	assert.deepEqual(movedItems(page), [
		line('e E', '6.0', 6),
		line('é', '1.5', 1.5),
		line('-', '1.0', 1),
		line(`${dead('^')} ${dead('¨')}`, '0.5', 0.5),
		line(dead('★'), '0.0', 0)
	]);
});

test('characters the text never types get empty bars, not full ones', async () => {
	const page = await startRun();
	page.progress(110, tradedQW(page), {
		share: 0,
		count: 1,
		units: [{ cells: ['§', null], share: 0 }]
	});
	assert.deepEqual(movedItems(page), [['§', `§ ${percent('0.0')} `, '0', 0, '1']]);
});

test('a best layout that moves nothing says so', async () => {
	const page = await startRun();
	const [item, ...others] = page.$('lo-tradeoff-list').children;
	assert.equal(others.length, 0);
	assert.equal(item.className, 'lo-muted');
	assert.equal(item.textContent, said('layout_optimizer.tradeoff.none'));
});

test('a best layout reported without its change leaves the trade-off as it was', async () => {
	const page = await startRun();
	page.progress(104, tradedQW(page), { share: 3, count: 2, units: [] });
	const before = facts(page);
	page.progress(108, tradedQW(page), null);
	assert.deepEqual(facts(page), before);
	assert.equal(page.$('lo-score-best').value, '108.00');
});

// ============================
// ======= 4/ The metrics =====
// ============================

/** Gives the engine's analysis of some layouts, by id, metrics the test chose. */
const measuring = (chosen) => (window) => {
	const engine = window.LAYOUT_ANALYSIS;
	const { analyse } = engine;
	engine.analyse = (layout, ...rest) => {
		const result = analyse(layout, ...rest);
		return { ...result, metrics: { ...result.metrics, ...chosen[layout.id] } };
	};
};

/** A metrics table: [metric, before, after, change, verdict]. */
const metricRows = (page, id) =>
	page.$(id).children.map((row) => {
		const [name, before, after, cell] = row.children;
		assert.equal(name.localName, 'th');
		for (const node of [before, after, cell]) assert.ok(node.classList.contains('lo-num'));
		const glyph = cell.querySelector('.lo-verdict');
		if (glyph) {
			const good = cell.classList.contains('lo-good');
			assert.equal(cell.classList.contains('lo-bad'), !good);
			assert.equal(glyph.getAttribute('aria-hidden'), 'true');
			assert.equal(cell.querySelector('.lo-sr-only').textContent, ` ${cell.title}`);
		} else assert.equal(cell.className, 'lo-num');
		return [name, before, after, cell].map((node) => node.textContent).concat(cell.title);
	});

test('each metric is told before and after, better or worse in words and by a mark', async () => {
	const values = {
		sfb: [5, 4],
		sfs: [3, 3.5],
		lsb: [2, 2],
		// The smallest change its two decimals show.
		scissors: [0, 0.01],
		redirect: [6, 4.5],
		roll_in: [10, 12],
		roll_out: [8, 7.25],
		alternation: [20, 20],
		home_row: [0, 0.01],
		distance: [0.1, 0],
		finger_imbalance: [9, 6.5],
		hand_imbalance: [1, 2],
		pinky_load: [15, 15],
		shortcut_left: [60, 58],
		simplicity: [70, 75]
	};
	const side = (i) => Object.fromEntries(Object.entries(values).map(([id, pair]) => [id, pair[i]]));
	const page = await startRun({
		before: measuring({ qwerty: side(0), qwerty_optimized: side(1) })
	});
	page.done(110, tradedQW(page));
	const better = said('layout_analysis.details.verdict_better');
	const worse = said('layout_analysis.details.verdict_worse');
	const row = (id, before, after, shown, verdict = '') => [
		said(`layout_analysis.metric.${id}`),
		before,
		after,
		verdict ? `${shown} ${verdict === better ? '▲' : '▼'} ${verdict}` : shown,
		verdict
	];
	const mm = `${NBSP}${said('layout_analysis.unit.mm')}`;
	assert.deepEqual(metricRows(page, 'lo-metrics'), [
		row('sfb', '5.00%', '4.00%', '-1.00%', better),
		row('sfs', '3.00%', '3.50%', '+0.50%', worse),
		row('lsb', '2.00%', '2.00%', '0.00%'),
		row('scissors', '0.00%', '0.01%', '+0.01%', worse),
		row('redirect', '6.00%', '4.50%', '-1.50%', better),
		row('roll_in', '10.00%', '12.00%', '+2.00%', better),
		row('roll_out', '8.00%', '7.25%', '-0.75%', worse),
		row('alternation', '20.00%', '20.00%', '0.00%')
	]);
	assert.deepEqual(metricRows(page, 'lo-metrics-more'), [
		row('home_row', '0.00%', '0.01%', '+0.01%', better),
		row('distance', `0.1${mm}`, `0.0${mm}`, `-0.1${mm}`, better),
		row('finger_imbalance', '9.00%', '6.50%', '-2.50%', better),
		row('hand_imbalance', '1.00%', '2.00%', '+1.00%', worse),
		row('pinky_load', '15.00%', '15.00%', '0.00%'),
		row('shortcut_left', '60.00%', '58.00%', '-2.00%', worse),
		row('simplicity', '70.00%', '75.00%', '+5.00%', better)
	]);
});

test('a change too small for the digits shown gets no verdict', async () => {
	const page = await startRun({
		before: measuring({
			qwerty: { sfb: 5, sfs: 5, roll_in: 5, roll_out: 5 },
			qwerty_optimized: { sfb: 4.996, sfs: 5.004, roll_in: 5.004, roll_out: 4.996 }
		})
	});
	page.done(110, tradedQW(page));
	const verdicts = metricRows(page, 'lo-metrics').map((row) => row[4]);
	assert.deepEqual([verdicts[0], verdicts[1], verdicts[5], verdicts[6]], ['', '', '', '']);
});

test('the metrics are measured again every half second at most, and at the end', async () => {
	const page = await startRun({
		before: measuring({
			qwerty: { sfb: 9 },
			early: { sfb: 1 },
			due: { sfb: 2 },
			soon: { sfb: 3 },
			last: { sfb: 4 }
		})
	});
	const sfb = () => page.$('lo-metrics').children[0].children[2].textContent;
	const best = (id) => ({ ...tradedQW(page), id });
	assert.equal(sfb(), '9.00%');
	await page.clock.advance(499);
	page.progress(101, best('early'));
	assert.equal(sfb(), '9.00%');
	await page.clock.advance(1);
	page.progress(102, best('due'));
	assert.equal(sfb(), '2.00%');
	await page.clock.advance(499);
	page.progress(103, best('soon'));
	assert.equal(sfb(), '2.00%');
	page.done(104, best('last'));
	assert.equal(sfb(), '4.00%');
});
