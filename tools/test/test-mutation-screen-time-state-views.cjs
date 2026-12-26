// tools/test/test-mutation-screen-time-state-views.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Views
 * DESCRIPTION:
 * Runs the real apps page and states which drawings a view asks for, what each
 * application row is given, and how the page answers keys, clicks and resizes.
 *
 * FEATURES & RATIONALE:
 * 1. Only the view on screen is drawn: the others wait for their tab.
 * 2. A drawing that fails says so: a WebView shows no console.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsAppsPage } = require('./support/metrics-apps-page.cjs');

const VIEWS = {
	days: ['renderDaysFacts', 'renderTypes', 'renderDailyTrajectories'],
	hours: [
		'renderHourWeekdayHeatmap',
		'renderDayTimeline',
		'renderRibbon',
		'renderActivityCalendar'
	],
	focus: ['renderFocusFacts', 'renderSessionBoxplots'],
	records: ['renderRecordsFacts', 'renderTopDaysTable', 'renderTopSessionsTable'],
	apps: ['renderAppsFacts', 'renderAppsTable'],
	typing: [
		'renderTypingFacts',
		'renderTimeAndText',
		'renderCpmByCategoryChart',
		'renderCpmByHourChart'
	],
	windows: ['renderTopWindowsTable'],
	switches: ['renderSwitchesFacts', 'renderSankey', 'renderAppPairsTable'],
	computer: ['renderComputerFacts']
};

/** The page with each drawing replaced by a record of what it was given. */
function fixture() {
	const page = loadMetricsAppsPage();
	const { context } = page;
	const run = (code) => vm.runInContext(code, context);
	const drawn = [];
	const calls = [];
	context.note = (name, args) => drawn.push({ name, args });
	for (const name of ['renderComparator', ...Object.values(VIEWS).flat()])
		run(`${name} = (...args) => note('${name}', args)`);
	const names = () => drawn.splice(0).map((one) => one.name);
	const banner = () => context.document.getElementById('render-error-banner');
	return { ...page, run, drawn, calls, names, banner };
}

const all = fixture();
all.run('manifestData = { "2026-12-21": { A: { app_time_ms: 5 } } }');
all.run('renderDashboard()');
const [comparator, first] = all.drawn;
assert.equal(comparator.name, 'renderComparator');
assert.equal(comparator.args[0], all.context.window._lastAggData);
assert.equal(first.args[0], all.context.window._lastAggData, 'the drill-down reads what is drawn');
assert.equal(first.args[1][0].name, 'A');
assert.deepEqual(all.names(), ['renderComparator', ...Object.values(VIEWS).flat()]);
assert.equal(all.banner(), null, 'a page with no answer block yet draws without an alert');
console.log('ok with no view chosen every drawing is made from one projection');

for (const [view, drawings] of Object.entries(VIEWS)) {
	const one = fixture();
	one.run(`draw_waiting('${view}'); renderDashboard()`);
	assert.deepEqual(one.names(), ['renderComparator', ...drawings], view);
	const other = view === 'days' ? 'apps' : 'days';
	one.run(`draw_waiting('${other}')`);
	assert.deepEqual(one.names(), VIEWS[other], `${view} then ${other}`);
	one.run(`draw_waiting('${view}')`);
	assert.deepEqual(one.names(), [], 'what was drawn does not wait again');
}
console.log('ok each view draws its own cards, when it is on screen');

const ranked = fixture();
ranked.run('userCategories = { Big: { type: "Atelier", score: 2 } }');
const rows = structuredClone(
	ranked.run(`rankApps({ apps: {
		Empty: { time_ms: 0, typing_time: 9, chars: 4, hs_chars: 2, category: 'Games' },
		Small: { time_ms: 60000, typing_time: 30000 },
		Big: {
			time_ms: 120000, typing_time: 30000, chars: 50, hs_chars: 5, session_count: 3,
			focus_latency_sum_ms: 900, focus_latency_count: 3, same_finger_streak_max: 4,
			kc_hold_sum_ms: 80, kc_hold_count: 4, switches: { a: 1, b: 4, c: 2, d: 3 }
		}
	} })`)
);
const plain = {
	category: 'Général',
	score: 0,
	chars: 0,
	typingShare: 0,
	density: 0,
	sessions: 0,
	latencyMs: null,
	hotstringShare: 0,
	fingerStreak: 0,
	holdMs: null,
	destinations: []
};
assert.deepEqual(rows, [
	{
		name: 'Big',
		category: 'Atelier',
		score: 2,
		timeMs: 120000,
		chars: 50,
		typingShare: 25,
		density: 25,
		sessions: 3,
		latencyMs: 300,
		hotstringShare: 10,
		fingerStreak: 4,
		holdMs: 20,
		destinations: [
			['b', 4],
			['d', 3],
			['c', 2]
		]
	},
	{ ...plain, name: 'Small', timeMs: 60000, typingShare: 50 },
	{ ...plain, name: 'Empty', category: 'Jeux', timeMs: 0, chars: 4, hotstringShare: 50 }
]);
const edge = structuredClone(
	ranked.run('rankApps({ apps: { A: { time_ms: 1, typing_time: 1, chars: 1 } } })')
);
assert.deepEqual([edge[0].typingShare, edge[0].density, edge[0].hotstringShare], [100, 60000, 0]);
const short = structuredClone(
	ranked.run('rankApps({ apps: { A: { time_ms: 1, chars: 1, hs_chars: 1 } } })')
);
assert.equal(short[0].hotstringShare, 100);
console.log('ok the applications are ranked by screen time with their row figures');

