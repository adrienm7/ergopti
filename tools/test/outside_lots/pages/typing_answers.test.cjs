// tools/test/outside_lots/pages/typing_answers.test.cjs

/**
 * ==============================================================================
 * MODULE: Typing Answers Test
 * DESCRIPTION:
 * The sentence, the figure, its unit and the drawing that open each view of the
 * typing window, word for word: a share over the wrong total, or a unit that is
 * another view's, is a false claim about how the user types.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { test } = require('node:test');
const { typingPage } = require('../support/statistics_page.cjs');
const { plain } = require('../support/page_scripts.cjs');

const MINUTE = 60000;
const NOTHING = { title: 'ui_typing.answer.nothing' };
const page = typingPage();
const { context, elements, read, set } = page;
for (const kind of ['columns', 'line'])
	context.AnswerCharts[kind] = (chart, size) => ({ kind, chart, size });

/** Gives the page what a view reads: fields of its state, then its own variables. */
function given(state, variables = {}) {
	context.__state = { data: {}, time_series: {}, ...state };
	vm.runInContext('Object.assign(app_state, __state)', context);
	set(variables);
}

/** The answer of a view, its drawing asked for. */
function answer(view) {
	const { draw, ...said } = context.typing_answer(view);
	const texts = Object.fromEntries(Object.entries(said).map(([name, text]) => [name, read(text)]));
	if (!draw) return texts;
	const { kind, chart, size } = draw('the size');
	assert.equal(size, 'the size');
	const { points, format, axis, head, label, valuesLabel, smooth, marks, bounds, ...more } = chart;
	assert.equal(read(valuesLabel), 'common.chart_values');
	return {
		...texts,
		drawing: {
			kind,
			label: read(label),
			head: plain(head).map(read),
			points: plain(points).map(({ name, value }) => [read(name), value]),
			format: read(format(12.34)),
			...(axis && { axis: read(axis(12.34)) }),
			...plain(more)
		}
	};
}
const t = (key) => `ui_typing.${key}`;
const a = (key) => t(`answer.${key}`);
const day = (values) => ({ chars: 0, daily_chars: 0, wpm_chars: 0, time_ms: 0, ...values });
const days = (...values) =>
	Object.fromEntries(values.map((value, index) => [`2026-03-0${index + 1}`, day(value)]));

test('a view that does not exist is an error, one without data waits', () => {
	assert.throws(() => context.typing_answer('other'), {
		message: 'answers.js: no answer for the view other'
	});
	given({ data: null });
	assert.equal(context.typing_answer('speed'), null);
	given({ time_series: null });
	assert.equal(context.typing_answer('speed'), null);
});

test('the speed is the one of the selection, over its days', () => {
	given({
		average_wpm: 61.26,
		time_series: days({ wpm_chars: 300, time_ms: MINUTE }, { wpm_chars: 310, time_ms: MINUTE })
	});
	assert.deepEqual(answer('overview'), {
		title: `${a('speed_steady')} value=61`,
		note: '',
		figure: '61,3',
		from: 'same: #wpm_val',
		unit: a('speed_unit'),
		drawing: {
			kind: 'line',
			label: t('h3_speed'),
			head: [a('day'), a('speed_unit')],
			points: [
				['1 mars', 60],
				['2 mars', 62]
			],
			format: '12,3',
			axis: '12'
		}
	});
});

test('the fastest application is named alone, unless another one is as fast', () => {
	const apps = (...speeds) =>
		given({}, { _apps_data: speeds.map((cpm, index) => ({ name: `App ${index + 1}`, cpm })) });
	apps(250, 300, 0, -5);
	assert.deepEqual(answer('speed'), {
		title: `${a('speed_app')} app=App 2`,
		figure: '60,0',
		unit: `${a('speed_in')} app=App 2`,
		drawing: {
			kind: 'columns',
			label: t('h3_speed'),
			head: [a('app'), t('unit_mpm')],
			points: [
				['App 2', 60],
				['App 1', 50]
			],
			format: '12,3',
			axis: '12',
			every: true
		}
	});
	const title = (...speeds) => (apps(...speeds), answer('speed').title);
	assert.equal(title(300, 295), `${a('speed_app')} app=App 1`, 'one word a minute apart');
	assert.equal(title(300, 296), `${a('speed_near')} app=App 1 other=App 2`);
	apps(5, 1);
	assert.equal(answer('speed').drawing.points.length, 2, 'however slow, both are typed in');
	apps(...Array.from({ length: 14 }, (_, index) => 100 + index));
	assert.equal(answer('speed').drawing.points.length, 12);
});

