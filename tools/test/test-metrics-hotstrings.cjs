// tools/test/test-metrics-hotstrings.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Statistics Gate
 * DESCRIPTION:
 * Proves the shared hotstring ranking and habit rules (metrics_hotstrings.js)
 * and the card that draws them on the real typing dashboard page, for the
 * three hosts: the habit from the daily totals, the ranking from a request of
 * its own sent only while the card is on screen, and every trigger drawn as text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

const context = vm.createContext({});
const RULES = shared('ui', 'metrics_hotstrings.js');
vm.runInContext(fs.readFileSync(RULES, 'utf8'), context, { filename: RULES });
const Rules = vm.runInContext('METRICS_HOTSTRINGS', context);
// A value of the page's realm, compared by content.
const plain = (value) => JSON.parse(JSON.stringify(value));

const ROWS = [
	{ trigger: 'ct', family: 'French', uses: 3, saved_chars: 15 },
	{ trigger: 'rdv', family: 'French', uses: 5, saved_chars: 10 },
	{ trigger: 'ct', family: 'French', uses: 1, saved_chars: 5 },
	{ trigger: 'ct', family: 'Personal', uses: 1, saved_chars: 30 },
	{ trigger: 'longer', family: 'Personal', uses: 1, saved_chars: -4 },
	{ trigger: 'never', family: 'Personal', uses: 0, saved_chars: 0 }
];

// ===================================
// ===================================
// ======= 1/ Shared rules ===========
// ===================================
// ===================================

const byUses = plain(
	Rules.rankHotstrings(ROWS, { order: Rules.ORDER.USES, limit: 10, msPerChar: 200 })
);
assert.deepEqual(
	byUses.map((row) => [row.name, row.family, row.uses, row.saved_chars, row.saved_ms]),
	[
		['rdv', 'French', 5, 10, 2000],
		['ct', 'French', 4, 20, 4000],
		['ct', 'Personal', 1, 30, 6000],
		['longer', 'Personal', 1, 0, 0]
	],
	'same trigger and family are one row; an equal use count is broken by time; a longer trigger saves nothing'
);
assert.equal(
	byUses.reduce((sum, row) => sum + row.share, 0),
	1,
	'the shares are of all uses'
);

const bySaved = Rules.rankHotstrings(ROWS, { order: Rules.ORDER.SAVED, limit: 2, msPerChar: 200 });
assert.deepEqual(
	plain(bySaved).map((row) => [row.name, row.family]),
	[
		['ct', 'Personal'],
		['ct', 'French']
	],
	'the most time saved comes first, cut to the limit'
);
assert.ok(bySaved[0].share < 0.1, 'a cut ranking keeps the shares of the whole');

assert.deepEqual(
	plain(Rules.rankFamilies(ROWS, { order: Rules.ORDER.USES, msPerChar: 0 })).map((row) => [
		row.name,
		row.uses,
		row.saved_ms
	]),
	[
		['French', 9, 0],
		['Personal', 2, 0]
	]
);
assert.deepEqual(
	plain(Rules.rankHotstrings([], { order: Rules.ORDER.USES, limit: 5, msPerChar: 1 })),
	[]
);
assert.throws(
	() => Rules.rankHotstrings(ROWS, { order: 'name', limit: 5, msPerChar: 1 }),
	/unknown order/
);
assert.throws(
	() =>
		Rules.rankHotstrings([{ trigger: 'x', uses: NaN, saved_chars: 1 }], {
			order: Rules.ORDER.USES,
			limit: 5,
			msPerChar: 1
		}),
	/uses must be a count/
);

const DAYS = [
	{ ordinal: 100, uses: 10, chars: 2000 },
	{ ordinal: 101, uses: 0, chars: 0 },
	{ ordinal: 102, uses: 10, chars: 1000 },
	{ ordinal: 103, uses: 5, chars: 1000 }
];
const grown = plain(Rules.habitProgress(DAYS, 102, 103));
assert.deepEqual(grown.current, { uses: 15, chars: 2000, rate: 7.5 });
assert.equal(grown.previous.rate, 5, 'the previous period has the same length');
assert.equal(grown.change, 0.5, 'the habit is a rate: 15 uses for as much text as 10 before');
assert.equal(
	Rules.habitProgress(DAYS, 100, 103).change,
	null,
	'nothing typed before is no comparison'
);
assert.equal(
	Rules.habitProgress(
		[
			{ ordinal: 1, uses: 1, chars: Rules.MIN_COMPARED_CHARS - 1 },
			{ ordinal: 2, uses: 9, chars: 9000 }
		],
		2,
		2
	).change,
	null,
	'too little typing before is no comparison'
);
assert.throws(() => Rules.habitProgress(DAYS, 5, 4), /range 5 to 4/);

