// tools/test/analyzer-comparer/heatmap-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Heat Maps and User Metrics at Their Edges
 * DESCRIPTION:
 * What each legend of a key is, the
 * heaviest groups of another event, the plain cells of the tables, an engine
 * failure that must surface, and what ends or hides a measure of every layout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { dom } = require('../lib/comparer-mount.cjs');
const { say, run } = require('./heatmap-fixtures.cjs');

const METRICS = [{ id: 'm1', name: 'Same', window: 'bigram', query: 'same_finger' }];

const items = (page) => [...page.$('la-user-metrics-list').querySelectorAll('li.la-user-metric')];
const field = (page, name) => items(page)[0].querySelector(`.la-user-metric-${name}`);
const rankingHidden = (page) => [
	page.$('la-user-metrics-all-name').hidden,
	page.$('la-user-metrics-all-wrap').hidden,
	page.$('la-user-metrics-ranking').children.length === 0
];
const HIDDEN = [true, true, true];
const tick = () => new Promise((resolve) => setTimeout(resolve, 0));

/** Each legend of a drawn key says it is a typed text. */
async function legendKinds({ page, view }) {
	await page.openView('heatmaps');
	await page.choose('la-frame-main', 'qwerty');
	const q = view(page.$('la-heatmap')).keys.find((k) => k.id === 'KeyQ');
	assert.deepEqual(
		q.legends.map((legend) => [legend.kind, legend.text]),
		[['text', 'q']]
	);
}

/** The groups listed are those of the event chosen. */
async function chosenEvent({ page, E, tableRows }) {
	await page.openView('chains');
	const rows = () => JSON.stringify(tableRows('la-worst'));
	const first = rows();
	const seen = [];
	for (const event of E.KEY_EVENTS.slice(1)) {
		await page.choose('la-worst-event', event);
		seen.push(rows());
	}
	assert.ok(
		seen.some((other) => other !== first && other.includes('","')),
		'another event lists its own groups'
	);
	await page.choose('la-worst-event', E.KEY_EVENTS[0]);
	assert.equal(rows(), first);
}

/** Column heads and row names carry no class of their own. */
async function plainHeads({ page }) {
	await page.openView('custom');
	await page.choose('la-frame-comp', 'dvorak');
	page.$('la-user-metrics-all').click();
	for (let i = 0; i < 20; i++) await tick();
	await page.settle();
	assert.deepEqual(rankingHidden(page), [false, false, false]);
	for (const id of ['la-user-metrics', 'la-user-metrics-ranking']) {
		const heads = [...page.$(id).querySelectorAll('th')];
		assert.ok(heads.length > 2, id);
		assert.deepEqual(
			heads.map((th) => th.className),
			heads.map(() => ''),
			id
		);
	}
}

