// tools/test/analyzer-comparer/user-metrics.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Tap-Holds and User Metrics
 * DESCRIPTION:
 * The tap-hold table of a layout that holds levels, and the reader's own
 * metrics over key windows: their editor, their figures on the layouts shown,
 * the measure of every compared layout and what ends it early. Numbers come
 * from the engine's public API; its measures are counted to show that a figure
 * is kept rather than computed again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, strings, read, dom } = require('../lib/comparer-mount.cjs');

const S = strings('en');

/** A catalogue string with its values put in. */
const say = (key, values = {}) =>
	Object.entries(values).reduce(
		(text, [name, value]) => text.split(`{${name}}`).join(String(value)),
		S[key]
	);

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

const METRICS = [
	{
		id: 'm1',
		name: '',
		example: 'pinky_sfb',
		window: 'bigram',
		query: 'same_finger & !same_key & finger1 = 4'
	},
	{ id: 'm2', name: '', window: 'bigram', query: 'nonsense' },
	{ id: 'm3', name: '', window: 'trigram', query: 'same_hand' },
	{ id: 'm4', name: 'Never', window: 'skipgram', query: 'same_finger & !same_finger' }
];

async function main() {
	const page = await mount({
		search: '?details=qwerty',
		saved: {
			selected: ['qwerty', 'dvorak', 'azerty'],
			tab: 'typing',
			userMetrics: METRICS
		}
	});
	const E = read('LAYOUT_ANALYSIS');
	const INFO = read('window.LAYOUT_ANALYSIS_INFO');
	const calls = { tapHoldReport: 0, windowMetrics: 0 };
	const real = {};
	for (const name of Object.keys(calls)) {
		real[name] = E[name];
		E[name] = (...args) => {
			calls[name]++;
			return real[name](...args);
		};
		assert.notEqual(E[name], real[name], `${name} is counted`);
	}
	let results;
	let context;
	page.comparer.onResults((r, _tables, c) => {
		results = r;
		context = c;
	});

	const $ = page.$;
	const result = (id) => results.find((r) => r.layout.id === id);
	const cells = (tr) => [...tr.children].map((c) => c.textContent);
	const bodyRows = (id) => [...$(id).querySelectorAll('tbody tr')];
	const headCells = (id) => [...$(id).querySelectorAll('thead th')];
	const options = (list) =>
		[...list.querySelectorAll('option')].map((o) => [o.value, o.textContent]);

	// ================================
	// ======= Tap-hold keys ==========
	// ================================

	// A layout without tap-holds has no such section.
	assert.equal($('la-tap-holds-box').hidden, true);
	assert.equal($('la-tap-holds').children.length, 0);

	const holds = tapHoldLayout(E.libraryLayouts().find((l) => l.id === 'qwerty'));
	page.comparer.compare([holds]);
	await page.settle();
	await page.openView('typing');
	await page.choose('la-frame-main', 'tap_hold');
	assert.equal($('la-tap-holds-box').hidden, false);
	const report = real.tapHoldReport(holds, context.tablesOf(result('tap_hold')), {
		keyboard: context.keyboard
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
	await page.choose('la-frame-comp', 'dvorak');
	assert.equal(calls.tapHoldReport, measuredHolds);
	await page.choose('la-frame-main', 'qwerty');
	assert.equal($('la-tap-holds-box').hidden, true);
	assert.equal($('la-tap-holds').children.length, 0);

	// ====================================
	// ======= The metrics' editor ========
	// ====================================

	await page.openView('custom');
	const items = () => [...$('la-user-metrics-list').querySelectorAll('li.la-user-metric')];
	const field = (index, name) => items()[index].querySelector(`.la-user-metric-${name}`);
	const status = (index) => items()[index].querySelector('.la-query-status');
	const names = [
		say('layout_analysis.user_metrics.example_pinky_sfb'),
		say('layout_analysis.user_metrics.unnamed', { n: 2 }),
		say('layout_analysis.user_metrics.unnamed', { n: 3 }),
		'Never'
	];
	assert.equal(items().length, 4);
	items().forEach((li, i) => {
		assert.equal(li.querySelector('fieldset').className, 'la-user-metric-fields');
		const legend = li.querySelector('legend');
		assert.equal(legend.textContent, names[i]);
		assert.equal(legend.className, 'la-sr-only');
		assert.deepEqual(
			[...li.querySelectorAll('label')].map((l) => [l.className, l.childNodes[0].textContent]),
			['name', 'window', 'query'].map((id) => [
				'la-filter-field',
				say(`layout_analysis.user_metrics.${id}`)
			])
		);
		assert.equal(field(i, 'name').type, 'text');
		assert.equal(field(i, 'name').value, names[i]);
		assert.deepEqual(
			options(field(i, 'window')),
			E.WINDOW_KINDS.map((k) => [k, say(`layout_analysis.user_metrics.window_${k}`)])
		);
		assert.equal(field(i, 'window').value, METRICS[i].window);
		const query = field(i, 'query');
		assert.equal(query.type, 'text');
		assert.equal(query.value, METRICS[i].query);
		assert.equal(query.spellcheck, false);
		assert.equal(query.autocomplete, 'off');
		assert.equal(status(i).id, `la-user-metric-status-m${i + 1}`);
		assert.equal(status(i).getAttribute('role'), 'status');
		assert.equal(query.getAttribute('aria-describedby'), status(i).id);
		const remove = li.querySelector('.la-user-metric-remove');
		assert.equal(remove.type, 'button');
		assert.equal(remove.textContent, say('layout_analysis.user_metrics.remove'));
		assert.equal(
			remove.getAttribute('aria-label'),
			say('layout_analysis.user_metrics.remove_named', { name: names[i] })
		);
	});
	// Only the query that does not read says why.
	assert.equal(status(0).textContent, '');
	assert.equal(
		status(1).textContent,
		say('layout_analysis.user_metrics.invalid', {
			reason: say('layout_analysis.filter.query_unknown_name', { at: 1, token: 'nonsense' })
		})
	);
	assert.equal($('la-user-metrics-add').disabled, false);
	assert.equal(page.text('la-user-metrics-full'), '');

	// The names a query may use, each group with what it is.
	const places = (id) => [1, 2, 3].map((n) => `${id}${n}`);
	const described = (list, words) => [list, `${list.join(', ')} ${words}`];
	const expectedNames = [
		...['finger', 'hand', 'row', 'reach', 'thumb', 'home'].map((id) =>
			described(places(id), say(`layout_analysis.user_metrics.name_${id}`))
		),
		...['rows_apart', 'columns_apart', 'distance', 'same_finger', 'same_hand', 'same_key'].map(
			(id) => described([id], say(`layout_analysis.user_metrics.name_${id}`))
		),
		...E.TRACE_PAIR_EVENTS.concat(E.TRACE_TRIPLE_EVENTS).map((id) =>
			described(
				[id],
				say('layout_analysis.user_metrics.name_event', {
					metric: say(`layout_analysis.metric.${id}`)
				})
			)
		)
	];
	assert.deepEqual(
		[...$('la-user-metrics-names').children].map((li) => [
			[...li.querySelectorAll('code')].map((c) => c.textContent),
			li.textContent
		]),
		expectedNames
	);

	// ============================
	// ======= The figures ========
	// ============================

	const values = (id, metrics) =>
		real.windowMetrics(
			E.libraryLayouts().find((l) => l.id === id),
			context.tablesOf(result(id)),
			metrics.map(({ id: metric, window, query }) => ({ id: metric, window, query })),
			{ keyboard: context.keyboard }
		).values;
	const readable = () => page.saved().userMetrics.filter((m) => m.query !== 'nonsense');
	const share = (v) => INFO.measure(v, 2, '%');
	const gap = (a, b) => INFO.withUnit(`${a - b > 0 ? '+' : ''}${INFO.format(a - b, 2)}`, '%');
	const column = () => [
		say('layout_analysis.details.metric_column'),
		say('layout_analysis.user_metrics.window')
	];
	const qwertyName = result('qwerty').layout.name;
	const dvorakName = result('dvorak').layout.name;
	assert.deepEqual(
		headCells('la-user-metrics').map((th) => [th.textContent, th.scope]),
		[...column(), qwertyName, dvorakName, say('layout_analysis.details.delta')].map((label) => [
			label,
			'col'
		])
	);
	let mine = values('qwerty', [METRICS[0], METRICS[2], METRICS[3]]);
	let theirs = values('dvorak', [METRICS[0], METRICS[2], METRICS[3]]);
	assert.ok(mine.m3 !== theirs.m3 && mine.m4 === 0 && theirs.m4 === 0);
	const figures = () => bodyRows('la-user-metrics').map(cells);
	const expectedRow = (name, kind, id) => [
		name,
		say(`layout_analysis.user_metrics.window_${kind}`),
		share(mine[id]),
		share(theirs[id]),
		gap(mine[id], theirs[id])
	];
	assert.deepEqual(figures(), [
		expectedRow(names[0], 'bigram', 'm1'),
		expectedRow(names[2], 'trigram', 'm3'),
		expectedRow('Never', 'skipgram', 'm4')
	]);
	assert.ok(figures().some((r) => r[4].startsWith('+')));
	const [first] = bodyRows('la-user-metrics');
	assert.equal(first.children[0].scope, 'row');
	assert.deepEqual(
		[...first.children].slice(2).map((c) => c.className),
		['la-num', 'la-num', 'la-num la-delta']
	);

	// Drawing again keeps the fields (and their focus) and measures nothing.
	const kept = items()[0];
	let measured = calls.windowMetrics;
	await page.choose('la-frame-comp', '');
	await page.choose('la-frame-comp', 'dvorak');
	assert.equal(items()[0], kept);
	assert.equal(calls.windowMetrics, measured);

	// Alone, one layout has no difference.
	await page.choose('la-frame-comp', '');
	assert.deepEqual(
		headCells('la-user-metrics').map((th) => th.textContent),
		[...column(), qwertyName]
	);
	assert.equal(bodyRows('la-user-metrics')[0].children.length, 3);
	await page.choose('la-frame-comp', 'dvorak');

	// =================================
	// ======= Editing a metric ========
	// =================================

	await page.choose(field(1, 'query'), 'same_hand');
	assert.equal(page.saved().userMetrics[1].query, 'same_hand');
	assert.equal(status(1).textContent, '');
	assert.equal(figures().length, 4);
	assert.equal(figures()[1][2], share(values('qwerty', readable()).m2));
	await page.choose(field(1, 'window'), 'trigram');
	assert.equal(page.saved().userMetrics[1].window, 'trigram');
	assert.equal(figures()[1][1], say('layout_analysis.user_metrics.window_trigram'));
	// A name is trimmed, and the field shows it so even when nothing changed.
	await page.choose(field(3, 'name'), '  Never ');
	assert.equal(field(3, 'name').value, 'Never');
	// A renamed example is the reader's own.
	await page.choose(field(0, 'name'), ' Pinkies ');
	assert.equal(page.saved().userMetrics[0].name, 'Pinkies');
	assert.equal('example' in page.saved().userMetrics[0], false);
	assert.equal(figures()[0][0], 'Pinkies');
	await page.choose(field(0, 'name'), '');
	assert.equal(figures()[0][0], say('layout_analysis.user_metrics.unnamed', { n: 1 }));

	// Adding takes the first free number and moves to its query.
	await page.press(items()[1].querySelector('.la-user-metric-remove'));
	assert.deepEqual(
		page.saved().userMetrics.map((m) => m.id),
		['m1', 'm3', 'm4']
	);
	assert.equal(items().length, 3);
	assert.equal(page.document.activeElement, $('la-user-metrics-add'));
	await page.press('la-user-metrics-add');
	assert.deepEqual(page.saved().userMetrics[3], {
		id: 'm5',
		name: '',
		window: E.WINDOW_KINDS[0],
		query: ''
	});
	assert.equal(page.document.activeElement, field(3, 'query'));
	while (items().length < E.WINDOW_MAX_METRICS) await page.press('la-user-metrics-add');
	assert.equal($('la-user-metrics-add').disabled, true);
	assert.equal(
		page.text('la-user-metrics-full'),
		say('layout_analysis.user_metrics.full', { count: E.WINDOW_MAX_METRICS })
	);
	assert.equal(new Set(page.saved().userMetrics.map((m) => m.id)).size, E.WINDOW_MAX_METRICS);
	while (items().length > 3) await page.press(items()[3].querySelector('.la-user-metric-remove'));
	assert.equal($('la-user-metrics-add').disabled, false);
	assert.equal(page.text('la-user-metrics-full'), '');

	// ==================================
	// ======= Every layout =============
	// ==================================

	// An unread query first, so a ranking must leave its column out.
	await page.press('la-user-metrics-add');
	await page.choose(field(3, 'query'), 'nonsense');
	const hidden = () => [
		$('la-user-metrics-all-name').hidden,
		$('la-user-metrics-all-wrap').hidden,
		$('la-user-metrics-ranking').children.length === 0
	];
	assert.deepEqual(hidden(), [true, true, true]);
	const all = $('la-user-metrics-all');
	const progress = (done) => say('layout_analysis.user_metrics.all_progress', { done, count: 4 });
	const finished = say('layout_analysis.user_metrics.all_done', { count: 4 });
	const turns = async () => {
		for (let i = 0; i < 20; i++) await new Promise((resolve) => setTimeout(resolve, 1));
		await page.settle();
	};
	all.click();
	assert.equal(all.disabled, true);
	assert.equal(page.text('la-user-metrics-status'), progress(1));
	assert.deepEqual(hidden(), [true, true, true]);
	await turns();
	assert.equal(all.disabled, false);
	assert.equal(page.text('la-user-metrics-status'), finished);
	assert.deepEqual(hidden(), [false, false, false]);
	assert.deepEqual(
		headCells('la-user-metrics-ranking').map((th) => [th.textContent, th.scope]),
		[
			say('layout_analysis.table.layout'),
			say('layout_analysis.user_metrics.unnamed', { n: 1 }),
			say('layout_analysis.user_metrics.unnamed', { n: 2 }),
			'Never'
		].map((label) => [label, 'col'])
	);
	const ranking = bodyRows('la-user-metrics-ranking');
	assert.deepEqual(
		ranking.map((tr) => tr.children[0].textContent),
		results.map((r) => r.layout.name)
	);
	for (const tr of ranking) {
		const r = results.find((x) => x.layout.name === tr.children[0].textContent);
		const library = E.libraryLayouts().find((l) => l.id === r.layout.id) || holds;
		const own = real.windowMetrics(
			library,
			context.tablesOf(r),
			readable()
				.slice(0, 3)
				.map(({ id, window: kind, query }) => ({ id, window: kind, query })),
			{ keyboard: context.keyboard }
		).values;
		assert.deepEqual(cells(tr).slice(1), [share(own.m1), share(own.m3), share(own.m4)]);
		assert.equal(tr.children[0].scope, 'row');
		assert.equal(tr.children[1].className, 'la-num');
		assert.equal(tr.classList.contains('la-selected'), r.layout.id === 'qwerty');
		assert.equal(tr.classList.contains('la-versus'), r.layout.id === 'dvorak');
	}

	// A new weight ranks the layouts again: the old table is no longer shown.
	await page.choose('la-weight-sfb', '500');
	assert.deepEqual(hidden(), [true, true, true]);

	// A change of the metrics while measuring ends it unfinished.
	all.click();
	assert.equal(page.text('la-user-metrics-status'), progress(1));
	field(0, 'name').value = 'Changed';
	field(0, 'name').dispatchEvent(new dom.Event('change', { bubbles: true }));
	await turns();
	assert.equal(page.text('la-user-metrics-status'), progress(1));
	assert.equal(all.disabled, false);
	assert.deepEqual(hidden(), [true, true, true]);

	// So does a change of the comparison.
	all.click();
	$('la-weight-sfb').value = '400';
	$('la-weight-sfb').dispatchEvent(new dom.Event('input', { bubbles: true }));
	$('la-weight-sfb').dispatchEvent(new dom.Event('change', { bubbles: true }));
	await turns();
	assert.equal(page.text('la-user-metrics-status'), progress(1));
	assert.equal(all.disabled, false);
	assert.deepEqual(hidden(), [true, true, true]);

	// The page's words change: the editor is drawn again in them.
	const before = items()[0];
	globalThis._i18n_strings = strings('fr');
	page.document.dispatchEvent(new dom.Event('i18n:applied'));
	await page.settle();
	assert.notEqual(items()[0], before);
	assert.equal(
		items()[0].querySelector('.la-user-metric-remove').textContent,
		strings('fr')['layout_analysis.user_metrics.remove']
	);

	page.restoreConsole();
	assert.deepEqual(page.warnings, []);
	console.log('comparer tap-holds and user metrics: OK');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
