// tools/test/analyzer-comparer/heatmap-tables.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Heat Choices and Key Tables
 * DESCRIPTION:
 * The lists of what a heat map can show, the heaviest key groups, the sortable
 * table heads, the figures scored again after a new weight and the tap-hold
 * table of a layout that holds levels.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { dom } = require('../lib/comparer-mount.cjs');
const { say, run } = require('./heatmap-fixtures.cjs');

// A layout of four letter keys and two dead keys, one of them typing nothing alone.
const MINI = {
	id: 'mini',
	name: 'Mini',
	rows: {
		KeyA: ['a', 'A', null, null],
		KeyS: ['s', 'S', null, null],
		KeyD: [{ dead: 'x' }, null, null, null],
		KeyF: [{ dead: 'y' }, null, null, null],
		AltRight: ['é', 'É', null, null]
	},
	dead: { x: { a: 'á' }, y: { ' ': '¨', a: 'ä' } }
};

/** QWERTY with F holding a « nav » level when held, typing when tapped. */
function tapHoldLayout(qwerty) {
	const rows = {};
	for (const [code, row] of Object.entries(qwerty.rows)) rows[code] = row.concat([null]);
	rows.KeyU[4] = 'é';
	rows.KeyS[4] = 'è';
	return {
		id: 'tap_hold',
		name: 'Holds',
		rows,
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'altgr', hold: ['altgr'] },
			{ id: 'shift_altgr', shift: true, hold: ['altgr'] },
			{ id: 'nav', hold: ['nav'] }
		],
		modifiers: {
			altgr: { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
			nav: { label: 'Nav', tap_keys: ['KeyF'], for_left_hand: ['KeyF'], for_right_hand: ['KeyF'] }
		}
	};
}

// The engine's tap-hold report as it is, and how often the page asked for it.
const real = {};
const calls = { tapHoldReport: 0 };

/** Counts the reports, to tell a kept one from one computed again. */
function countReports({ E }) {
	real.tapHoldReport = E.tapHoldReport;
	E.tapHoldReport = (...args) => {
		calls.tapHoldReport++;
		return real.tapHoldReport(...args);
	};
	assert.notEqual(E.tapHoldReport, real.tapHoldReport);
}

/** The lists, filled with what the reader saved. */
async function choices(t) {
	const { page, E, options, optionWords } = t;
	const $ = page.$;
	// ====================================
	// ======= The choices offered ========
	// ====================================

	const heatChoices = ['presses', 'score'].concat(
		E.KEY_COST_METRICS,
		E.KEY_GAINS,
		E.KEY_INFO_METRICS
	);
	const heatWords = heatChoices.map((id) =>
		id === 'presses'
			? say('layout_analysis.heat.presses')
			: id === 'score'
				? say('layout_analysis.panel.heat.score')
				: say(`layout_analysis.metric.${id}`)
	);
	for (const id of ['la-heat-metric', 'la-heats-metric']) {
		assert.deepEqual(options(id), heatChoices, id);
		assert.deepEqual(optionWords(id), heatWords, id);
		assert.equal($(id).value, 'presses', id);
	}
	assert.deepEqual(options('la-heats-count'), ['2', '4', '6', '9', '12']);
	assert.deepEqual(optionWords('la-heats-count'), ['2', '4', '6', '9', '12']);
	assert.equal($('la-heats-count').value, '4');
	assert.equal($('la-heats-shared').checked, true);
	assert.deepEqual(options('la-worst-event'), E.KEY_EVENTS);
	assert.deepEqual(
		optionWords('la-worst-event'),
		E.KEY_EVENTS.map((id) => say(`layout_analysis.metric.${id}`))
	);
	assert.equal($('la-worst-event').value, E.KEY_EVENTS[0]);
	assert.deepEqual(options('la-matrix-by'), ['count', 'points']);
	assert.deepEqual(optionWords('la-matrix-by'), [
		say('layout_analysis.matrix.by_count'),
		say('layout_analysis.matrix.by_points')
	]);
	assert.equal($('la-matrix-by').value, 'points');
}