// Ties: the other measure, then the name, then the order they came in.
const ranked = (rows, order) =>
	plain(Rules.rankHotstrings(rows, { order, limit: 9, msPerChar: 1 })).map(
		(row) => `${row.name}/${row.family}`
	);
const tied = (trigger, uses, saved_chars, family = 'f') => ({ trigger, family, uses, saved_chars });
assert.deepEqual(ranked([tied('a', 1, 5), tied('b', 2, 5)], Rules.ORDER.SAVED), ['b/f', 'a/f']);
assert.deepEqual(ranked([tied('a', 2, 1), tied('b', 2, 5)], Rules.ORDER.USES), ['b/f', 'a/f']);
assert.deepEqual(ranked([tied('b', 1, 1), tied('c', 1, 1), tied('a', 1, 1)], Rules.ORDER.USES), [
	'a/f',
	'b/f',
	'c/f'
]);
assert.deepEqual(
	ranked([tied('a', 1, 1, 'y'), tied('a', 1, 1, 'x'), tied('a', 1, 1, 'z')], Rules.ORDER.USES),
	['a/y', 'a/x', 'a/z']
);
// Every engine sorts by the comparator's sign, which must agree both ways round.
const compare = vm.runInContext('metricsHotstringComparator("uses")', context);
const named = (name) => ({ name, uses: 1, saved_chars: 1 });
assert.ok(compare(named('a'), named('b')) < 0);
assert.ok(compare(named('b'), named('a')) > 0);
assert.equal(compare(named('a'), named('a')), 0);
const unfiled = [
	{ trigger: 'x', uses: 1, saved_chars: 1 },
	{ trigger: 'x', family: '', uses: 1, saved_chars: 1 }
];
assert.deepEqual(ranked(unfiled, Rules.ORDER.USES), ['x/']);
assert.deepEqual(
	plain(Rules.rankFamilies(unfiled, { order: Rules.ORDER.USES, msPerChar: 1 })).map((row) => [
		row.name,
		row.uses
	]),
	[['', 2]]
);

assert.equal(Rules.msPerChar(0, 5), 0);
assert.equal(Rules.msPerChar(0, 'unread'), 0, 'no character, so no time is read');
assert.equal(Rules.msPerChar(1, 5), 5);
assert.throws(() => Rules.msPerChar('1', 5), /chars must be a count/);
assert.throws(() => Rules.msPerChar(1, -5), /time must be a count/);
const options = { order: Rules.ORDER.USES, limit: 5, msPerChar: 1 };
for (const [rows, extra, refusal] of [
	[[tied('x', 1, NaN)], {}, /saved_chars must be a count/],
	[[], { limit: -1 }, /limit must be a count/],
	[[], { msPerChar: -1 }, /msPerChar must be a count/]
])
	assert.throws(() => Rules.rankHotstrings(rows, { ...options, ...extra }), refusal);
assert.throws(
	() => Rules.rankFamilies([], { ...options, msPerChar: -1 }),
	/msPerChar must be a count/
);

const day = (ordinal, uses, chars) => ({ ordinal, uses, chars });
assert.deepEqual(plain(Rules.habitProgress([], 1, 1).current), { uses: 0, chars: 0, rate: 0 });
assert.equal(Rules.habitProgress([day(1, 1, 1)], 1, 1).current.rate, 1000);
assert.throws(() => Rules.habitProgress([day(1, NaN, 1)], 1, 1), /uses must be a count/);
assert.throws(() => Rules.habitProgress([day(1, 1, NaN)], 1, 1), /chars must be a count/);
assert.throws(() => Rules.habitProgress([], 1.5, 3), /range 1.5 to 3/);
const least = Rules.MIN_COMPARED_CHARS;
// The range 3 to 4 is compared with days 1 and 2, never with the day before them.
const pair = (uses, chars) =>
	plain(Rules.habitProgress([day(0, 9000, 9000), day(2, uses, chars), day(3, 2, least)], 3, 4));
