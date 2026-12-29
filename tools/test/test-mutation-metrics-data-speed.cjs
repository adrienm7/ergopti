// tools/test/test-mutation-metrics-data-speed.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Speed Card
 * DESCRIPTION:
 * Publishes pause buckets to the real page and reads the speed card: speed
 * without pauses, both volumes, the formula it explains and its fallback.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { TODAY, typingPage, words, runner } = require('./support/metrics-data-page.cjs');

const { test, report } = runner();

const buckets = (ms) => Object.fromEntries([1000, 2000, 5000, 60000].map((t) => [t, ms]));

/** One application day with the same counters in every pause bucket. */
function timed(chars, time, transitions, extra = {}) {
	return { chars, time_buckets: buckets(time), credited_buckets: buckets(transitions), ...extra };
}

/** The whole set of counters of one day with both sources. */
const sourced = () =>
	timed(10, 1000, 9, {
		hs_chars: 50,
		hs_input_chars: 4,
		llm_chars: 30,
		llm_input_chars: 2,
		hs_input_time_buckets: buckets(200),
		hs_input_credited_buckets: buckets(2),
		llm_input_time_buckets: buckets(100),
		llm_input_credited_buckets: buckets(1)
	});

function shown(days, { hs = false, llm = false, pause, today, before } = {}) {
	const page = typingPage();
	page.toggle('btn_toggle_hs', hs);
	page.toggle('btn_toggle_llm', llm);
	if (pause !== undefined) page.element('pause_threshold').value = pause;
	if (before) before(page);
	page.publish(days, today ? { today, today_date: TODAY } : {});
	return page;
}

const day = (app) => ({ '2026-09-02': { a: app } });

/** The words and characters per minute of the card, as written. */
function speed(page) {
	const match = /^(\S+(?: \d{3})*,\d) MPM (.+?) CPM/.exec(page.text('wpm_val'));
	assert.ok(match, page.text('wpm_val'));
	return [match[1], match[2]];
}

/** The explanation shown beside each of the two speeds. */
function tips(page) {
	return [...page.html('wpm_val').matchAll(/<small class="tooltiptext">([\s\S]*?)<\/small>/g)].map(
		(match) => match[1]
	);
}

const t = (page, key) => page.context._t(['ui_typing', key].join('.'));

test('speed counts transitions over the time without pauses', () => {
	const page = shown(day(timed(100, 30000, 99)));
	assert.deepEqual(speed(page), ['39,6', '198']);
	assert.equal(page.state.average_wpm, 39.6);
});

test('a shown source replaces its trigger time and transitions by what it wrote', () => {
	const cpm = (options) => speed(shown(day(sourced()), options))[1];
	assert.equal(cpm({}), '540');
	// (9 - 2 + 46) characters over 0,8 s.
	assert.equal(cpm({ hs: true }), '3 975');
	// (9 - 1 + 28) over 0,9 s.
	assert.equal(cpm({ llm: true }), '2 400');
	// (9 - 3 + 46 + 28) over 0,7 s.
	assert.equal(cpm({ hs: true, llm: true }), '6 857');
});

test('the card gives the characters typed and those that appeared', () => {
	const page = shown(day(sourced()), { hs: true });
	assert.equal(
		page.text('global_details'),
		`10 ${t(page, 'cpm_unit_raw_chars')} 84 ${t(page, 'cpm_unit_output_chars')}`
	);
});

test('counters of several days, applications and today add up', () => {
	const page = shown(
		{
			'2026-09-02': { a: sourced(), '~b': sourced(), _sys: sourced(), _system: sourced() },
			'2026-09-03': { a: sourced() }
		},
		{ hs: true, llm: true, today: { a: sourced(), c: sourced() } }
	);
	assert.equal(speed(page)[1], '6 857');
	assert.equal(
		page.text('global_details'),
		`50 ${t(page, 'cpm_unit_raw_chars')} 420 ${t(page, 'cpm_unit_output_chars')}`
	);
	const tip = words(tips(page)[0]);
	assert.match(tip, / 30 transitions /);
	assert.match(tip, /\+ HS : 230 /);
	assert.match(tip, /\+ IA : 140 /);
	assert.match(tip, /= 400 /);
});

test('only the period and the applications chosen enter the speed', () => {
	const days = {
		'2026-09-01': { a: timed(1, 1000, 1) },
		'2026-09-02': { a: timed(1, 1000, 2), b: timed(1, 1000, 50) },
		'2026-09-03': { a: timed(1, 1000, 1) }
	};
	const page = shown(days);
	page.apps('a');
	page.period('2026-09-02', '2026-09-02');
	page.context.recompute_speed_kpi();
	assert.equal(speed(page)[1], '120');
	page.period('', '2026-09-01');
	page.context.recompute_speed_kpi();
	assert.equal(speed(page)[1], '60');
	page.period('2026-09-03', '');
	page.context.recompute_speed_kpi();
	assert.equal(speed(page)[1], '60');
});

