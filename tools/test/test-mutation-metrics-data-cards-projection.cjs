// tools/test/test-mutation-metrics-data-cards-projection.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Card Projection
 * DESCRIPTION:
 * Drives the real page through dates, sources, case and applications and reads
 * the cards: which data enters them, what a revisit keeps and what a new
 * publication retires.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { TODAY, typingPage, item, runner } = require('./support/metrics-data-page.cjs');

const { test, report } = runner();

const DAY = { '2026-09-02': { a: { chars: 10 } } };

/** History of application « a » and today's live data of « b » and Unknown. */
function range() {
	return {
		historical: {
			bg: { aa: item(4, { hs: 1 }), 'a ': item(1), 'A b': item(1) },
			c: { e: item(3) },
			w: { mot: item(5) }
		},
		today: { b: { bg: { ll: item(2) } }, Unknown: { bg: { mm: item(1) } } },
		today_date: TODAY
	};
}

function opened(data = range(), before) {
	const page = typingPage();
	for (const id of ['btn_case_sensitive', 'btn_toggle_hs', 'btn_toggle_llm'])
		page.toggle(id, false);
	if (before) before(page);
	page.publish(DAY, data);
	return page;
}

const bigrams = (page) =>
	Object.fromEntries(Object.entries(page.state.data.bg).map(([key, row]) => [key, row.count]));
const perf = (page) => page.context.window.typingFilterPerformance;

test('the cards add the history and today of the applications chosen, plus Unknown', () => {
	const page = opened();
	assert.deepEqual(bigrams(page), { aa: 3, 'a ': 1, 'a b': 1, ll: 2, mm: 1 });
	assert.equal(page.state.data.w.mot.count, 5);
	assert.equal(page.text('rep_pct'), '6 redoublements');
	page.apps('a');
	page.filter();
	assert.equal(page.text('rep_pct'), '4 redoublements', 'b is left out, Unknown stays');
});

test('an empty selection leaves neither history nor today, then the lines return', () => {
	const page = opened();
	page.apps();
	page.filter();
	assert.deepEqual(bigrams(page), {});
	assert.equal(page.text('rep_pct'), '0 redoublements');
	assert.equal(page.text('rep_val'), '—');
	page.apps('b');
	page.filter();
	assert.equal(page.text('rep_pct'), '6 redoublements');
});

test('only the current and the previous selection are kept ready', () => {
	const page = opened();
	for (const names of [['a'], ['b'], ['a', 'b'], ['a']]) {
		page.apps(...names);
		page.filter();
	}
	assert.equal(perf(page).entries, 2);
});

test('a reset forgets every projection kept', () => {
	const page = opened();
	page.context.request_cache_reset();
	assert.equal(perf(page).entries, 0);
});

test('counts changed in place are read again when they are received again', () => {
	const sent = { b: { bg: { qq: item(2) } } };
	const reused = { historical_reused: true, historical_serial: 1, today: sent, today_date: TODAY };
	for (const receive of [
		(page) => page.context.receive_live_update(sent),
		(page) => page.context.receive_range_data(reused)
	]) {
		const page = opened({ ...range(), historical_serial: 1 });
		sent.b.bg.qq.c = 2;
		receive(page);
		page.advance(10);
		sent.b.bg.qq.c = 9;
		receive(page);
		page.advance(10);
		assert.equal(bigrams(page).qq, 9);
	}
});

test('today enters only a period that holds today', () => {
	const page = opened();
	const read = (start, end) => {
		page.period(start, end);
		page.filter();
		return page.text('rep_pct');
	};
	assert.equal(read('', ''), '6 redoublements');
	assert.equal(read(TODAY, TODAY), '6 redoublements');
	assert.equal(read('', '2026-09-06'), '3 redoublements');
	assert.equal(read('2026-09-08', ''), '3 redoublements');
});

test('the case button keeps capitals apart and each choice shows its own figures', () => {
	const page = opened();
	page.toggle('btn_case_sensitive', true);
	page.filter();
	assert.equal(bigrams(page)['A b'], 1);
	page.toggle('btn_case_sensitive', false);
	page.filter();
	assert.equal(bigrams(page)['a b'], 1);
	page.toggle('btn_toggle_hs', true);
	page.filter();
	assert.equal(bigrams(page).aa, 4);
});

test('going back to a recent view reuses it and a third view retires the oldest', () => {
	const page = opened();
	const view = (hs, llm) => {
		page.toggle('btn_toggle_hs', hs);
		page.toggle('btn_toggle_llm', llm);
		const { hits, misses } = perf(page);
		page.filter();
		return perf(page).hits > hits ? 'kept' : perf(page).misses > misses ? 'built' : 'none';
	};
	assert.equal(perf(page).entries, 1);
	assert.equal(view(false, false), 'kept');
	assert.equal(view(true, false), 'built');
	assert.equal(perf(page).entries, 2);
	assert.equal(view(false, false), 'kept');
	assert.equal(view(false, true), 'built');
	assert.equal(perf(page).entries, 2);
	assert.equal(view(false, false), 'kept', 'the view just used survives');
	assert.equal(view(true, false), 'built', 'the view left longest was retired');
});

test('the time of a build is reported and a revisit reports none', () => {
	const page = opened();
	page.run('let clock = 0; Date.now = () => (clock += 7);');
	page.toggle('btn_toggle_hs', true);
	page.filter();
	assert.equal(perf(page).lastAggregationMs, 7);
	page.filter();
	assert.equal(perf(page).lastAggregationMs, 0);
});

