// tools/test/test-mutation-screen-time-state-publications.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Publications and Retained Figures
 * DESCRIPTION:
 * Calls the functions the hosts call on the real apps page and states what is
 * accepted, what is redrawn and when the figures are computed again.
 *
 * FEATURES & RATIONALE:
 * 1. A refused publication must leave the data, the types and the icons as they
 *    were: the user would otherwise read another computer's or an older figure.
 * 2. A retained figure is reused only for the very same question.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsAppsPage } = require('./support/metrics-apps-page.cjs');

/** A loaded page whose drawings are counted, not made. */
function fixture() {
	const { context } = loadMetricsAppsPage();
	const run = (code) => vm.runInContext(code, context);
	run(`var drawn = { init: 0, render: 0, buttons: 0 };
		initDashboard = () => drawn.init++;
		renderDashboard = () => drawn.render++;
		rebuildFilterButtons = () => drawn.buttons++;`);
	const freshness = [];
	context.metrics_freshness = { mark_incomplete: (...args) => freshness.push(args) };
	return {
		context,
		run,
		freshness,
		data: context.window.publishMetricsAppsData,
		categories: context.window.publishMetricsAppsCategories,
		state: () => structuredClone(run('[manifestData, userCategories, appIcons]')),
		drawn: () => structuredClone(run('drawn')),
		stats: () => structuredClone(run('window.appsFilterPerformance'))
	};
}
const at = (manifest, categories, more = {}) => ({
	manifest_revision: manifest,
	categories_revision: categories,
	...more
});

// Refusals.
const page = fixture();
assert.equal(page.data({ a: 1 }, { b: 2 }, { c: 3 }, at(0, 0)), true);
const before = page.state();
const drawnBefore = page.drawn();
for (const bad of [null, undefined, 'x', 7, [1, 1]])
	assert.throws(
		() => page.data({ z: 1 }, { z: 1 }, { z: 1 }, bad),
		(error) => error.name === 'TypeError' && /component revisions/.test(error.message),
		`revisions ${JSON.stringify(bad)}`
	);
for (const bad of [-1, 1.5, '2', undefined, null, NaN, Number.MAX_SAFE_INTEGER + 1]) {
	for (const [manifest, categories] of [
		[bad, 5],
		[5, bad]
	]) {
		assert.throws(
			() => page.data({ z: 1 }, { z: 1 }, { z: 1 }, at(manifest, categories)),
			(error) => error.name === 'TypeError' && /nonnegative safe integer/.test(error.message),
			`data ${manifest}/${categories}`
		);
	}
	assert.throws(() => page.categories({ z: 1 }, bad), /nonnegative safe integer/);
}
assert.deepEqual(page.state(), before);
assert.deepEqual(page.drawn(), drawnBefore);
assert.equal(
	page.data({ d: 1 }, { e: 1 }, {}, at(1, Number.MAX_SAFE_INTEGER)),
	true,
	'the largest safe revision is a revision'
);
console.log('ok an invalid revision is refused and changes nothing');

// Ordering and independence of the two components.
const order = fixture();
assert.equal(order.data({ m: 2 }, { c: 2 }, { i: 2 }, at(2, 2)), true);
assert.equal(order.drawn().init, 1);
assert.equal(order.data({ m: 1 }, { c: 1 }, { i: 1 }, at(2, 2)), false);
assert.equal(order.data({ m: 1 }, { c: 1 }, { i: 1 }, at(1, 1)), false);
assert.equal(order.drawn().init, 1, 'a stale publication draws nothing');
assert.deepEqual(order.state(), [{ m: 2 }, { c: 2 }, { i: 2 }]);
assert.equal(order.data({ m: 3 }, { c: 1 }, { i: 3 }, at(3, 1)), true);
assert.deepEqual(order.state(), [{ m: 3 }, { c: 2 }, { i: 3 }]);
assert.equal(order.data({ m: 1 }, { c: 4 }, { i: 1 }, at(1, 4)), true);
assert.deepEqual(order.state(), [{ m: 3 }, { c: 4 }, { i: 3 }]);
assert.equal(order.drawn().init, 3);
assert.equal(order.data(null, null, null, at(4, 5)), true);
assert.deepEqual(order.state(), [{}, {}, {}]);
console.log('ok each component is published in order, on its own revision');