/** The heaviest key groups of an event. */
async function worstGroups(t) {
	const { page, E, INFO, library, result, context, tableRows, options } = t;
	const $ = page.$;
	const measure = (value, digits, unit) => INFO.measure(value, digits, unit);
	const layout = (id) => (id === 'mini' ? MINI : library(id));
	// ================================
	// ======= The worst groups =======
	// ================================

	page.comparer.compare([MINI]);
	await page.settle();
	await page.choose('la-frame-main', 'qwerty');
	await page.openView('chains');
	const detail = (id) =>
		E.analyse(layout(id), context().tablesOf(result(id)), {
			keyboard: context().keyboard,
			keyGroups: true
		});
	const head = () => [...$('la-worst').querySelectorAll('th')];
	assert.deepEqual(
		head().map((th) => [th.textContent, th.scope]),
		[
			[say('layout_analysis.worst.keys'), 'col'],
			[say('layout_analysis.worst.count'), 'col'],
			[say('layout_analysis.worst.share'), 'col']
		]
	);
	const charOf = (id, code) => (code === 'Space' ? '␣' : layout(id).rows[code][0]);
	const expected = (id, metric) =>
		detail(id).topGroups[metric].map((group) => [
			group.keys.map((code) => charOf(id, code)).join(' '),
			measure(group.count, 0, say('layout_analysis.unit.times')),
			measure(group.share, 2, '%')
		]);
	const first = E.KEY_EVENTS.find((id) => detail('qwerty').topGroups[id].length > 1);
	await page.choose('la-worst-event', first);
	assert.deepEqual(tableRows('la-worst'), expected('qwerty', first));
	assert.equal($('la-worst').querySelector('tbody td').className, 'la-keys');

	// An event no group of the layout takes part in says so across the table.
	await page.choose('la-frame-main', 'mini');
	const empty = E.KEY_EVENTS.find((id) => detail('mini').topGroups[id].length === 0);
	assert.ok(empty);
	await page.choose('la-worst-event', empty);
	assert.deepEqual(tableRows('la-worst'), [[say('layout_analysis.worst.none')]]);
	const none = $('la-worst').querySelector('tbody td');
	assert.equal(none.colSpan, 3);
	assert.equal(none.className, 'la-muted');

	// The chosen event survives the lists being filled again in new words.
	page.document.dispatchEvent(new dom.Event('i18n:applied'));
	await page.settle();
	assert.equal($('la-worst-event').value, empty);
	assert.deepEqual(options('la-worst-event'), E.KEY_EVENTS);
}

/** The sort buttons of two kinds of table, and a new weight. */
async function tableHeads(t) {
	const { page, tableRows } = t;
	const $ = page.$;
	// ====================================
	// ======= Sortable table heads =======
	// ====================================

	await page.choose('la-frame-main', 'qwerty');
	const header = (table, key) => $(table).querySelector(`button[data-sort="${key}"]`);
	const sorted = (table) =>
		[...$(table).querySelectorAll('th[aria-sort]')].map((th) => [
			th.querySelector('button').dataset.sort,
			th.getAttribute('aria-sort')
		]);
	const focused = (table, key) => assert.equal(page.document.activeElement, header(table, key));
	assert.deepEqual(sorted('la-matrix-pairs'), [['count', 'descending']]);
	for (const th of $('la-matrix-pairs').querySelectorAll('thead th')) {
		assert.ok(th.classList.contains('la-sortable'));
		assert.equal(th.scope, 'col');
		assert.equal(th.querySelector('button').type, 'button');
	}
	for (const [key, direction] of [
		['count', 'ascending'],
		['share', 'descending'],
		['share', 'ascending'],
		['first', 'ascending'],
		['first', 'descending']
	]) {
		await page.press(header('la-matrix-pairs', key));
		assert.deepEqual(sorted('la-matrix-pairs'), [[key, direction]], `${key} ${direction}`);
		focused('la-matrix-pairs', key);
	}

	// ==========================================
	// ======= Figures after a re-weight ========
	// ==========================================

	const points = () =>
		tableRows('la-matrix-pairs')
			.map((row) => row[5])
			.join('|');
	const before = points();
	await page.choose('la-weight-sfb', '500');
	assert.notEqual(points(), before, 'the pairs are scored again with the new weight');

	// Each table keeps its own sort and takes back the focus itself.
	await page.openView('rows');
	await page.press(header('la-travel-table', 'rank'));
	assert.deepEqual(sorted('la-travel-table'), [['rank', 'descending']]);
	focused('la-travel-table', 'rank');
	assert.deepEqual(sorted('la-finger-table'), [['rank', 'ascending']]);
	const name = header('la-travel-table', 'name');
	assert.ok(name.parentNode.classList.contains('la-name-col'));
	assert.equal(header('la-travel-table', 'lp').parentNode.classList.contains('la-name-col'), false);
	await page.press(name);
	assert.deepEqual(sorted('la-travel-table'), [['name', 'ascending']]);
	focused('la-travel-table', 'name');
}

