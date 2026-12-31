// tools/test/ui-pages/pages/metrics-typing-missing-parts.test.cjs

/**
 * ==============================================================================
 * MODULE: Typing Cards With Missing Parts Test
 * DESCRIPTION:
 * The cards of the typing window over data that lacks a table, a count or a
 * place on the page: each says it has nothing, and the others stay right.
 *
 * ROOT CAUSE ENCODED:
 * The hosts omit what they never recorded, and a table row may come without its
 * count. A card that adds an absent count writes « NaN »; one that reads an
 * absent table stops, and every card after it keeps the figures of before.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsTypingPage } = require('../../support/metrics-apps-page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-typing-missing-parts');
const DAY = '2026-03-03';

/** The cards read from the n-gram tables, with the state each gives its details. */
const TABLE_CARDS = {
	render_repetitions_kpi: [],
	render_sfb_kpi: [],
	render_distance_kpi: [],
	render_ergo_bigram_kpi: [false],
	render_ergo_trigram_kpi: [false],
	render_errors_kpi: [false],
	render_lexical_kpi: [false],
	render_wellness_kpi: [false]
};

/** The page over the given tables and applications, its cards' states recorded. */
function open({ data = {}, manifest = {} } = {}) {
	const page = loadMetricsTypingPage();
	const { context, elements } = page;
	const states = {};
	context.show_card_state = (name, has_data) => (states[name] = has_data);
	context.__given = { data, manifest };
	const evaluate = (code) => vm.runInContext(code, context);
	for (const id of ['date_start', 'date_end']) elements.get(id).value = DAY;
	evaluate(
		'metrics_manifest = __given.manifest; app_state.data = __given.data; update_manifest_scope()'
	);
	const written = () =>
		[...elements.values()].map((node) => `${node.innerHTML}${node.textContent ?? ''}`).join('\n');
	return { ...page, states, evaluate, written };
}

test('a card without its table shows that it has nothing', () => {
	for (const [card, shown] of Object.entries(TABLE_CARDS)) {
		const { context, states, written } = open();
		context[card]();
		assert.deepEqual(Object.values(states), shown, card);
		assert.ok(!/NaN|undefined/.test(written()), card);
	}
});

const FULL = {
	bg: { ed: { count: 4 }, ee: { count: 3 }, th: { count: 2 } },
	tg: { the: { count: 5 } },
	w: { the: { count: 5 } },
	kc: { 0: { count: 9 }, 2: { count: 5 } }
};
const COUNTLESS = {
	bg: { de: {}, un: {}, aé: {} },
	tg: { ing: {} },
	w: { word: {} },
	kc: { 1: {} }
};
/** The full tables and rows that have no count. */
const mixed = () =>
	Object.fromEntries(
		Object.keys(FULL).map((name) => [name, { ...FULL[name], ...COUNTLESS[name] }])
	);

test('a row without a count adds nothing to a card', () => {
	for (const card of Object.keys(TABLE_CARDS)) {
		const [exact, more] = [FULL, mixed()].map((data) => {
			const page = open({ data: structuredClone(data) });
			page.context[card]();
			return page.written();
		});
		assert.ok(!/NaN|undefined/.test(more), card);
		assert.equal(more, exact, card);
	}
});

/** A manifest of one application on one day. */
const mail = (app) => ({ [DAY]: { Mail: app } });

test('a card whose drawing has no place still gives its figures', () => {
	const typed = { chars: 300, time: 60000, app_time_ms: 90000 };
	for (const [card, place, figure] of [
		['render_apps_kpi', 'apps_table_container', 'apps_val'],
		['render_wellness_kpi', 'wellness_finger_load_container', 'wellness_val']
	]) {
		const [whole, without] = [true, false].map((present) => {
			const { context, elements } = open({ data: structuredClone(FULL), manifest: mail(typed) });
			if (!present) elements.delete(place);
			context[card]();
			return elements.get(figure).innerHTML || elements.get(figure).textContent;
		});
		assert.ok(whole, card);
		assert.equal(without, whole, card);
	}
});

test('a day without applications and an hour without data count as nothing', () => {
	const { context, evaluate, elements, written } = open({
		manifest: mail({ chars: 30, time: 60000, hourly: { '09': null, 10: { c: 30 } } })
	});
	context.render_charts = () => {}; // The charts are drawn from the series, tested on their own.
	context.compute_manifest_metrics();
	assert.deepEqual(
		JSON.parse(evaluate("JSON.stringify(['09', '10'].map((h) => app_state.hourly_series[h].c))")),
		[0, 30]
	);
	const figures = () => elements.get('roi_time_saved').innerHTML;
	context.render_roi_kpi();
	const before = figures();
	context.metrics_manifest['2026-03-04'] = null;
	elements.get('date_end').value = '2026-03-05';
	evaluate('app_state.manifest_dates_sorted = Object.keys(metrics_manifest)');
	context.render_roi_kpi();
	assert.equal(figures(), before);
	context.metrics_manifest = null;
	context._foreach_filtered_app = () => {};
	context.render_wellness_kpi();
	assert.ok(!/NaN|undefined/.test(written()));
});

/** The keys of the heatmaps drawn, by the heatmap's name then the key's code. */
function heatmaps({ context, elements }) {
	const drawn = {};
	context.heatmap_keyboard_html = ({ id, keys }) => {
		drawn[id] = keys;
		return '';
	};
	context.heatmap_keyboard_wire = () => {};
	context.format_number = String;
	assert.ok(elements.has('kc_heatmap_container') && elements.has('sfb_heatmap_container'));
	return drawn;
}

test('the map of the keys needs only the keys', () => {
	const page = open({ data: { kc: FULL.kc }, manifest: mail({ chars: 3 }) });
	const drawn = heatmaps(page);
	page.context.render_kc_heatmap([{ key: '0', count: 9 }, { key: '2' }]);
	const tip = (key) => drawn.hm_kc.get(key).tip_html;
	assert.ok(tip('0').includes('<b>100.00%</b>'), tip('0'));
	assert.ok(tip('2').includes('<b>0.00%</b>'), tip('2'));
});

test('the map of the same finger is drawn empty before its pairs are counted', () => {
	for (const include of [true, false]) {
		const page = open();
		const drawn = heatmaps(page);
		page.evaluate(`_sfb_heatmap_include_same_key = ${include}; _render_sfb_heatmap_with_toggle()`);
		assert.ok(drawn.hm_sfb.size > 0);
		for (const { tip_html } of drawn.hm_sfb.values()) assert.ok(!/NaN|SFBs :/.test(tip_html));
	}
});

test('a page without the status of the period still ends the request', () => {
	const { evaluate, elements } = open();
	elements.delete('range_status');
	evaluate(
		"Object.assign(app_state, { active_range_request_id: 3, range_request_show_loader: true, range_request_previous_table_html: null, loading_data: true }); document.getElementById('metrics_table_body').innerHTML = 'now'"
	);
	assert.equal(evaluate("complete_range_request(3, 'failed')"), true);
	assert.equal(evaluate('app_state.loading_data'), false);
	assert.equal(elements.get('metrics_table_body').innerHTML, 'now', 'nothing kept to put back');
});

test('today without an application keeps what was known of the tables left out', () => {
	const { context } = open();
	const known = { Mail: { bg: { ab: 1 }, c: { a: 1 } } };
	assert.deepEqual(
		JSON.parse(JSON.stringify(context.merge_partial_today_data(known, null, ['bg']))),
		{
			Mail: { bg: { ab: 1 } }
		}
	);
});

run();
