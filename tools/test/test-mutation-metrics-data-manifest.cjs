// tools/test/test-mutation-metrics-data-manifest.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Manifest Figures
 * DESCRIPTION:
 * Publishes day and application counters to the real page and reads the daily,
 * hourly and five-minute series and the hotstring, AI and speed cards.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { typingPage, runner } = require('./support/metrics-data-page.cjs');

const { test, report } = runner();

const plain = (value) => JSON.parse(JSON.stringify(value));

/** A publication of the given days, read with the given source buttons on. */
function shown(days, { hs = false, llm = false, before } = {}) {
	const page = typingPage();
	page.toggle('btn_toggle_hs', hs);
	page.toggle('btn_toggle_llm', llm);
	if (before) before(page);
	page.publish(days);
	return page;
}

const editor = {
	chars: 100,
	time: 6000,
	hs_chars: 40,
	hs_input_chars: 10,
	llm_chars: 50,
	llm_input_chars: 5,
	hs_triggers: 3,
	hs_suggested: 6,
	llm_triggers: 2,
	llm_suggested: 8,
	hourly: {
		'00': { c: 1, es: 1, e_buckets: { 1000: 1 } },
		'09': { c: 60, es: 4, e_buckets: { 1000: 2, 5000: 3 } },
		23: { c: 5, es: 2 },
		77: { c: 7, es: 9, e_buckets: { 1000: 4 } }
	},
	hourly_min5: { '09:00': { c: 30, es: 1, e_buckets: { 1000: 1 } } }
};
const chat = {
	chars: 20,
	time: 1000,
	hourly: { '09': { c: 20, es: 1, e_buckets: { 1000: 5 } } },
	hourly_min5: { '09:00': { c: 10, es: 2, e_buckets: { 1000: 2, 5000: 1 } }, '09:05': null }
};
const days = {
	'2026-09-02': { Editor: editor, '~Chat': chat, _sys: { chars: 999 }, _system: { chars: 999 } },
	'2026-09-03': { Editor: { chars: 7 } }
};

test('a day adds the typed, produced and consumed characters of its applications', () => {
	const series = plain(shown(days).state.time_series);
	assert.deepEqual(Object.keys(series), ['2026-09-02', '2026-09-03']);
	assert.deepEqual(series['2026-09-02'], {
		chars: 120,
		wpm_chars: 120,
		time_ms: 7000,
		hs_chars: 40,
		llm_chars: 50,
		hs_input_chars: 10,
		llm_input_chars: 5,
		raw_chars: 120,
		output_chars: 195,
		daily_chars: 93,
		daily_e_buckets: { 1000: 12, 5000: 3 }
	});
	assert.deepEqual(series['2026-09-03'], {
		chars: 7,
		wpm_chars: 7,
		time_ms: 0,
		hs_chars: 0,
		llm_chars: 0,
		hs_input_chars: 0,
		llm_input_chars: 0,
		raw_chars: 7,
		output_chars: 7,
		daily_chars: 0,
		daily_e_buckets: {}
	});
});

test('the source buttons add the produced characters, net of their triggers for speed', () => {
	const day = (options) => shown(days, options).state.time_series['2026-09-02'];
	assert.equal(day({ hs: true }).chars, 160);
	assert.equal(day({ hs: true }).wpm_chars, 150);
	assert.equal(day({ llm: true }).chars, 170);
	assert.equal(day({ llm: true }).wpm_chars, 165);
	assert.equal(day({ hs: true, llm: true }).wpm_chars, 195);
});

test('a source that consumed more than it wrote never lowers the speed', () => {
	const series = shown(
		{ '2026-09-02': { a: { chars: 10, hs_input_chars: 4, llm_input_chars: 2 } } },
		{ hs: true, llm: true }
	).state.time_series;
	assert.equal(series['2026-09-02'].wpm_chars, 10);
});

