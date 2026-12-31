// tools/test/outside_lots/pages/typing_habits.test.cjs

/**
 * ==============================================================================
 * MODULE: Typing Habits Test
 * DESCRIPTION:
 * The sentences of the typing page about habits: the fingers, the pairs, the streaks,
 * what was saved, the shortcuts, the AI and what is stored.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	NOTHING,
	a,
	answer,
	context,
	days,
	elements,
	filtered,
	given,
	t
} = require('../support/typing_facts.cjs');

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
	given({ time_series: days({ chars: 10, hs_chars: 5 }) });
	assert.deepEqual(answer('gains').drawing.points, [['1 mars', 5]], 'nothing triggered it');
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
	// A day whose count is damaged has no share.
	const shares = { hs_chars: 1, llm_chars: 0 };
	given({ time_series: days({ chars: 4, ...shares }, { chars: -2, ...shares }) });
	assert.deepEqual(answer('hotstrings').drawing.points, [['1 mars', 25]]);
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