test('today enters only a period that holds today', () => {
	const today = { a: timed(1, 1000, 100) };
	const page = shown(day(timed(1, 1000, 2)), { today });
	const read = (start, end) => {
		page.period(start, end);
		page.context.recompute_speed_kpi();
		return speed(page)[1];
	};
	assert.equal(read('', ''), '3 060');
	assert.equal(read('', TODAY), '3 060');
	assert.equal(read(TODAY, ''), '6 000');
	assert.equal(read('', '2026-09-06'), '120');
	page.period('2026-09-08', '');
	page.context.recompute_speed_kpi();
	assert.equal(speed(page)[1], '120', 'nothing to count keeps the last figure');
	page.apps('b');
	read('', '');
	assert.equal(speed(page)[1], '120', 'a live application left out is not counted');
});

test('an unlisted history is read straight from the manifest', () => {
	const page = shown(day(timed(1, 1000, 2)));
	page.state.manifest_dates_sorted = [];
	page.context.metrics_manifest = { '2026-09-02': { a: timed(1, 1000, 3) }, '2026-09-04': null };
	page.period('', '');
	page.context.recompute_speed_kpi();
	assert.equal(speed(page)[1], '180');
});

test('the pause threshold picks its bucket and is named in the explanation', () => {
	const app = {
		chars: 9,
		time_buckets: { 1000: 1000, 5000: 2000, 60000: 3000 },
		credited_buckets: { 1000: 10, 5000: 40, 60000: 90 }
	};
	const read = (pause) => {
		const page = shown(day(app), { pause });
		return [speed(page)[1], /≤ (.+?)\)<br>/.exec(tips(page)[0])[1], page];
	};
	assert.deepEqual(read('1000').slice(0, 2), ['600', '> 1 s']);
	assert.deepEqual(read('5000').slice(0, 2), ['1 200', '> 5 s']);
	assert.deepEqual(read('60000').slice(0, 2), ['1 800', '> 1 min']);
	assert.deepEqual(read('120000').slice(0, 2), ['1 800', '> 2 min']);
	const [cpm, label, page] = read('99999000');
	assert.deepEqual([cpm, label], ['1 800', t(page, 'precision_no_filter')]);
	for (const broken of ['', 'abc', '0']) {
		assert.deepEqual(read(broken).slice(0, 2), ['1 200', '> 5 s'], `« ${broken} » is five seconds`);
	}
});

test('a page without the pause list reads five seconds', () => {
	const page = shown(
		day({ chars: 9, time_buckets: { 5000: 1000 }, credited_buckets: { 5000: 7 } })
	);
	page.page.elements.delete('pause_threshold');
	page.context.recompute_speed_kpi();
	assert.equal(speed(page)[1], '420');
});

test('the explanation names the sources counted and only their lines', () => {
	const cases = [
		[false, false, 'cpm_mode_manual'],
		[true, false, 'cpm_mode_hs'],
		[false, true, 'cpm_mode_ai'],
		[true, true, 'cpm_mode_hs_ai']
	];
	for (const [hs, llm, mode] of cases) {
		const page = shown(day(sourced()), { hs, llm });
		const [first, second] = tips(page);
		assert.equal(first, second, 'both speeds explain the same computation');
		assert.ok(first.includes(`</strong> ${t(page, mode)}.<br>`), mode);
		assert.equal(first.includes(t(page, 'tooltip_cpm_hs_chars')), hs, mode);
		assert.equal(first.includes(t(page, 'tooltip_cpm_llm_chars')), llm, mode);
		assert.doesNotMatch(first, /[{}]/, 'every placeholder is filled');
	}
	const page = shown(day(sourced()), { hs: true, llm: true });
	assert.match(
		tips(page)[0],
		/<br>\s+•\s\+\sHS\s:\s46\s[^<]+<br>\s+•\s\+\sIA\s:\s28\s[^<]+<br>=\s80\s/
	);
});

test('a source that consumed more than it wrote adds nothing, and time never turns negative', () => {
	const app = timed(5, 1000, 4, {
		hs_chars: 2,
		hs_input_chars: 6,
		llm_chars: 1,
		llm_input_chars: 3
	});
	assert.equal(speed(shown(day(app), { hs: true, llm: true }))[1], '240');
});

test('without bucket data the measured time of each day gives the speed', () => {
	const app = { chars: 300, time: 60000, hs_chars: 100, hs_input_chars: 40, llm_chars: 40 };
	const days = { '2026-09-02': { a: app }, '2026-09-03': { a: { chars: 900 } } };
	const cpm = (options) => speed(shown(days, options))[1];
	assert.equal(cpm({}), '300');
	assert.equal(cpm({ hs: true }), '360');
	assert.equal(cpm({ llm: true }), '340');
	const page = shown(days, { hs: true, llm: true });
	assert.equal(speed(page)[1], '400');
	assert.equal(page.state.average_wpm, 80);
	assert.equal(tips(page)[0], `${t(page, 'cpm_mode_hs_ai')} — ${t(page, 'tooltip_cpm_simple')}`);
});