test('every hour of the day has a slot, filled from all applications', () => {
	const hours = plain(shown(days).state.hourly_series);
	assert.equal(Object.keys(hours).length, 24);
	assert.deepEqual(hours['00'], { c: 1, es: 1, e_buckets: { 1000: 1 } });
	assert.deepEqual(hours['09'], { c: 80, es: 5, e_buckets: { 1000: 7, 5000: 3 } });
	assert.deepEqual(hours['23'], { c: 5, es: 2, e_buckets: {} });
	assert.deepEqual(hours['10'], { c: 0, es: 0, e_buckets: {} });
	assert.deepEqual(hours['12'], { c: 0, es: 0, e_buckets: {} });
	assert.equal(hours['77'], undefined);
	assert.equal(hours['24'], undefined);
});

test('five-minute buckets keep their date and add across applications', () => {
	assert.deepEqual(plain(shown(days).state.minute5_series), {
		'2026-09-02T09:00': { c: 40, es: 3, e_buckets: { 1000: 3, 5000: 1 } },
		'2026-09-02T09:05': { c: 0, es: 0, e_buckets: {} }
	});
});

test('figures are computed again from nothing, not added to the previous ones', () => {
	const page = shown(days);
	page.context.compute_manifest_metrics();
	assert.equal(page.state.time_series['2026-09-02'].chars, 120);
	assert.equal(page.state.hourly_series['09'].c, 80);
	assert.equal(page.state.minute5_series['2026-09-02T09:00'].c, 40);
});

test('the period keeps both of its ends and leaves out the days outside', () => {
	const spread = {
		'2026-09-01': { a: { chars: 1 } },
		'2026-09-02': { a: { chars: 2 } },
		'2026-09-03': { a: { chars: 3 } },
		'2026-09-04': { a: { chars: 4 } }
	};
	const page = shown(spread, { before: (p) => p.period('2026-09-02', '2026-09-03') });
	assert.deepEqual(Object.keys(page.state.time_series), ['2026-09-02', '2026-09-03']);
	page.period('', '2026-09-01');
	page.context.compute_manifest_metrics();
	assert.deepEqual(Object.keys(page.state.time_series), ['2026-09-01']);
	page.period('2026-09-04', '');
	page.context.compute_manifest_metrics();
	assert.deepEqual(Object.keys(page.state.time_series), ['2026-09-04']);
});

test('only the selected applications are counted, and none means none', () => {
	const page = shown(days);
	page.apps('Chat');
	page.context.compute_manifest_metrics();
	assert.equal(page.state.time_series['2026-09-02'].chars, 20);
	assert.equal(page.state.time_series['2026-09-03'], undefined);
	page.apps();
	page.context.compute_manifest_metrics();
	assert.deepEqual(plain(page.state.time_series), {});
});

test('keys typed outside any known application stay counted unless none is chosen', () => {
	const unknown = { '2026-09-02': { Unknown: { chars: 8 }, a: { chars: 1 } } };
	const page = shown(unknown);
	assert.equal(page.state.time_series['2026-09-02'].chars, 9);
	page.apps();
	page.context.compute_manifest_metrics();
	assert.deepEqual(plain(page.state.time_series), {});
});

test('a manifest read before its dates were listed is still walked in order', () => {
	const page = shown(days);
	page.state.manifest_dates_sorted = [];
	page.period('', '');
	page.context.metrics_manifest = {
		'2026-09-09': { Editor: { chars: 2 } },
		'2026-09-08': { Editor: { chars: 1 } }
	};
	page.context.compute_manifest_metrics();
	assert.deepEqual(Object.keys(page.state.time_series), ['2026-09-08', '2026-09-09']);
});

/** The six texts of the hotstring or AI card. */
const card = (page, kind) => ({
	activations: page.text(`${kind}_val`),
	written: page.text(`${kind}_net_val`),
	rate: page.text(`${kind}_acc_pct`),
	raw: page.text(`${kind}_acc_raw`)
});