const failing = fixture();
const create = failing.context.document.createElement;
failing.context.document.createElement = (tag) => Object.assign(create(tag), { tagName: tag });
let refreshed = 0;
failing.context.refresh = () => refreshed++;
failing.run('page = { refresh }; renderDashboard()');
assert.equal(refreshed, 1);
assert.equal(failing.banner(), null);
failing.run('var real = renderTypes; renderTypes = () => { throw new Error("canvas") }');
failing.diagnostics.length = 0;
failing.run('renderDashboard()');
const banner = failing.banner();
assert.equal(refreshed, 1, 'the answer block is not rewritten after a failure');
assert.equal(
	banner.textContent.replace(/[\u202f\u00a0]/g, ' '),
	'Erreur d’affichage : une erreur inattendue s’est produite. Fermer cette fenêtre et la rouvrir.'
);
assert.equal(banner.role, 'alert');
assert.equal(banner.tagName, 'p', 'a paragraph of text');
assert.equal(banner.className, 'render-error');
assert.equal(failing.diagnostics.length, 1);
assert.equal(failing.diagnostics[0].level, 'error');
assert.equal(failing.diagnostics[0].args[0], 'Error rendering dashboard');
assert.equal(failing.diagnostics[0].args[1].message, 'canvas');
failing.run('renderDashboard()');
const bannersOf = () =>
	failing.context.document.body.children.filter((node) => node.id === 'render-error-banner');
assert.equal(bannersOf().length, 1, 'a second failure reuses the alert');
failing.run('renderTypes = real; renderDashboard()');
assert.equal(failing.banner(), null, 'a good drawing retires the alert');
console.log('ok a drawing that fails says so, until one succeeds');

/** Wires the views of a fresh page, its shared parts observed. */
function wired() {
	const one = fixture();
	const { context } = one;
	context.calls = one.calls;
	context.innerWidth = 800;
	one.run(`var waiting = 'days';
		fill_info_marks = () => calls.push('fill');
		wire_info_marks = () => calls.push('wire');
		dismiss_info_marks = () => calls.dismiss;
		AnswerPage = { wire: (options) => {
			calls.options = options;
			return { current: () => 'apps', refresh: () => calls.push('refresh') };
		} };
		window.closeAppDrilldown = () => calls.push('close');`);
	const before = one.listeners.length;
	const search = context.document.createElement('input');
	search.focus = () => one.calls.push('search');
	one.elements.set('measure_search', search);
	one.run('draw_waiting("records"); renderDashboard()');
	one.drawn.length = 0;
	one.run('wireViews()');
	const listeners = one.listeners.slice(before);
	const fire = (name, event) =>
		listeners.filter((each) => each.name === name).forEach((each) => each.callback(event));
	const key = (event) => {
		let prevented = false;
		fire('keydown', { preventDefault: () => (prevented = true), ...event });
		return prevented;
	};
	return { ...one, fire, key };
}

const views = wired();
assert.deepEqual([...views.calls], ['fill', 'wire']);
assert.deepEqual(views.names(), VIEWS.apps, 'the view on screen at opening is drawn');
const { options } = views.calls;
assert.equal(options.measures, 'h3, dt > span');
assert.equal(options.answer, views.run('screenAnswer'));
assert.equal(options.found(3).replace(/[\u202f\u00a0]/g, ' '), 'Mesures trouvées : 3');
options.onShow('computer');
assert.deepEqual(views.names(), VIEWS.computer);
views.run('renderTopWindowsTable = () => { throw new Error("no") }');
assert.doesNotThrow(() => options.onShow('windows'));
assert.ok(views.banner(), 'a tab that fails to draw says so');
console.log('ok the views are wired to draw when shown');

const keys = wired();
keys.calls.length = 0;
assert.equal(keys.key({ key: 'k', ctrlKey: true }), true);
assert.equal(keys.key({ key: 'k', metaKey: true }), true);
assert.deepEqual([...keys.calls], ['search', 'search']);
keys.calls.length = 0;
assert.equal(keys.key({ key: 'k' }), false);
assert.equal(keys.key({ key: 'j', ctrlKey: true }), false);
assert.deepEqual([...keys.calls], []);
keys.key({ key: 'Escape' });
assert.deepEqual([...keys.calls], ['close']);
keys.calls.length = 0;
keys.calls.dismiss = true;
keys.key({ key: 'Escape' });
assert.deepEqual([...keys.calls], [], 'Escape closes one thing at a time');
console.log('ok Ctrl or Cmd K reaches the search and Escape closes the drill-down');

const sized = wired();
const frames = sized.timers.length;
sized.fire('resize', {});
assert.equal(sized.timers.length, frames, 'the same width redraws nothing');
sized.context.innerWidth = 500;
sized.fire('resize', {});
assert.equal(sized.timers.length, frames + 1);
sized.fire('resize', {});
assert.equal(sized.timers.length, frames + 1);
assert.equal(sized.timers.at(-1), sized.run('renderDashboard'));
console.log('ok a new width redraws once, at the next frame');

const press = wired();
const inside = {};
const outside = {};
const list = { open: true, contains: (node) => node === inside };
let asked;
press.context.document.querySelectorAll = (selector) => {
	asked = selector;
	return [list];
};
press.fire('click', { target: inside });
assert.equal(list.open, true);
press.fire('click', { target: outside });
assert.equal(list.open, false);
assert.equal(asked, '.filter-list[open]');
console.log('ok a press elsewhere closes an open list of filters');