/** A tap-hold key that holds two levels names both; its cells and heads are plain. */
async function twoHolds({ page, library }) {
	const qwerty = library('qwerty');
	const rows = {};
	for (const [code, row] of Object.entries(qwerty.rows)) rows[code] = row.concat([null, null]);
	rows.KeyU[4] = 'é';
	rows.KeyS[5] = 'è';
	const ids = ['base', 'shift', 'altgr', 'shift_altgr', 'nav', 'num'];
	const hold = (label) => ({
		label,
		tap_keys: ['KeyF'],
		for_left_hand: ['KeyF'],
		for_right_hand: ['KeyF']
	});
	page.comparer.compare([
		{
			id: 'two_holds',
			name: 'Two holds',
			rows,
			levels: ids.map((id) => ({
				id,
				shift: id.startsWith('shift'),
				hold: id === 'nav' || id === 'num' ? [id] : id.endsWith('altgr') ? ['altgr'] : []
			})),
			modifiers: {
				altgr: { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
				nav: hold('Nav'),
				num: hold('Num')
			}
		}
	]);
	await page.settle();
	await page.openView('typing');
	await page.choose('la-frame-main', 'two_holds');
	const table = page.$('la-tap-holds');
	const [row] = table.querySelectorAll('tbody tr');
	assert.equal(row.children[1].textContent, 'Nav, Num');
	assert.equal(row.children[1].className, '');
	assert.equal(row.children[0].className, '');
	assert.deepEqual(
		[...table.querySelectorAll('thead th')].map((th) => th.className),
		Array(7).fill('')
	);
	await page.choose('la-frame-main', 'qwerty');
}

/** Each sort button of a table head is styled as one. */
async function sortButtons({ page }) {
	await page.openView('chains');
	const buttons = [...page.$('la-matrix-pairs').querySelectorAll('thead button')];
	assert.ok(buttons.length > 2);
	assert.deepEqual(
		buttons.map((button) => button.className),
		buttons.map(() => 'la-sort')
	);
}

/** A failure of the query compiler that is not about the query is not hidden. */
async function compilerFailure({ page, E }) {
	const broken = new TypeError('broken compiler');
	const { compileQuery } = E;
	const surfaced = [];
	const catchIt = (error) => surfaced.push(error);
	E.compileQuery = () => {
		throw broken;
	};
	process.on('uncaughtException', catchIt);
	try {
		assert.throws(
			() => {
				field(page, 'name').value = 'Again';
				field(page, 'name').dispatchEvent(new dom.Event('change', { bubbles: true }));
				if (surfaced.length > 0) throw surfaced[0];
			},
			(error) => error === broken
		);
	} finally {
		process.off('uncaughtException', catchIt);
		E.compileQuery = compileQuery;
	}
}

/** A measure under way shows nothing, even when the page is drawn again. */
async function nothingBeforeTheEnd({ page }) {
	await page.openView('custom');
	await page.choose('la-weight-sfb', '300');
	page.$('la-user-metrics-all').click();
	const comp = page.$('la-frame-comp');
	comp.value = 'azerty';
	comp.dispatchEvent(new dom.Event('change', { bubbles: true }));
	assert.deepEqual(rankingHidden(page), HIDDEN);
	for (let i = 0; i < 20; i++) await tick();
	await page.settle();
}

/** A change while the last layout is measured still leaves the measure unfinished. */
async function lastSlice({ page }) {
	const status = () => page.text('la-user-metrics-status');
	const count = 4;
	const last = say('layout_analysis.user_metrics.all_progress', { done: count, count });
	const untilLast = async () => {
		for (let i = 0; i < 20 && status() !== last; i++) await tick();
		assert.equal(status(), last);
	};
	const changes = [
		() => {
			field(page, 'name').value = 'Renamed';
			field(page, 'name').dispatchEvent(new dom.Event('change', { bubbles: true }));
		},
		() => {
			page.$('la-weight-sfb').value = '350';
			page.$('la-weight-sfb').dispatchEvent(new dom.Event('input', { bubbles: true }));
			page.$('la-weight-sfb').dispatchEvent(new dom.Event('change', { bubbles: true }));
		}
	];
	for (const change of changes) {
		page.$('la-user-metrics-all').click();
		await untilLast();
		change();
		for (let i = 0; i < 20; i++) await tick();
		await page.settle();
		assert.equal(status(), last);
		assert.deepEqual(rankingHidden(page), HIDDEN);
	}
}

/** With nothing compared, a metric can still be added. */
async function nothingCompared({ page }) {
	await page.press('la-clear');
	const before = page.saved().userMetrics.length;
	await page.press('la-user-metrics-add');
	assert.equal(page.saved().userMetrics.length, before + 1);
}

run(
	'comparer heat map edges',
	{
		search: '?details=qwerty',
		saved: { selected: ['qwerty', 'dvorak', 'azerty'], tab: 'typing', userMetrics: METRICS }
	},
	[
		legendKinds,
		chosenEvent,
		sortButtons,
		twoHolds,
		plainHeads,
		compilerFailure,
		nothingBeforeTheEnd,
		lastSlice,
		nothingCompared
	]
).catch((error) => {
	console.error(error);
	process.exit(1);
});