test('the hotstring and AI cards total activations, output and acceptance', () => {
	const page = shown(days);
	const unit = page.context._t('ui_typing.unit_activations');
	assert.deepEqual(card(page, 'hs'), {
		activations: `3 ${unit}`,
		written: '40',
		rate: '50,0 %',
		raw: '(3 / 6)'
	});
	assert.deepEqual(card(page, 'llm'), {
		activations: `2 ${unit}`,
		written: '50',
		rate: '25,0 %',
		raw: '(2 / 8)'
	});
	for (const kind of ['hs', 'llm']) {
		assert.equal(page.element(`${kind}_loading`).style.display, 'none');
		assert.equal(page.element(`${kind}_details`).style.display, 'flex');
	}
});

test('an acceptance rate never passes 100 % and is zero without suggestions', () => {
	for (const [suggested, rate] of [
		[2, '100,0 %'],
		[0, '0,0 %']
	]) {
		const page = shown({
			'2026-09-02': {
				a: {
					chars: 1,
					hs_triggers: 5,
					hs_suggested: suggested,
					llm_triggers: 5,
					llm_suggested: suggested
				}
			}
		});
		assert.equal(page.text('hs_acc_pct'), rate);
		assert.equal(page.text('llm_acc_pct'), rate);
	}
});

const direction = (page, id) => /class="trend-svg (\w+)"/.exec(page.html(id))?.[1];
const trendDays = (first, second) => ({
	'2026-09-02': { a: first },
	'2026-09-03': { a: second }
});

test('each card trend follows the share of its source day after day', () => {
	const low = { chars: 100, hs_chars: 10, llm_chars: 40 };
	const high = { chars: 100, hs_chars: 40, llm_chars: 10 };
	const rising = shown(trendDays(low, high));
	assert.equal(direction(rising, 'hs_trend'), 'up');
	assert.equal(direction(rising, 'llm_trend'), 'down');
	// A day without a single shown key has no share and draws no fall.
	const idle = shown({
		...trendDays(low, low),
		'2026-09-04': { a: { chars: 0, hs_chars: 0 } }
	});
	assert.equal(direction(idle, 'hs_trend'), 'stable');
	// A day with none of a source is left out of its trend.
	const absent = shown(trendDays(high, { chars: 100 }));
	assert.equal(direction(absent, 'hs_trend'), 'stable');
	assert.equal(direction(absent, 'llm_trend'), 'stable');
});

test('the speed trend uses only days with ten characters and a measured time', () => {
	const slow = { chars: 20, time: 60000 };
	const fast = { chars: 200, time: 60000 };
	assert.equal(direction(shown(trendDays(slow, fast)), 'wpm_trend'), 'up');
	const ten = { chars: 10, time: 600 };
	assert.equal(direction(shown(trendDays(slow, ten)), 'wpm_trend'), 'up', 'ten count');
	const nine = { chars: 9, time: 600 };
	assert.equal(direction(shown(trendDays(slow, nine)), 'wpm_trend'), 'stable', 'nine do not');
	const untimed = { chars: 200 };
	assert.equal(direction(shown(trendDays(fast, untimed)), 'wpm_trend'), 'stable');
});

test('the speed card gives words and characters per minute and both volumes', () => {
	const page = shown({
		'2026-09-02': { a: { chars: 1500, time: 300000, hs_chars: 500, hs_input_chars: 100 } }
	});
	assert.equal(page.state.average_wpm, 60);
	assert.match(page.text('wpm_val'), /^60,0 MPM 300 CPM/);
	assert.equal(
		page.text('global_details'),
		[
			`1 500 ${page.context._t('ui_typing.cpm_unit_raw_chars')}`,
			`1 900 ${page.context._t('ui_typing.cpm_unit_output_chars')}`
		].join(' ')
	);
});