test('the right keys of a day weigh what it typed', () => {
	context.day_precision = ({ share }) => share ?? null;
	given({
		time_series: days(
			{ share: 90, daily_chars: 100 },
			{ share: 98, daily_chars: 300 },
			{ daily_chars: 9 }
		)
	});
	const said = answer('errors');
	assert.deepEqual(said, {
		title: `${a('errors')} count=4,0`,
		note: '',
		figure: '96,0 %',
		unit: a('errors_unit'),
		drawing: {
			kind: 'line',
			label: t('h3_precision'),
			head: [a('day'), a('errors_unit')],
			points: [
				['1 mars', 90],
				['2 mars', 98]
			],
			format: '12,3 %',
			axis: '12'
		}
	});
});

test('the best day is the first of the longest', () => {
	given({
		time_series: days({ raw_chars: 5 }, { raw_chars: 9 }, { raw_chars: 9 }, { raw_chars: 0 })
	});
	assert.deepEqual(answer('records'), {
		title: `${a('records')} day=2 mars`,
		figure: '9',
		unit: a('records_unit'),
		drawing: {
			kind: 'columns',
			label: a('records_chart'),
			head: [a('day'), t('col_chars')],
			points: [
				['1 mars', 5],
				['2 mars', 9],
				['3 mars', 9]
			],
			format: '12',
			ordered: true
		}
	});
});

test('the busiest hour is drawn among the hours used, in their order', () => {
	const hours = (used) =>
		given({
			hourly_series: Object.fromEntries(
				Array.from({ length: 24 }, (_, hour) => [String(hour).padStart(2, '0'), {}]).map(
					([hour], index) => [hour, { c: used[index] }]
				)
			)
		});
	hours({ 8: 1, 10: 3, 11: 3, 12: 1 });
	assert.deepEqual(answer('rhythm'), {
		title: `${a('rhythm')} hour=10 h next=11 h`,
		figure: '38 %',
		unit: a('rhythm_unit'),
		drawing: {
			kind: 'columns',
			label: a('rhythm_chart'),
			head: [a('hour'), t('col_chars')],
			points: [
				['08 h', 1],
				['09 h', 0],
				['10 h', 3],
				['11 h', 3],
				['12 h', 1]
			],
			format: '12',
			ordered: true
		}
	});
	hours({ 23: 1 });
	assert.deepEqual(
		[answer('rhythm').title, answer('rhythm').drawing.points],
		[`${a('rhythm')} hour=23 h next=00 h`, [['23 h', 1]]]
	);
	// The host may give the hours in any order.
	given({ hourly_series: { 11: { c: 2 }, '09': { c: 5 }, 10: { c: 1 } } });
	assert.deepEqual(
		answer('rhythm').drawing.points.map(([name]) => name),
		['09 h', '10 h', '11 h']
	);
	hours({});
	assert.deepEqual(answer('rhythm'), NOTHING);
});

/** The applications the filters leave, day after day. */
const filtered = (...apps) =>
	(context._foreach_filtered_app = (visit) =>
		apps.forEach(([name, app]) => visit(app, '2026-03-01', name)));

test('the sessions of an application add up over the days', () => {
	given({});
	filtered(
		['Mail', { session_count_total: 1, session_total_active_ms: 6 * MINUTE }],
		['Web', { session_count_total: 2, session_total_active_ms: 2 * MINUTE }],
		['Mail', { session_count_total: 2 }],
		['Idle', {}]
	);
	const length = context.duration_text((8 * MINUTE) / 5);
	assert.deepEqual(answer('sessions'), {
		title: `${a('sessions')} duration=${read(length)}`,
		figure: '5',
		unit: t('unit_sessions'),
		drawing: {
			kind: 'columns',
			label: t('h2_sessions'),
			head: [a('app'), t('unit_sessions')],
			points: [
				['Mail', 3],
				['Web', 2]
			],
			format: '12',
			every: true
		}
	});
	filtered(
		...Array.from({ length: 14 }, (_, index) => [`App ${index}`, { session_count_total: 1 }])
	);
	assert.equal(answer('sessions').drawing.points.length, 12);
});