const edit = fixture();
assert.equal(edit.categories({ A: 1 }, 3), true);
assert.deepEqual(edit.state()[1], { A: 1 });
assert.deepEqual(edit.drawn(), { init: 0, render: 1, buttons: 1 });
assert.equal(edit.categories({ B: 1 }, 3), false);
assert.equal(edit.categories({ B: 1 }, 2), false);
assert.deepEqual(edit.drawn(), { init: 0, render: 1, buttons: 1 });
assert.equal(edit.data({}, { C: 1 }, {}, at(0, 2)), true);
assert.deepEqual(edit.state()[1], { A: 1 }, 'a later type edit outlives an older bootstrap');
assert.equal(edit.categories(null, 4), true);
assert.deepEqual(edit.state()[1], {});
edit.context.window.updateUserCategories({ D: 1 });
assert.deepEqual(edit.state()[1], { D: 1 });
assert.deepEqual(edit.drawn(), { init: 1, render: 3, buttons: 3 });
edit.context.window.updateUserCategories(null);
assert.deepEqual(edit.state()[1], {});
console.log('ok a type edit redraws the filters and the figures');

const partial = fixture();
partial.data({}, {}, {}, at(1, 1, { manifest_incomplete: true }));
partial.data({}, {}, {}, at(2, 2, { manifest_incomplete: 'yes' }));
partial.data({}, {}, {}, at(2, 3, { manifest_incomplete: true }));
partial.data({}, {}, {}, at(3, 3));
assert.deepEqual(partial.freshness, [
	['manifest', true],
	['manifest', false],
	['manifest', false]
]);
const unmarked = fixture();
unmarked.context.metrics_freshness = undefined;
assert.equal(unmarked.data({ m: 1 }, {}, {}, at(1, 1)), true);
console.log('ok an incomplete read is said, and only with the manifest it came from');

// Retained figures.
const DAY = '2026-12-21';
const cache = fixture();
assert.deepEqual(cache.stats(), { hits: 0, misses: 0, lastAggregationMs: 0, entries: 0 });
cache.run('var clock = 100; Date.now = () => (clock += 7);');
cache.run(`manifestData = { '${DAY}': { A: { app_time_ms: 5 } } };
	userCategories = {}; currentPeriod = 'week';`);
const ask = () => cache.run('getAggregatedData()');
const first = ask();
assert.deepEqual(cache.stats(), { hits: 0, misses: 1, lastAggregationMs: 7, entries: 1 });
assert.equal(ask(), first);
assert.deepEqual(cache.stats(), { hits: 1, misses: 1, lastAggregationMs: 0, entries: 1 });

const changes = [
	'currentPeriod = "day"',
	`currentSelectedDate = "${DAY}"`,
	'currentCategoryFilter = new Set(["a", "b"])',
	'currentWeekdayFilter = new Set([0, 1])',
	'currentCountAwake = true',
	'window._i18n_locale = "en"'
];
for (const change of changes) {
	const misses = cache.stats().misses;
	const held = ask();
	cache.run(change);
	assert.notEqual(ask(), held, change);
	assert.equal(cache.stats().misses, misses + 1, change);
}
assert.equal(cache.stats().entries, 4, 'only the latest four questions are kept');
const ordered = ask();
cache.run('currentCategoryFilter = new Set(["b", "a"]); currentWeekdayFilter = new Set([1, 0])');
assert.equal(ask(), ordered, 'a filter is the same set in any order');
console.log('ok every filter is its own question');

const lru = fixture();
const question = (date) => {
	lru.run(`currentSelectedDate = ${JSON.stringify(date)}`);
	return lru.run('getAggregatedData()');
};
const kept = ['a', 'b', 'c', 'd'].map(question);
assert.equal(question('a'), kept[0]);
question('e');
assert.equal(question('a'), kept[0], 'a question asked again is the youngest');
assert.notEqual(question('b'), kept[1], 'the oldest question is forgotten');
assert.equal(lru.stats().entries, 4);
console.log('ok the least recently asked figures are forgotten first');

// A replaced manifest, type list or catalogue is never answered from before.
for (const replace of [
	'manifestData = {}',
	'userCategories = {}',
	'window._i18n_strings = { ...window._i18n_strings }'
]) {
	const owner = fixture();
	const held = owner.run('getAggregatedData()');
	owner.run(replace);
	assert.notEqual(owner.run('getAggregatedData()'), held, replace);
	assert.equal(owner.stats().entries, 1, replace);
}
const dropped = fixture();
dropped.run('getAggregatedData(); invalidateAggregationCache()');
assert.equal(dropped.stats().entries, 0);
for (const [name, publish] of [
	['data', (target) => target.data({}, {}, {}, at(1, 1))],
	['categories', (target) => target.categories({}, 1)],
	['update', (target) => target.context.window.updateUserCategories({})]
]) {
	const target = fixture();
	target.run('getAggregatedData()');
	publish(target);
	assert.equal(target.stats().entries, 0, name);
}
console.log('ok new data drops the retained figures');