test('without any measured time the speed reads zero', () => {
	const page = shown({ '2026-09-02': { a: { chars: 40 } } });
	assert.equal(page.state.average_wpm, 0);
	assert.match(page.text('wpm_val'), /^0,0 MPM 0 CPM/);
});

test('an application with no counter at all adds nothing anywhere', () => {
	const none = { e_buckets: { 1000: 0 } };
	const bare = { '2026-09-02': { a: { hourly: { '09': none }, hourly_min5: { '09:00': none } } } };
	const page = shown(bare, { hs: true, llm: true });
	page.context.compute_manifest_metrics();
	const day = plain(page.state.time_series['2026-09-02']);
	assert.deepEqual(day.daily_e_buckets, { 1000: 0 });
	delete day.daily_e_buckets;
	assert.deepEqual([...new Set(Object.values(day))], [0]);
	const empty = { c: 0, es: 0, e_buckets: { 1000: 0 } };
	assert.deepEqual(plain(page.state.hourly_series['09']), empty);
	assert.deepEqual(plain(page.state.minute5_series['2026-09-02T09:00']), empty);
	for (const kind of ['hs', 'llm']) {
		assert.match(page.text(`${kind}_val`), /^0 /);
		assert.equal(page.text(`${kind}_net_val`), '0');
		assert.equal(page.text(`${kind}_acc_raw`), '(0 / 0)');
	}
	assert.match(page.text('global_details'), /^0 \D+ 0 \D+$/);
});

test('the volumes and speed of several days add up', () => {
	const day = { chars: 750, time: 150000, hs_chars: 250, hs_input_chars: 50, llm_chars: 30 };
	const page = shown({ '2026-09-02': { a: day }, '2026-09-03': { a: day } });
	page.context.compute_manifest_metrics();
	assert.equal(page.text('hs_net_val'), '500');
	assert.equal(page.text('llm_net_val'), '60');
	assert.match(page.text('wpm_val'), /^60,0 MPM 300 CPM/);
	assert.match(page.text('global_details'), /^1 500 \D+ 1 960 /);
});

test('a source trend measures its share, not its volume', () => {
	const page = shown(
		trendDays(
			{ chars: 20, hs_chars: 10, llm_chars: 10 },
			{ chars: 200, hs_chars: 20, llm_chars: 20 }
		)
	);
	assert.equal(direction(page, 'hs_trend'), 'down');
	assert.equal(direction(page, 'llm_trend'), 'down');
});

test('a day made only of expansions does not break the trend of its source', () => {
	const page = shown({
		'2026-09-02': { a: { chars: 100, hs_chars: 10, llm_chars: 10 } },
		'2026-09-03': { a: { chars: 100, hs_chars: 30, llm_chars: 30 } },
		'2026-09-04': { a: { chars: 0, hs_chars: 5, llm_chars: 5 } }
	});
	assert.equal(direction(page, 'hs_trend'), 'up');
	assert.equal(direction(page, 'llm_trend'), 'up');
});

test('the speed trend divides characters by time and skips untimed days', () => {
	// The second day types more characters, far more slowly.
	const slower = shown(trendDays({ chars: 100, time: 6000 }, { chars: 200, time: 600000 }));
	assert.equal(direction(slower, 'wpm_trend'), 'down');
	const falling = shown({
		'2026-09-02': { a: { chars: 200, time: 6000 } },
		'2026-09-03': { a: { chars: 200 } },
		'2026-09-04': { a: { chars: 100, time: 6000 } }
	});
	assert.equal(direction(falling, 'wpm_trend'), 'down');
});

test('a short measured burst gives its exact speed, and an empty day adds no key', () => {
	const page = shown({
		'2026-09-02': { a: { chars: 10, time: 1000 } },
		'2026-09-03': { a: { chars: 0 } }
	});
	page.context.compute_manifest_metrics();
	assert.match(page.text('wpm_val'), /^120,0 MPM 600 CPM/);
});