test('a new publication replaces what an earlier view had kept', () => {
	const page = opened();
	page.publish(DAY, {});
	page.polled();
	page.reply({ historical: { bg: { zz: item(9) } }, today: {}, today_date: TODAY });
	assert.deepEqual(bigrams(page), { zz: 9 });
	assert.equal(page.text('rep_pct'), '9 redoublements');
});

test('a live update alone retires the kept view', () => {
	const page = opened();
	page.state.today_live_data = { b: { bg: { ll: item(5) } } };
	page.filter();
	assert.equal(bigrams(page).ll, 5);
});

test('before any data the cards are left as they are', () => {
	const page = typingPage();
	page.element('rep_pct').innerHTML = 'kept';
	page.context.apply_local_filters();
	assert.equal(page.html('rep_pct'), 'kept');
	page.state.today_live_data = { a: { bg: { aa: item(2) } } };
	page.state.app_selection_mode = 'all';
	page.context.apply_local_filters();
	assert.equal(page.text('rep_pct'), '2 redoublements', 'live data alone is shown');
});

test('a finished projection tells the page it was drawn', () => {
	const page = opened();
	let drawn = 0;
	page.state.on_render = () => drawn++;
	page.context.apply_local_filters();
	assert.equal(drawn, 1);
});

// Every card, the speed card and the tab below them.
const DRAWINGS = [
	...[
		'repetitions',
		'sfb',
		'distance',
		'avg_words',
		'ergo_bigram',
		'ergo_trigram',
		'errors',
		'roi',
		'hotstring_habit',
		'lexical',
		'rhythm',
		'sessions',
		'records',
		'charmix',
		'apps',
		'wellness'
	].map((name) => `render_${name}_kpi`),
	'recompute_speed_kpi',
	'render_current_tab'
];

test('every filter change redraws every card and the table, a revisit too', () => {
	const page = opened();
	const drawn = [];
	for (const name of DRAWINGS) page.context[name] = () => drawn.push(name);
	page.context.apply_local_filters();
	assert.deepEqual(drawn, DRAWINGS);
});

test('a page that has filtered nothing reports no work', () => {
	assert.deepEqual(
		{ ...perf(typingPage()) },
		{ hits: 0, misses: 0, lastAggregationMs: 0, entries: 0 }
	);
});

/** Delivers a live application the page has not seen yet. */
function discover(mode, selected, start = '') {
	const page = opened();
	page.state.available_apps = ['m'];
	page.state.selected_apps = new Set(selected);
	page.state.app_selection_mode = mode;
	page.period(start, '');
	page.state.today_live_data = { z: { bg: {} }, c: { bg: { qq: item(2) } }, Unknown: { bg: {} } };
	page.context.apply_local_filters();
	return page;
}

test('an application first seen today is listed in order and ticked with all the others', () => {
	for (const mode of ['all', 'uninitialized']) {
		const page = discover(mode, ['m']);
		assert.deepEqual([...page.state.available_apps], ['c', 'm', 'z'], mode);
		assert.deepEqual([...page.state.selected_apps].sort(), ['c', 'm', 'z'], mode);
		assert.equal(bigrams(page).qq, 2, mode);
	}
	for (const mode of ['subset', 'none']) {
		const page = discover(mode, []);
		assert.deepEqual([...page.state.available_apps], ['c', 'm', 'z'], mode);
		assert.deepEqual([...page.state.selected_apps], [], mode);
	}
});

test('the application button follows a newly listed application', () => {
	const page = opened();
	let refreshed = 0;
	page.context.update_app_btn_text = () => refreshed++;
	page.state.today_live_data = { fresh: {}, b: {} };
	page.context.apply_local_filters();
	assert.equal(refreshed, 1);
});

test('a period without today lists no application of today', () => {
	const page = discover('all', ['m'], '2026-09-08');
	assert.deepEqual([...page.state.available_apps], ['m']);
});

/** The line and the figures of the ergonomic bigram card. */
function card(page) {
	const loading = page.element('ergo_bigram_loading');
	return [
		loading.style.display,
		loading.textContent,
		page.element('ergo_bigram_details').style.display
	];
}

test('a card says it computes until the range is read, then that there is nothing', () => {
	const page = opened({ historical: { bg: { as: item(1) } } });
	assert.deepEqual([card(page)[0], card(page)[2]], ['none', 'flex']);
	page.element('ergo_bigram_loading').textContent = 'computing';
	page.state.range_data_landed = false;
	page.context.show_card_state('ergo_bigram', false);
	assert.deepEqual(card(page), ['', 'computing', 'none']);
	page.state.range_data_landed = true;
	page.context.show_card_state('ergo_bigram', false);
	assert.deepEqual(card(page), ['', page.context._t('ui_typing.no_data'), 'none']);
	assert.equal(page.element('ergo_bigram_loading')['data-i18n'], 'ui_typing.no_data');
	page.element('ergo_bigram_loading').textContent = 'computing';
	page.context.show_card_state('ergo_bigram', true);
	assert.equal(page.element('ergo_bigram_loading').textContent, 'computing');
	page.page.elements.delete('ergo_bigram_loading');
	page.page.elements.delete('ergo_bigram_details');
	assert.doesNotThrow(() => page.context.show_card_state('ergo_bigram', false));
});

test('retiring the kept views reports that none is left', () => {
	const page = opened();
	page.context.invalidate_typing_projection_cache();
	assert.equal(perf(page).entries, 0);
});

report('typing metrics card projection');
