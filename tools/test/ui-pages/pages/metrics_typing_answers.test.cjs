// tools/test/ui-pages/pages/metrics_typing_answers.test.cjs

/**
 * ==============================================================================
 * MODULE: Whole Answers Of The Typing Window Test
 * DESCRIPTION:
 * Each view of the typing metrics opens on a sentence, a figure and a drawing:
 * every word, head and column of them, from data small enough to count by hand.
 *
 * ROOT CAUSE ENCODED:
 * Two days, hours or applications that tie, a day of one character and a source
 * never used are where a true sentence about the reader becomes a false one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadMetricsTypingPage } = require('../../support/metrics-apps-page.cjs');
const { readAnswers } = require('../support/metrics_answers_page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-typing-answers');
// Joined: a prefix written whole would read as a use of every text under it.
const U = ['ui_typing', ''].join('.');
const A = ['ui_typing', 'answer', ''].join('.');

/** The typing page over a state; ask(view) reads a whole answer. */
function typing(state = {}) {
	const page = loadMetricsTypingPage();
	const { evaluate, whole } = readAnswers(page);
	const set = (more) => {
		page.context.__state = more;
		evaluate('Object.assign(app_state, __state)');
	};
	set({ data: {}, time_series: {}, hourly_series: {}, ...state });
	const ask = (view) => {
		const { writes, ...answer } = whole(page.context.typing_answer(view));
		return answer;
	};
	return { ...page, evaluate, set, ask };
}
const MARCH = ['2026-03-01', '2026-03-02', '2026-03-03'];
const daysOf = (...days) => Object.fromEntries(days.map((day, at) => [MARCH[at], day]));
const DATES = ['1 mars', '2 mars', '3 mars'];
const upTo = (count) => Array.from({ length: count }, (_, at) => at);

test('the speed, steady', () => {
	const page = typing({ average_wpm: 42, time_series: daysOf({}, {}) });
	page.context.day_speed = () => 42;
	const { chart, points, ...words } = page.ask('overview');
	assert.deepEqual(words, {
		title: `${A}speed_steady|42`,
		note: '',
		figure: '42,0',
		from: 'same: #wpm_val',
		unit: `${A}speed_unit`
	});
	assert.deepEqual([chart.label, chart.head], [`${U}h3_speed`, [`${A}day`, `${A}speed_unit`]]);
	assert.deepEqual(points, [
		[DATES[0], 42],
		[DATES[1], 42]
	]);
});

test('the speed by application, one word a minute apart', () => {
	const page = typing();
	page.context.__apps = [
		{ name: 'Slow', cpm: 1 },
		{ name: 'None', cpm: 0 },
		{ name: 'Mail', cpm: 195 },
		{ name: 'Web', cpm: 200 }
	];
	page.evaluate('_apps_data = __apps');
	assert.deepEqual(page.ask('speed'), {
		title: `${A}speed_app|Web`,
		figure: '40,0',
		unit: `${A}speed_in|Web`,
		points: [
			['Web', 40],
			['Mail', 39],
			['Slow', 0.2]
		],
		chart: { label: `${U}h3_speed`, head: [`${A}app`, `${U}unit_mpm`], every: true }
	});
	page.context.__apps = upTo(14).map((at) => ({ name: `App${at}`, cpm: 100 - at }));
	page.evaluate('_apps_data = __apps');
	assert.equal(page.ask('speed').points.length, 12);
});

test('the errors of a day of one key', () => {
	const page = typing({ time_series: daysOf({ daily_chars: 1 }) });
	page.context.day_precision = () => 90;
	const { chart, points, ...words } = page.ask('errors');
	assert.deepEqual(words, {
		title: `${A}errors|10,0`,
		note: '',
		figure: '90,0 %',
		unit: `${A}errors_unit`
	});
	assert.deepEqual([chart.label, chart.head], [`${U}h3_precision`, [`${A}day`, `${A}errors_unit`]]);
	assert.deepEqual(points, [[DATES[0], 90]]);
});

test('the best day, the first of two alike', () => {
	const raw = (raw_chars) => ({ raw_chars });
	assert.deepEqual(typing({ time_series: daysOf(raw(1), raw(9), raw(9)) }).ask('records'), {
		title: `${A}records|2 mars`,
		figure: '9',
		unit: `${A}records_unit`,
		points: [
			[DATES[0], 1],
			[DATES[1], 9],
			[DATES[2], 9]
		],
		chart: { label: `${A}records_chart`, head: [`${A}day`, `${U}col_chars`], ordered: true }
	});
});

