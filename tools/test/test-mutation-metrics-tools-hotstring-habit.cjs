// tools/test/test-mutation-metrics-tools-hotstring-habit.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Habit Card Figures Test
 * DESCRIPTION:
 * The figures of the hotstring card over a selection (uses, uses per 1,000
 * characters, change against the period before, time saved) and the two ranking
 * tables with what stands in their place while there are none.
 * ==============================================================================
 */

'use strict';

process.env.TZ = 'Europe/Paris';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const SCRIPTS = [
	['metrics_calendar.js'],
	['metrics_numbers.js'],
	['metrics_manifest_keys.js'],
	['metrics_hotstrings.js'],
	['_generated', 'metrics_hotstring_families.js'],
	['metrics_typing', 'hotstring_habit.js']
];

/** The real card in a page of the given language. */
function load(locale = 'en-US') {
	const elements = {};
	for (const id of [
		'date_start',
		'date_end',
		'hs_habit_val',
		'hs_habit_uses',
		'hs_habit_time',
		'hs_habit_change',
		'hs_ranking_container',
		'hs_ranking_note'
	])
		elements[id] = { value: '', innerHTML: '', textContent: '', hidden: null };
	const seen = { card: [], usage: [] };
	const context = vm.createContext({
		Intl,
		_i18n_locale: locale,
		document: { getElementById: (id) => elements[id] },
		app_state: { manifest_dates_sorted: [] },
		matches_typing_app_selection: (name) => name !== 'Unticked',
		_t: (key) =>
			key === 'ui_typing.hs_unreadable' ? '{1} <unreadable>' : `[${key.replace(/^ui_/, '')}]`,
		format_number: (value) => `#${value}`,
		escape_html: (text) => String(text).replace(/&/g, '&amp;').replace(/</g, '&lt;'),
		show_card_state: (prefix, has) => seen.card.push([prefix, has]),
		update_hotstring_usage: (uses) => seen.usage.push(uses),
		_hotstring_usage: { state: 'idle', answer: null }
	});
	context.window = context;
	vm.runInContext(
		"const HOTSTRING_USAGE_STATE = { IDLE: 'idle', LOADING: 'loading', READY: 'ready', FAILED: 'failed' };",
		context
	);
	for (const file of SCRIPTS)
		vm.runInContext(fs.readFileSync(shared('ui', ...file), 'utf8'), context);
	const run = (code) => vm.runInContext(code, context);

	const text = (id) => (elements[id].textContent || elements[id].innerHTML).replace(/\s/g, ' ');
	return {
		context,
		elements,
		seen,
		run,
		/** Draws the card over a manifest and returns its four figures. */
		draw(manifest, start = '', end = '') {
			context.metrics_manifest = manifest;
			context.app_state.manifest_dates_sorted = Object.keys(manifest).sort();
			elements.date_start.value = start;
			elements.date_end.value = end;
			run('render_hotstring_habit_kpi()');
			return {
				rate: text('hs_habit_val').split('<')[0],
				uses: text('hs_habit_uses'),
				time: text('hs_habit_time'),
				change: text('hs_habit_change')
			};
		},
		/** The answer on screen and what the note says. */
		rankings(answer, state = 'ready') {
			context._hotstring_usage.answer = answer;
			context._hotstring_usage.state = state;
			run('render_hotstring_rankings()');
			return {
				html: elements.hs_ranking_container.innerHTML,
				hidden: elements.hs_ranking_container.hidden,
				note: elements.hs_ranking_note.innerHTML
			};
		}
	};
}

const plain = (value) => JSON.parse(JSON.stringify(value));
const day = (offset) => {
	const date = new Date();
	date.setDate(date.getDate() + offset);
	const pad = (number) => String(number).padStart(2, '0');
	return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
};
/** One application's day: `uses` hotstrings, `chars` typed at `ms` each. */
const typed = (uses, chars, more = {}) => ({
	chars,
	time: chars * 200,
	hs_triggers: uses,
	...more
});
const app = (uses, chars, more) => ({ Editor: typed(uses, chars, more) });