test('a single key or a single suggestion still counts', () => {
	const page = shown({
		'2026-09-02': { a: { chars: 100, hs_chars: 10, llm_chars: 10 } },
		'2026-09-03': {
			a: {
				chars: 1,
				hs_chars: 1,
				llm_chars: 1,
				hs_triggers: 1,
				hs_suggested: 1,
				llm_triggers: 1,
				llm_suggested: 1
			}
		}
	});
	assert.equal(direction(page, 'hs_trend'), 'up');
	assert.equal(direction(page, 'llm_trend'), 'up');
	assert.equal(page.text('hs_acc_pct'), '100,0 %');
	assert.equal(page.text('llm_acc_pct'), '100,0 %');
});

test('a share under one percent is part of its trend, and a rate over 100 % is capped', () => {
	const page = shown(
		trendDays(
			{ chars: 1000, hs_chars: 5, llm_chars: 5, hs_triggers: 201, hs_suggested: 200 },
			{ chars: 100, hs_chars: 10, llm_chars: 10, llm_triggers: 201, llm_suggested: 200 }
		)
	);
	assert.equal(direction(page, 'hs_trend'), 'up');
	assert.equal(direction(page, 'llm_trend'), 'up');
	assert.equal(page.text('hs_acc_pct'), '100,0 %');
	assert.equal(page.text('llm_acc_pct'), '100,0 %');
});

test('the answer block is told when the figures are recomputed', () => {
	const page = shown(days);
	let told = 0;
	page.state.on_render = () => told++;
	page.context.compute_manifest_metrics();
	assert.equal(told, 1);
});

test('an application really named like a system row is counted, the system rows are not', () => {
	const series = shown({
		'2026-09-02': {
			_sys: { chars: 100 },
			_system: { chars: 200 },
			'~_sys': { chars: 1 },
			'~_system': { chars: 2 }
		}
	}).state.time_series;
	assert.equal(series['2026-09-02'].chars, 3);
});

test('a day of one millisecond or under one word per minute is still part of the speed trend', () => {
	const slow = { chars: 20, time: 60000 };
	assert.equal(direction(shown(trendDays(slow, { chars: 10, time: 1 })), 'wpm_trend'), 'up');
	// Half a word per minute, then four: the slow day is a real point of the curve.
	const crawl = { chars: 10, time: 240000 };
	assert.equal(direction(shown(trendDays(crawl, slow)), 'wpm_trend'), 'up');
});

test('the manifest speed is exact, down to a single measured millisecond', () => {
	const read = (app) => {
		const page = shown({ '2026-09-02': { a: app } });
		page.context.compute_manifest_metrics();
		return page.state.average_wpm;
	};
	assert.equal(read({ chars: 300, time: 60000 }), 60);
	assert.equal(read({ chars: 10, time: 1 }), 120000);
});

test('recomputed figures redraw the charts', () => {
	const page = shown(days);
	let drawn = 0;
	page.context.render_charts = () => drawn++;
	page.context.compute_manifest_metrics();
	assert.equal(drawn, 1);
});

test('a share rising by exactly one percent of its highest day reads stable', () => {
	for (const [chars, first, second] of [
		[500, 297, 300],
		[700, 99, 100]
	]) {
		const shares = (part) => ({ chars, hs_chars: part, llm_chars: part });
		const page = shown(trendDays(shares(first), shares(second)));
		assert.equal(direction(page, 'hs_trend'), 'stable', `${first} of ${chars}`);
		assert.equal(direction(page, 'llm_trend'), 'stable', `${first} of ${chars}`);
	}
});

test('a speed rising by exactly one percent of its fastest day reads stable', () => {
	for (const [first, second] of [
		[495, 500],
		[1485, 1500]
	]) {
		const at = (chars) => ({ chars, time: 60000 });
		const page = shown(trendDays(at(first), at(second)));
		assert.equal(direction(page, 'wpm_trend'), 'stable', `${first} characters`);
	}
});

report('typing metrics manifest figures');