test('the letter and the word most typed are shares of the letters and of the words', () => {
	const counts = (values) =>
		Object.fromEntries(Object.entries(values).map(([name, count]) => [name, { count }]));
	given({ data: { c: counts({ a: 1, e: 3, '.': 50 }), w: counts({ le: 1, 'l’été': 1, 42: 50 }) } });
	const drawing = (unit, head, points) => ({
		kind: 'columns',
		label: a(`${unit}_chart`),
		head: [a(head), a('times')],
		points,
		format: '12'
	});
	assert.deepEqual(answer('keyboard'), {
		title: `${a('keyboard')} name=e`,
		figure: '75,0 %',
		unit: a('keyboard_unit'),
		drawing: drawing('keyboard_unit', 'key', [
			['e', 3],
			['a', 1]
		])
	});
	assert.deepEqual(answer('words'), {
		title: `${a('words')} name=le`,
		figure: '50,0 %',
		unit: a('words_unit'),
		drawing: drawing('words_unit', 'word', [
			['le', 1],
			['l’été', 1]
		])
	});
	const many = Object.fromEntries([...'abcdefghijklmn'].map((name) => [name, 1]));
	given({ data: { c: counts(many) } });
	assert.equal(answer('keyboard').drawing.points.length, 12);
	assert.deepEqual(answer('words'), NOTHING);
});

test('the table on screen names the head of its own list', () => {
	elements.set('tab_c', { dataset: { i18n: 'ui_typing.tab_c' } });
	const list = [
		{ key: 'b', count: 1 },
		{ key: ' ', count: 3 },
		{ key: 'z', count: 0 }
	];
	given({ current_tab: 'c', rendered_list: list });
	assert.deepEqual(answer('tables'), {
		title: `${a('tables')} name=key_name.space`,
		figure: '75,0 %',
		unit: `${a('tables_unit')} table=ui_typing.tab_c`,
		drawing: {
			kind: 'columns',
			label: 'ui_typing.tab_c',
			head: ['ui_typing.tab_c', a('times')],
			points: [
				['key_name.space', 3],
				['b', 1]
			],
			format: '12'
		}
	});
});

test('the load of each finger is set against an even share of eight', () => {
	const fingers = (usage) =>
		given(
			{},
			{ _dist_data: Object.entries(usage).map(([finger, usage_pct]) => ({ finger, usage_pct })) }
		);
	fingers({ l_idx: 30, r_idx: 30, r_pinky: 12, l_thumb: 90 });
	const name = (id) => `layout_analysis.finger.${id}`;
	assert.deepEqual(answer('load'), {
		title: `${a('load')} finger=${name('li')}`,
		note: `${a('load_note')} share=9,0 %`,
		figure: '30,0 %',
		unit: a('load_unit'),
		drawing: {
			kind: 'columns',
			label: a('load_chart'),
			head: [t('sfb_table_finger'), a('load_unit')],
			// From the left pinky to the right one, as the hands lie on the keyboard.
			points: [
				[name('lp'), 12],
				[name('lr'), 0],
				[name('lm'), 0],
				[name('li'), 30],
				[name('ri'), 30],
				[name('rm'), 0],
				[name('rr'), 0],
				[name('rp'), 0]
			],
			format: '12,3 %',
			axis: '12 %',
			every: true,
			target: { name: '', values: Array(8).fill(9) }
		}
	});
	fingers({ l_thumb: 90 });
	assert.deepEqual(answer('load'), NOTHING, 'the thumbs are not counted');
});

test('the pairs of one finger are named from the most frequent', () => {
	const pairs = Array.from({ length: 13 }, (_, index) => ({ pair: `p${index}`, count: index + 1 }));
	given({ sfb_share: 1.26 }, { _sfb_data: pairs });
	const { drawing, ...said } = answer('sequences');
	assert.deepEqual(said, {
		title: `${a('sequences')} count=1,3`,
		note: `${a('sequences_note')} pair=p12`,
		figure: '1,3 %',
		unit: a('sequences_unit')
	});
	assert.deepEqual(
		[
			drawing.kind,
			drawing.label,
			drawing.head,
			drawing.points.length,
			drawing.points[0],
			drawing.format
		],
		['columns', a('sequences_chart'), [t('sfb_table_pair'), a('times')], 12, ['p12', 13], '12']
	);
});

test('the two streaks are set against the limits of the signal', () => {
	given({});
	elements.set('wellness_val', { textContent: ' good ' });
	filtered(
		['Mail', { same_finger_streak_max: 4, same_hand_streak_max: 9 }],
		['Web', { same_finger_streak_max: 2 }]
	);
	assert.deepEqual(answer('health'), {
		title: `${a('health')} signal=good`,
		note: a('health_note'),
		drawing: {
			kind: 'columns',
			label: a('health_note'),
			head: [a('signal'), t('unit_keyspressed')],
			points: [
				[t('lbl_same_finger_streak'), 4],
				[t('lbl_same_hand_streak'), 9]
			],
			format: '12',
			every: true,
			target: { name: '', values: [6, 12] }
		}
	});
	filtered(['Mail', { same_hand_streak_max: 1 }]);
	assert.deepEqual(
		answer('health').drawing.points.map(([, value]) => value),
		[0, 1]
	);
	filtered(['Mail', { same_finger_streak_max: 3 }]);
	assert.deepEqual(answer('health'), NOTHING);
	filtered();
	assert.deepEqual(answer('health'), NOTHING);
});