// ===================================
// ===================================
// ======= 1/ The figures ============
// ===================================
// ===================================

{
	const page = load();
	const manifest = {
		'2026-03-01': app(4, 2000),
		'2026-03-02': {
			Editor: typed(12, 1000, { hs_chars: 1100, hs_input_chars: 100 }),
			Notes: typed(6, 500, { llm_chars: 600, llm_input_chars: 100 }),
			Unticked: typed(900, 5000),
			_sys: typed(900, 5000),
			_system: typed(900, 5000),
			'~_sys': typed(0, 0)
		},
		'not a date': app(900, 5000)
	};
	// 18 uses; 1,500 typed + 1,000 saved + 500 written by the AI = 3,000 characters.
	const figures = page.draw(manifest, '2026-03-02', '2026-03-02');
	assert.deepEqual(figures, { rate: '6', uses: '#18', time: '3 min 20 s', change: '+200%' });
	assert.match(page.elements.hs_habit_val.innerHTML, /class="stat-unit">\[typing\.unit_per_1000/);
	assert.deepEqual(plain(page.seen.card.at(-1)), ['hs_habit', true]);
	assert.equal(page.seen.usage.at(-1), 18, 'the ranking is asked for the same uses');

	const both = page.draw(manifest);
	assert.equal(both.uses, '#22', 'without dates, every recorded day up to today');
	assert.equal(both.change, '—', 'nothing before the first day');
	assert.equal(page.draw(manifest, '2026-03-01', '2026-03-01').uses, '#4');
	assert.equal(page.draw(manifest, '2020-01-01', '2026-03-01').rate, '2', 'cut to the data');
}

// A rate is written with one decimal, a fall with its sign.
{
	const page = load();
	const manifest = { '2026-03-01': app(30, 3000), '2026-03-02': app(10, 3000) };
	const figures = page.draw(manifest, '2026-03-02', '2026-03-02');
	assert.equal(figures.rate, '3.3');
	assert.equal(figures.change, '-67%');
	assert.equal(figures.time, '0 ms', 'typing speed known, nothing saved');
	const same = { '2026-03-01': app(10, 3000), '2026-03-02': app(10, 3000) };
	assert.equal(page.draw(same, '2026-03-02', '2026-03-02').change, '0%');
	const french = load('fr');
	assert.equal(french.draw(manifest, '2026-03-02', '2026-03-02').rate, '3,3');
}

// Missing counters and expansions shorter than their trigger.
{
	const page = load();
	const manifest = {
		'2026-03-02': {
			Editor: typed(5, 1000, { hs_chars: 2, hs_input_chars: 40, llm_chars: 1, llm_input_chars: 9 }),
			Bare: {}
		}
	};
	assert.deepEqual(page.draw(manifest), { rate: '5', uses: '#5', time: '0 ms', change: '—' });
	const untimed = { '2026-03-02': { Editor: { hs_triggers: 2, hs_chars: 30 } } };
	assert.deepEqual(page.draw(untimed), {
		rate: '66.7',
		uses: '#2',
		time: '—',
		change: '—'
	});
	const counters = { '2026-03-02': { Editor: { chars: 100, time: 100 } } };
	assert.equal(page.draw(counters).uses, '#0', 'a day without hotstrings adds none');
	assert.deepEqual(plain(page.seen.card.at(-1)), ['hs_habit', false]);
}

// The smallest figures are written exactly: nothing is counted that was not typed.
{
	const page = load();
	const small = (more) => ({
		'2026-03-02': { Editor: { chars: 1, time: 100, hs_triggers: 1, ...more }, Bare: {} }
	});
	assert.deepEqual(page.draw(small({ hs_chars: 5 })), {
		rate: '166.7',
		uses: '#1',
		time: '500 ms',
		change: '—'
	});
	assert.deepEqual(plain(page.seen.card.at(-1)), ['hs_habit', true], 'one use is shown');
	assert.equal(page.draw(small({ llm_chars: 5 })).rate, '166.7');
	assert.equal(page.draw(small({ hs_chars: 3, chars: 1000, time: 500 })).time, '2 ms');

	// 999 characters are too few to compare with.
	const short = { '2026-03-01': app(1, 999), '2026-03-02': app(2, 2000) };
	assert.equal(page.draw(short, '2026-03-02', '2026-03-02').change, '—');

	// A ranking already received is valued again at the new typing speed.
	page.context._hotstring_usage.answer = {
		unreadable: 1,
		locked: false,
		incomplete: false,
		rows: [{ trigger: 'ct', family: 'personal', uses: 1, saved_chars: 10 }]
	};
	page.draw(small({}));
	assert.match(page.elements.hs_ranking_container.innerHTML, /1\u00A0s</);
	assert.equal(page.elements.hs_ranking_note.innerHTML, '#1 &lt;unreadable>', 'one unread use');
}

// ===================================
// ===================================
// ======= 2/ The range ==============
// ===================================
// ===================================

{
	const page = load();
	const empty = { rate: '0', uses: '#0', time: '—', change: '—' };
	assert.deepEqual(page.draw({}), empty, 'no data at all');
	assert.deepEqual(page.draw({ junk: app(9, 100) }), empty, 'no dated day');
	const manifest = { '2026-03-01': app(4, 2000) };
	assert.deepEqual(page.draw(manifest, '2026-01-01', '2026-02-01'), empty, 'before the data');
	assert.deepEqual(page.draw(manifest, day(3), ''), empty, 'a start after today');

	const recent = { [day(-1)]: app(2, 1000), [day(0)]: app(3, 1000) };
	assert.equal(page.draw(recent, day(0), '').uses, '#3', 'today is inside an open range');
	assert.equal(page.draw(recent, day(0), day(30)).uses, '#3', 'an end in the future stops today');
	// 2,000 typed characters before an empty day: the period ends today, not before.
	const quiet = { [day(-2)]: app(2, 2000), [day(-1)]: app(8, 2000) };
	assert.equal(page.draw(quiet, day(-1), '').change, '+300%');
	// A day dated after today (a clock moved back) is reached by an end that names it.
	const ahead = { [day(0)]: app(3, 1000), [day(2)]: app(4, 1000) };
	assert.equal(page.draw(ahead).uses, '#3', 'an open range ends today');
	assert.equal(page.draw(ahead, '', day(2)).uses, '#7');
	assert.equal(page.draw(ahead, '', day(9)).uses, '#7');
}

// ===================================
// ===================================
// ======= 3/ The rankings ===========
// ===================================
// ===================================

/** Each table as the reader sees it: headings, sorted column and rows. */
function tables(html) {
	const words = (cell) => cell.replace(/<[^>]*>/g, '');
	return [
		...html.matchAll(/<div class="ekpi-table-wrap"><table class="hs-ranking">.*?<\/div>/g)
	].map(([table]) => {
		const heads = [...table.matchAll(/<th scope="col"([^>]*)>(.*?)<\/th>/g)];
		return {
			heads: heads.map((head) => words(head[2])),
			sorted: heads
				.map((head, index) => (head[1].includes('aria-sort="descending"') ? index : -1))
				.filter((index) => index >= 0),
			rows: [...table.matchAll(/<tr><td role="rowheader">(.*?)<\/tr>/g)].map((row) =>
				row[1].split('</td>').slice(0, -1).map(words)
			),
			sorts: heads.map((head) => head[2].match(/onclick="([^"]*)"/)?.[1] ?? null)
		};
	});
}

const whole = { unreadable: 0, locked: false, incomplete: false };
const ROWS = [
	{ trigger: '<b>', family: 'french_autocorrection', uses: 3, saved_chars: 10 },
	{ trigger: 'ct', family: 'personal', uses: 1, saved_chars: 90 },
	{ trigger: 'old', family: 'gone_family', uses: 1, saved_chars: 0 }
];
{
	const page = load('fr');
	page.run('_hotstring_ms_per_char = 100');
	const shown = page.rankings({ ...whole, rows: ROWS });
	assert.equal(shown.hidden, false);
	assert.equal(shown.note, '', 'a whole ranking has no note');
	const [triggers, families] = tables(shown.html.replace(/\u00A0|\u202F/g, ' '));
	const heads = (first) => [
		first,
		'[typing.lbl_hs_uses] ▼',
		'[typing.lbl_time_saved]',
		'[typing.th_hs_share]'
	];
	assert.deepEqual(triggers.heads, heads('[typing.h2_hs]'));
	assert.deepEqual(families.heads, heads('[typing.th_hs_family]'));
	assert.deepEqual(triggers.sorted, [1]);
	assert.equal(shown.html.match(/<th scope="col" class="num"><button/g).length, 2);
	assert.equal(shown.html.match(/<\/tr><tr><td role="rowheader">/g).length, 4, 'rows only');
	assert.deepEqual(triggers.rows, [
		['&lt;b>', '#3', '1 s', '60 %'],
		['ct', '#1', '9 s', '20 %'],
		['old', '#1', '0 ms', '20 %']
	]);
	assert.deepEqual(
		families.rows.map((row) => row[0]),
		['[category.autocorrection] (français)', '[category.personal]', '[typing.hs_unclassified]']
	);
	assert.deepEqual(triggers.sorts, [
		null,
		"sort_hotstring_rankings('uses')",
		"sort_hotstring_rankings('saved_chars')",
		null
	]);

	page.run("sort_hotstring_rankings('saved_chars')");
	const [by_time] = tables(page.elements.hs_ranking_container.innerHTML);
	assert.deepEqual(by_time.sorted, [2]);
	assert.deepEqual(by_time.heads.slice(1, 3), [
		'[typing.lbl_hs_uses]',
		'[typing.lbl_time_saved] ▼'
	]);
	assert.equal(by_time.rows[0][0], 'ct');
	page.run("sort_hotstring_rankings('uses')");
	assert.deepEqual(tables(page.elements.hs_ranking_container.innerHTML)[0].sorted, [1]);
}

// Twenty hotstrings at most.
{
	const page = load();
	const many = Array.from({ length: 25 }, (_, i) => ({
		trigger: `t${i}`,
		family: 'personal',
		uses: 25 - i,
		saved_chars: 1
	}));
	const [triggers] = tables(page.rankings({ ...whole, rows: many }).html);
	assert.equal(triggers.rows.length, 20);
	assert.equal(triggers.rows.at(-1)[0], 't19');
}

// What is said in place of a ranking, or beside it.
{
	const page = load();
	assert.deepEqual(page.rankings(null, 'idle'), { html: '', hidden: true, note: '' });
	assert.deepEqual(page.rankings(null, 'loading'), {
		html: '',
		hidden: true,
		note: '[typing.hs_usage_loading]'
	});
	const failed = page.rankings(null, 'failed');
	assert.equal(failed.hidden, true);
	assert.match(failed.note, /^\[typing\.hs_usage_failed\] <button type="button"/);
	assert.match(failed.note, /onclick="retry_hotstring_usage\(\)">\[button\.retry\]<\/button>$/);

	const partial = page.rankings({ rows: [], unreadable: 1200, locked: true, incomplete: true });
	assert.deepEqual(partial, {
		html: '',
		hidden: true,
		note: '#1200 &lt;unreadable><br />[dialog.metrics.vault_needs_code]<br />[metrics_freshness.incomplete]'
	});
	assert.equal(
		page.rankings({ rows: [], ...whole, locked: true }).note,
		'[dialog.metrics.vault_needs_code]'
	);
	assert.equal(page.rankings({ rows: [], ...whole }, 'loading').note, '');
}

// A day listed while its applications have not landed counts as a day without use.
{
	const page = load();
	page.context.metrics_manifest = {};
	page.context.app_state.manifest_dates_sorted = ['2026-03-01'];
	assert.deepEqual(
		plain(page.run('hotstring_days()')).map(({ uses, chars }) => [uses, chars]),
		[[0, 0]]
	);
}

console.log('[OK] hotstring card: figures, range and rankings.');