/** The tap-hold table of the layout shown. */
async function tapHolds(t) {
	const { page, INFO, library, result, context } = t;
	const $ = page.$;
	const cells = (tr) => [...tr.children].map((c) => c.textContent);
	const bodyRows = (id) => [...$(id).querySelectorAll('tbody tr')];
	const headCells = (id) => [...$(id).querySelectorAll('thead th')];
	// ================================
	// ======= Tap-hold keys ==========
	// ================================

	// A layout without tap-holds has no such section.
	assert.equal($('la-tap-holds-box').hidden, true);
	assert.equal($('la-tap-holds').children.length, 0);

	const holds = tapHoldLayout(library('qwerty'));
	page.comparer.compare([holds]);
	await page.settle();
	await page.openView('typing');
	await page.choose('la-frame-main', 'tap_hold');
	assert.equal($('la-tap-holds-box').hidden, false);
	const report = real.tapHoldReport(holds, context().tablesOf(result('tap_hold')), {
		keyboard: context().keyboard
	});
	const f = report.keys[0];
	assert.ok(f.taps > 0 && f.held > 0 && f.rollAfterTap > 0 && f.sameHandHold > 0);
	assert.equal(
		page.text('la-tap-holds-summary'),
		say('layout_analysis.tap_hold.summary', { share: INFO.measure(report.holdShare, 2, '%') })
	);
	assert.deepEqual(
		headCells('la-tap-holds').map((th) => [th.textContent, th.scope]),
		['key', 'level', 'taps', 'holds', 'hold_share', 'roll', 'same_hand'].map((id) => [
			say(`layout_analysis.tap_hold.col_${id}`),
			'col'
		])
	);
	const [row] = bodyRows('la-tap-holds');
	assert.equal(bodyRows('la-tap-holds').length, 1);
	assert.equal(row.dataset.code, 'KeyF');
	const pct = (value) => INFO.measure(value, 1, '%');
	assert.deepEqual(cells(row), [
		'f (KeyF)',
		'Nav',
		INFO.format(f.taps, 0),
		INFO.format(f.held, 0),
		pct(f.holdShare),
		pct(f.rollAfterTap),
		pct(f.sameHandHold)
	]);
	assert.equal(row.children[0].scope, 'row');
	assert.deepEqual(
		[...row.children].slice(2).map((c) => c.className),
		['la-num', 'la-num', 'la-num', 'la-num', 'la-num']
	);
	// The report is kept with the result's figures, not measured at each drawing.
	const measuredHolds = calls.tapHoldReport;
	assert.equal(measuredHolds, 1);
	await page.choose('la-frame-comp', 'azerty');
	assert.equal(calls.tapHoldReport, measuredHolds);
	await page.choose('la-frame-main', 'qwerty');
	assert.equal($('la-tap-holds-box').hidden, true);
	assert.equal($('la-tap-holds').children.length, 0);
}

run(
	'comparer heat choices and key tables',
	{
		search: '?details=qwerty',
		saved: {
			selected: ['qwerty', 'azerty'],
			tab: 'chains',
			userMetrics: [],
			heats: { metric: 'presses', count: 4, shared: true },
			matrixBy: 'points'
		}
	},
	[choices, worstGroups, tableHeads, countReports, tapHolds]
).catch((error) => {
	console.error(error);
	process.exit(1);
});