assert.deepEqual(pair(1, least).previous, { uses: 1, chars: least, rate: 1 });
assert.equal(pair(0, least).previous, null, 'no use before is no comparison');
assert.equal(pair(1, least - 1).previous, null);

// ==============================================
// ==============================================
// ======= 2/ The card on the real page =======
// ==============================================
// ==============================================

const DAY = (hs_triggers, chars) => ({
	Editor: {
		chars,
		time: chars * 200,
		hs_triggers,
		hs_chars: hs_triggers * 10,
		hs_input_chars: hs_triggers * 2
	},
	Browser: { chars: 1000, time: 1, hs_triggers: 500, hs_chars: 1, hs_input_chars: 0 }
});

/**
 * The usage requests a host received so far. The macOS host empties the page's
 * one request slot as it polls.
 * @param {object} page - The loaded page.
 * @returns {Array<object>} The requests, oldest first.
 */
function asked(page) {
	const slot = page.context.window._lua_request;
	if (slot) page.posts.push(slot);
	page.context.window._lua_request = null;
	return page.posts
		.map((post) => plain(typeof post === 'string' ? JSON.parse(post) : post))
		.filter((post) => post.action === 'hotstring_usage');
}

for (const host of ['macos', 'windows', 'linux']) {
	const page = loadMetricsTypingPage(host);
	// The card enters the screen when the test says so.
	let show;
	page.context.IntersectionObserver = class {
		constructor(callback) {
			show = () => callback([{ isIntersecting: true }]);
		}
		observe() {}
	};
	const run = (code) => vm.runInContext(code, page.context);
	page.context.window.metrics_manifest = {
		'2026-03-01': DAY(10, 1920),
		'2026-03-02': DAY(10, 920)
	};
	run(`app_state.manifest_dates_sorted = ['2026-03-01', '2026-03-02'];
		app_state.available_apps = ['Editor', 'Browser'];
		app_state.selected_apps = new Set(['Editor']);
		app_state.app_selection_mode = APP_SELECTION_MODE.SUBSET;
		app_state.range_data_landed = true;`);
	page.elements.get('date_start').value = '2026-03-02';
	page.elements.get('date_end').value = '2026-03-02';
	run('render_hotstring_habit_kpi()');
	const text = (id) => {
		const node = page.elements.get(id);
		return node.textContent || node.innerHTML;
	};
	assert.match(text('hs_habit_val'), /^10</, `${host}: 10 uses for 1,000 characters of text`);
	assert.match(text('hs_habit_uses'), /10/, `${host}: only the selected application counts`);
	assert.match(text('hs_habit_change'), /\+100/, `${host}: twice the rate of the day before`);
	assert.match(text('hs_habit_time'), /^16\ss$/, `${host}: 80 characters at 200 ms`);
	assert.equal(page.elements.get('hs_habit_details').style.display, 'flex');
	const ranking = page.elements.get('hs_ranking_container');
	const note = page.elements.get('hs_ranking_note');
	// A text of the page's locale, up to its first placeholder.
	const shows = (key) => {
		const known = page.context.window._i18n_strings[key];
		assert.ok(known, `${key} is a text of the page`);
		return (ranking.innerHTML + note.innerHTML).includes(run('escape_html')(known.split('{1}')[0]));
	};
	assert.equal(ranking.hidden, true, `${host}: nothing is asked while the card is off screen`);
	assert.ok(!note.hidden, `${host}: the empty note stays in a reader's tree`);
	assert.equal(asked(page).length, 0);

	// On screen: one request of its own, never the range's.
	show();
	assert.ok(!note.hidden, `${host}: a region hidden while empty is never announced`);
	assert.ok(shows('ui_typing.hs_usage_loading'), `${host}: the wait is said`);
	assert.deepEqual(asked(page), [
		{
			action: 'hotstring_usage',
			request_id: 1,
			start_date: '2026-03-02',
			end_date: '2026-03-02',
			apps: ['Editor']
		}
	]);
	run('render_hotstring_habit_kpi()');
	assert.equal(asked(page).length, 1, `${host}: the same figures ask nothing again`);
	const answer = (usage, id) =>
		run('(usage, id) => window.receive_hotstring_usage(usage, id)')(usage, id);
	const whole = { unreadable: 0, locked: false, incomplete: false };
	assert.equal(answer({ ...whole, rows: [] }, 7), false, `${host}: a stranger's answer is ignored`);
	assert.equal(
		answer(
			{
				...whole,
				rows: [
					{ trigger: '<b>x</b>', family: 'unknown', uses: 1, saved_chars: 90 },
					{ trigger: 'ct', family: 'french_autocorrection', uses: 4, saved_chars: 20 }
				]
			},
			1
		),
		true
	);
	assert.ok(ranking.innerHTML.includes('&lt;b&gt;x&lt;/b&gt;'), `${host}: a trigger is text`);
	assert.ok(!ranking.innerHTML.includes('<b>x</b>'));
	assert.ok(shows('ui_typing.hs_unclassified'), `${host}: an old row's family`);
	assert.match(ranking.innerHTML, /\(français\)/, `${host}: a pack names its language`);
	assert.equal(note.innerHTML, '', `${host}: a whole ranking has no note`);
	const order = () => [
		ranking.innerHTML.indexOf('>ct<') < ranking.innerHTML.indexOf('&lt;b&gt;'),
		ranking.innerHTML.match(/aria-sort="descending"/g).length
	];
	assert.deepEqual(order(), [true, 2], `${host}: most used first in both tables`);
	run('sort_hotstring_rankings(METRICS_HOTSTRINGS.ORDER.SAVED)');
	assert.deepEqual(order(), [false, 2], `${host}: most time saved first`);

	// Another selection forgets the old triggers at once and asks again.
	page.elements.get('date_start').value = '2026-03-01';
	run('render_hotstring_habit_kpi()');
	assert.ok(!ranking.innerHTML.includes('>ct<'), `${host}: the previous range's triggers are gone`);
	assert.equal(asked(page).at(-1).request_id, 2);
	assert.equal(asked(page).at(-1).start_date, '2026-03-01');
	// The Lua encoders write an empty list as an object.
	assert.equal(answer({ rows: {}, unreadable: 12, locked: true, incomplete: true }, 2), true);
	for (const key of [
		'ui_typing.hs_unreadable',
		'dialog.metrics.vault_needs_code',
		'ui_metrics_freshness.incomplete'
	])
		assert.ok(shows(key), `${host}: says ${key}`);
	assert.ok(!ranking.innerHTML.includes('<table'), `${host}: no empty table`);

	// A range request may take the macOS slot: the usage is asked again after it.
	page.elements.get('date_start').value = '2026-03-02';
	run('app_state.loading_data = true; render_hotstring_habit_kpi()');
	assert.equal(asked(page).at(-1).request_id, 2, `${host}: it waits for the range`);
	run('app_state.loading_data = false; render_hotstring_habit_kpi()');
	assert.equal(asked(page).at(-1).request_id, 3);
	run('app_state.range_request_sequence++; render_hotstring_habit_kpi()');
	assert.equal(asked(page).at(-1).request_id, 4, `${host}: an overtaken request is sent again`);
	assert.equal(answer(null, 4), true);
	assert.ok(shows('ui_typing.hs_usage_failed'), `${host}: a failure is said`);
	run('retry_hotstring_usage()');
	assert.equal(asked(page).at(-1).request_id, 5, `${host}: its button asks again`);

	// A range payload carries no trigger.
	run('app_state.active_range_request_id = 3');
	run('(payload) => receive_range_data(payload, 3)')({
		historical: {},
		today: {},
		hotstring_usage: [{ trigger: 'leak', uses: 2, saved_chars: 1 }]
	});
	assert.ok(!ranking.innerHTML.includes('leak'));
}

// The last 30 days are 30 days, today included, through the page's own control.
{
	const page = loadMetricsTypingPage('macos');
	page.elements.get('quick_range').value = '30d';
	vm.runInContext('apply_quick_date_range()', page.context);
	const day = (id) => Date.parse(`${page.elements.get(id).value}T00:00:00Z`) / 86400000;
	assert.equal(day('date_end') - day('date_start') + 1, 30, 'the preset covers 30 days');
	assert.ok(page.html.includes('<option value="30d"></option>'), 'the page offers it');
	// A translated element's text is replaced whole: a button inside it is lost.
	assert.match(
		page.html,
		/<h2>\s*<span data-i18n="ui_typing.h2_hs_habit"><\/span>\s*<button[^>]*data-tip="ui_typing\.tooltip_hs_habit"/,
		'the card title keeps its explanation button through a translation'
	);
}

console.log('[OK] hotstring statistics: shared rules and card on the three hosts.');