test('the best hour, the first of two alike, and the hour after it', () => {
	const at = (...hours) => ({
		hourly_series: {
			'00': { c: 0 },
			...Object.fromEntries(hours.map(([hour, c]) => [hour, { c }])),
			22: { c: 0 }
		}
	});
	assert.deepEqual(typing(at(['08', 1], ['09', 4], ['10', 4], ['11', 1])).ask('rhythm'), {
		title: `${A}rhythm|09 h|10 h`,
		figure: '40 %',
		unit: `${A}rhythm_unit`,
		points: [
			['08 h', 1],
			['09 h', 4],
			['10 h', 4],
			['11 h', 1]
		],
		chart: { label: `${A}rhythm_chart`, head: [`${A}hour`, `${U}col_chars`], ordered: true }
	});
	assert.equal(typing(at(['23', 5])).ask('rhythm').title, `${A}rhythm|23 h|00 h`);
});

/** Gives the page the applications the filters keep. */
const through = (page, apps) => {
	page.context._foreach_filtered_app = (each) =>
		apps.forEach(([name, app]) => each(app, 'day', name));
};

test('the sessions, one alone included', () => {
	const page = typing();
	through(page, [
		['Mail', { session_count_total: 1, session_total_active_ms: 200 }],
		['Web', { session_count_total: 1 }],
		['Idle', {}]
	]);
	page.context.duration_text = (ms) => `${ms} ms`;
	assert.deepEqual(page.ask('sessions'), {
		title: `${A}sessions|100 ms`,
		figure: '2',
		unit: `${U}unit_sessions`,
		points: [
			['Mail', 1],
			['Web', 1]
		],
		chart: { label: `${U}h2_sessions`, head: [`${A}app`, `${U}unit_sessions`], every: true }
	});
});

test('the most typed letter and the most typed word', () => {
	const page = typing({
		data: { c: { e: { count: 3 }, a: { count: 1 } }, w: { le: { count: 3 }, un: { count: 1 } } }
	});
	const most = (sentence, unit, head, first, second) => ({
		title: `${A}${sentence}|${first}`,
		figure: '75,0 %',
		unit: `${A}${unit}`,
		points: [
			[first, 3],
			[second, 1]
		],
		chart: { label: `${A}${unit}_chart`, head: [`${A}${head}`, `${A}times`] }
	});
	assert.deepEqual(page.ask('keyboard'), most('keyboard', 'keyboard_unit', 'key', 'e', 'a'));
	assert.deepEqual(page.ask('words'), most('words', 'words_unit', 'word', 'le', 'un'));
});

test('the head of the table on screen', () => {
	const rendered_list = [
		{ key: 'a', count: 1 },
		{ key: 'e', count: 3 }
	];
	const page = typing({ current_tab: 'c', rendered_list });
	page.elements.set('tab_c', { dataset: { i18n: 'letters' } });
	assert.deepEqual(page.ask('tables'), {
		title: `${A}tables|e`,
		figure: '75,0 %',
		unit: `${A}tables_unit|letters`,
		points: [
			['e', 3],
			['a', 1]
		],
		chart: { label: 'letters', head: ['letters', `${A}times`] }
	});
});

const FINGERS = ['r_pinky', 'r_ring', 'r_mid', 'r_idx', 'l_idx', 'l_mid', 'l_ring', 'l_pinky'];

test('the load of each finger, the first of two alike', () => {
	const page = typing();
	page.context.finger_full_name = (finger) => finger;
	const usage = [5, 20, 20, 15, 10, 5, 3, 2];
	page.context.__usage = FINGERS.map((finger, at) => ({ finger, usage_pct: usage[at] }));
	page.evaluate('_dist_data = __usage');
	assert.deepEqual(page.ask('load'), {
		title: `${A}load|r_ring`,
		note: `${A}load_note|10,0 %`,
		figure: '20,0 %',
		unit: `${A}load_unit`,
		points: FINGERS.map((finger, at) => [finger, usage[at]]),
		chart: {
			label: `${A}load_chart`,
			head: [`${U}sfb_table_finger`, `${A}load_unit`],
			every: true,
			target: { name: '', values: Array(8).fill(10) }
		}
	});
});