test('what was saved is a share of the whole text', () => {
	elements.set('roi_time_saved', { textContent: ' 3 min ' });
	given({
		time_series: days(
			{ chars: 60, hs_chars: 30, hs_input_chars: 10 },
			{ chars: 40, llm_chars: 7, llm_input_chars: 2 },
			{ chars: 100, hs_chars: 1, hs_input_chars: 5, llm_chars: 1 }
		)
	});
	assert.deepEqual(answer('gains'), {
		title: `${a('gains')} duration=3 min`,
		note: a('gains_note'),
		figure: '13,0 %',
		unit: a('gains_unit'),
		drawing: {
			kind: 'columns',
			label: t('unit_chars_saved'),
			head: [a('day'), t('unit_chars_saved')],
			points: [
				['1 mars', 20],
				['2 mars', 5],
				['3 mars', 1]
			],
			format: '12',
			ordered: true
		}
	});
});

test('the share of the shortcuts and of the AI is over the text of each day', () => {
	const unit = t('unit_activations');
	given({
		time_series: days(
			{ chars: 1, hs_chars: 1, llm_chars: 0 },
			{ chars: 99, hs_chars: 24, llm_chars: 50 },
			{ chars: 0, hs_chars: 0, llm_chars: 0 }
		)
	});
	for (const [view, source, used, share, points] of [
		['hotstrings', 'hs', 'hs_val', '25,0 %', [100, (24 / 99) * 100]],
		['ai', 'llm', 'llm_val', '50,0 %', [0, (50 / 99) * 100]]
	]) {
		// The card writes its figure with its unit: the answer shows them apart.
		elements.set(used, { textContent: `7 ${context._t(unit)}` });
		const said = answer(view);
		assert.deepEqual(said, {
			title: `${a(source)} share=${share}`,
			figure: '7',
			unit,
			drawing: {
				kind: 'line',
				label: a(`${source}_chart`),
				head: [a('day'), a(`${source}_chart`)],
				points: [
					['1 mars', points[0]],
					['2 mars', points[1]]
				],
				format: '12,3 %',
				axis: '12'
			}
		});
	}
	given({ time_series: days({ chars: 5, hs_chars: 0, llm_chars: 0 }) });
	assert.deepEqual(answer('ai'), NOTHING);
});

test('the store counts its days month by month', () => {
	given({});
	context.metrics_manifest = {
		'2026-02-10': {},
		'2025-12-01': {},
		'2026-02-11': {},
		total: {},
		'2026-02-110': {},
		'x2026-02-11': {}
	};
	assert.deepEqual(answer('store'), {
		title: `${a('store')} since=décembre 2025`,
		figure: '3',
		unit: a('store_unit'),
		drawing: {
			kind: 'columns',
			label: a('store_chart'),
			head: [a('month'), a('store_unit')],
			points: [
				['déc.', 1],
				['févr.', 2]
			],
			format: '12',
			every: true,
			ordered: true
		}
	});
});

test('the overview leads to three views, each in its own hue', () => {
	let written = 0;
	let html = '';
	elements.set('answer_leads', {
		get innerHTML() {
			return html;
		},
		set innerHTML(value) {
			written += 1;
			html = value;
		}
	});
	const answers = {
		errors: { title: '<title>', figure: '<9>', unit: '<%>' },
		gains: { title: 'gains' },
		load: { title: 'load', figure: '3', unit: 'u' }
	};
	context.typing_answer = (view) => answers[view];
	const { show_typing_view: show } = context;
	context.show_typing_view = undefined;
	context.render_answer_leads();
	assert.equal(written, 0, 'a summary that would open nothing is not written');
	context.show_typing_view = show ?? (() => {});
	context.render_answer_leads();
	const button = (hue, view, rest) =>
		`<li class="subject-${hue}"><button type="button" onclick="show_typing_view('${view}')">${rest}</button></li>`;
	const wanted =
		button('orange', 'errors', '<strong>&lt;9&gt;</strong> &lt;%&gt;<small>&lt;title&gt;</small>') +
		button('violet', 'gains', '<small>gains</small>') +
		button('red', 'load', '<strong>3</strong> u<small>load</small>');
	assert.equal(html, wanted);
	context.render_answer_leads();
	assert.equal(written, 1, 'the same summaries are not written again: the focus would be lost');
	elements.delete('answer_leads');
	context.render_answer_leads();
});