test('the fallback never counts a source that consumed more than it wrote', () => {
	const app = { chars: 60, time: 60000, hs_chars: 1, hs_input_chars: 9, llm_input_chars: 7 };
	assert.equal(speed(shown(day(app), { hs: true, llm: true }))[1], '60');
});

test('the fallback reads each source an application never counted as nothing', () => {
	const app = { chars: 100, time: 60000, hs_chars: 20, llm_chars: 10 };
	assert.equal(speed(shown(day(app), { hs: true, llm: true }))[1], '130');
});

test('the characters per minute keep no decimal and are written smaller', () => {
	const page = shown(day(timed(10, 7000, 23)));
	assert.equal(speed(page)[1], '197');
	const lines = [...page.html('wpm_val').matchAll(/<span class="stat-value-line"([^>]*)>/g)];
	assert.deepEqual(
		lines.map((line) => line[1].includes('font-size:0.65em')),
		[false, true]
	);
});

test('the figures of the manifest alone explain each unit with its own help', () => {
	const page = shown(day({ chars: 40, time: 6000 }));
	page.context.compute_manifest_metrics();
	assert.deepEqual(tips(page), [t(page, 'tooltip_mpm'), t(page, 'tooltip_cpm_simple')]);
});

test('without any timing the figure already on the card is left alone', () => {
	for (const app of [
		{ chars: 40 },
		{ chars: 0, time: 60000 },
		{ chars: 40, time_buckets: buckets(1000), credited_buckets: buckets(0) },
		{ chars: 40, credited_buckets: buckets(5) }
	]) {
		const page = shown(day(app));
		page.element('wpm_val').innerHTML = 'kept';
		page.context.recompute_speed_kpi();
		assert.equal(page.html('wpm_val'), 'kept', JSON.stringify(app));
	}
});

test('an application without counters adds nothing', () => {
	const page = shown({ '2026-09-02': { a: timed(10, 1000, 9), b: {} } }, { hs: true, llm: true });
	assert.equal(speed(page)[1], '540');
	assert.equal(
		page.text('global_details'),
		`10 ${t(page, 'cpm_unit_raw_chars')} 10 ${t(page, 'cpm_unit_output_chars')}`
	);
});

test('drawing a tab does not touch the speed card', () => {
	const page = shown(day(timed(100, 30000, 99)));
	page.element('wpm_val').innerHTML = 'kept';
	for (const tab of ['c', 'bg', 'w', 'sc']) {
		page.state.current_tab = tab;
		page.context.render_current_tab();
	}
	assert.equal(page.html('wpm_val'), 'kept');
});

test('one millisecond, one character or one transition of timing already gives the speed', () => {
	const simple = (page) => `${t(page, 'cpm_mode_manual')} — ${t(page, 'tooltip_cpm_simple')}`;
	for (const app of [
		{ chars: 10, time: 1 },
		{ chars: 1, time: 60000 }
	]) {
		const page = shown(day(app));
		assert.equal(tips(page)[0], simple(page), JSON.stringify(app));
	}
	assert.equal(speed(shown(day(timed(9, 1000, 1))))[1], '60');
	assert.equal(speed(shown(day(timed(9, 1, 3))))[1], '180 000');
});

test('the measured formula is explained even when the day time is also known', () => {
	const page = shown(day(timed(100, 30000, 99, { time: 30000 })));
	assert.equal(speed(page)[1], '198');
	assert.ok(!tips(page)[0].includes(t(page, 'tooltip_cpm_simple')));
});

test('a source left out puts nothing in place of its line in the explanation', () => {
	const page = shown(day(sourced()));
	const expected = t(page, 'tooltip_cpm_formula')
		.replace('{mode}', t(page, 'cpm_mode_manual'))
		.replace('{pure_trans}', '9')
		.replace('{thresh}', '> 5 s')
		.replace('{add_hs}', '')
		.replace('{add_llm}', '')
		.replace('{chars_total}', '9');
	assert.equal(tips(page)[0], expected);
});

test('the words per minute line carries no extra attribute', () => {
	const page = shown(day(timed(100, 30000, 99)));
	assert.ok(page.html('wpm_val').startsWith('<span class="stat-value-line"><span>'));
});

test('an application really named like a system row counts, the system rows never', () => {
	const app = timed(1, 1000, 1);
	const page = shown({ '2026-09-02': { _sys: app, _system: app, '~_sys': app, '~_system': app } });
	assert.equal(page.text('global_details').split(' ')[0], '2');
});

report('typing metrics speed card');