test('the pairs of one finger', () => {
	const page = typing({ sfb_share: 2 });
	page.evaluate("_sfb_data = [{ pair: 'ed', count: 1 }, { pair: 'un', count: 4 }]");
	assert.deepEqual(page.ask('sequences'), {
		title: `${A}sequences|2,0`,
		note: `${A}sequences_note|un`,
		figure: '2,0 %',
		unit: `${A}sequences_unit`,
		points: [
			['un', 4],
			['ed', 1]
		],
		chart: { label: `${A}sequences_chart`, head: [`${U}sfb_table_pair`, `${A}times`] }
	});
});

test('the two streaks, one that never happened included', () => {
	const page = typing();
	page.elements.get('wellness_val').textContent = 'Fine';
	through(page, [
		['Mail', { same_hand_streak_max: 3 }],
		['Web', {}]
	]);
	assert.deepEqual(page.ask('health'), {
		title: `${A}health|Fine`,
		note: `${A}health_note`,
		points: [
			[`${U}lbl_same_finger_streak`, 0],
			[`${U}lbl_same_hand_streak`, 3]
		],
		chart: {
			label: `${A}health_note`,
			head: [`${A}signal`, `${U}unit_keyspressed`],
			every: true,
			target: { name: '', values: [6, 12] }
		}
	});
	through(page, [['Web', { same_finger_streak_max: 2 }]]);
	assert.deepEqual(page.ask('health'), { title: `${A}nothing` });
});

test('what was saved, without what triggered it', () => {
	const page = typing({
		time_series: daysOf({ chars: 20, hs_chars: 3 }, { chars: 20, llm_chars: 8, llm_input_chars: 1 })
	});
	page.elements.get('roi_time_saved').textContent = '5 min';
	assert.deepEqual(page.ask('gains'), {
		title: `${A}gains|5 min`,
		note: `${A}gains_note`,
		figure: '25,0 %',
		unit: `${A}gains_unit`,
		points: [
			[DATES[0], 3],
			[DATES[1], 7]
		],
		chart: {
			label: `${U}unit_chars_saved`,
			head: [`${A}day`, `${U}unit_chars_saved`],
			ordered: true
		}
	});
});

test('the share of each source, a day of one character included', () => {
	const day = (chars, own) => ({ chars, hs_chars: own, llm_chars: own });
	const page = typing({ time_series: daysOf(day(1, 1), day(0, 0), day(3, 0)) });
	const unit = `${U}unit_activations`;
	for (const [view, source] of [
		['hotstrings', 'hs'],
		['ai', 'llm']
	]) {
		page.elements.get(`${source}_val`).textContent = `7 ${unit}`;
		const { chart, points, ...words } = page.ask(view);
		assert.deepEqual(words, { title: `${A}${source}|25,0 %`, figure: '7', unit });
		const label = `${A}${source}_chart`;
		assert.deepEqual([chart.label, chart.head], [label, [`${A}day`, label]]);
		assert.deepEqual(points, [
			[DATES[0], 100],
			[DATES[2], 0]
		]);
	}
});

test('the months of the store', () => {
	const page = typing();
	page.context.metrics_manifest = { '2026-01-31': {}, '2026-03-01': {}, '2026-03-02': {} };
	assert.deepEqual(page.ask('store'), {
		title: `${A}store|janvier 2026`,
		figure: '3',
		unit: `${A}store_unit`,
		points: [
			['janv.', 1],
			['mars', 2]
		],
		chart: {
			label: `${A}store_chart`,
			head: [`${A}month`, `${A}store_unit`],
			every: true,
			ordered: true
		}
	});
});

test('the overview leads to its three views, each in its hue', () => {
	const page = typing();
	page.context.show_typing_view = () => {};
	page.context.typing_answer = (view) =>
		({
			errors: { title: 'E', figure: '1', unit: 'u' },
			gains: { title: 'G' },
			load: { title: 'L' }
		})[view];
	page.context.render_answer_leads();
	const lead = (hue, view, words) =>
		`<li class="subject-${hue}"><button type="button" onclick="show_typing_view('${view}')">${words}</button></li>`;
	assert.equal(
		page.elements.get('answer_leads').innerHTML,
		lead('orange', 'errors', '<strong>1</strong> u<small>E</small>') +
			lead('violet', 'gains', '<small>G</small>') +
			lead('red', 'load', '<small>L</small>')
	);
});

run();
