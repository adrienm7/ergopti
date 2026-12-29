// tools/test/test-mutation-screen-time-state-window.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Window and Its Filters
 * DESCRIPTION:
 * Drives the filters and the publications of the real apps page and states which
 * dates, pills and views the user then gets.
 *
 * FEATURES & RATIONALE:
 * 1. A choice made by the user survives new data: the date, the types, the days.
 * 2. A drawing that fails says so on screen, and the alert leaves with it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsAppsPage } = require('./support/metrics-apps-page.cjs');

/** An element that remembers who listens to it and can be acted on. */
function control(element) {
	const listeners = [];
	const classes = new Set();
	element.listeners = listeners;
	element.classes = classes;
	element.addEventListener = (name, callback) => listeners.push({ name, callback });
	element.classList = {
		toggle: (name, on) => (on ? classes.add(name) : classes.delete(name)),
		contains: (name) => classes.has(name)
	};
	element.fire = (name, event = { target: element }) =>
		listeners.filter((one) => one.name === name).forEach((one) => one.callback(event));
	return element;
}

/** A filter row whose buttons are those its markup declares. */
function pillBox(element) {
	element.buttons = [];
	element.querySelectorAll = (selector) => {
		const attribute = /button\[([a-z-]+)\]/.exec(selector)[1];
		const found = [...element.innerHTML.matchAll(/<button ([^>]*)>([^<]*)<\/button>/g)];
		element.buttons = found.map(([, attributes, label]) => {
			const read = (name) => new RegExp(`${name}="([^"]*)"`).exec(attributes)?.[1];
			const button = control({});
			return Object.assign(button, {
				label,
				value: read(attribute),
				pressed: read('aria-pressed'),
				active: /class="filter-btn active"/.test(attributes),
				getAttribute: read
			});
		});
		return element.buttons;
	};
	return element;
}

/** The page with working filters, its drawings counted instead of made. */
function fixture() {
	const page = loadMetricsAppsPage();
	const { context, elements } = page;
	// The tag asked for is what the reader's browser would build.
	const create = context.document.createElement;
	context.document.createElement = (tag) => Object.assign(create(tag), { tagName: tag });
	const add = (id) => {
		const element = context.document.createElement('div');
		elements.set(id, element);
		return element;
	};
	for (const id of [...elements.keys(), 'btn-compare-prev', 'btn-count-awake'])
		control(elements.get(id) || add(id));
	const categories = pillBox(add('category-filter-buttons'));
	const weekdays = pillBox(add('weekday-filter-buttons'));
	const run = (code) => vm.runInContext(code, context);
	const get = (code) => structuredClone(run(code));
	run('var renders = 0; const realRender = renderDashboard; renderDashboard = () => renders++;');
	const dates = () => elements.get('date-select').children.map((o) => [o.value, o.textContent]);
	const press = (box, value) => box.buttons.find((button) => button.value === value).fire('click');
	const pressed = (box) => box.buttons.map((button) => button.active);
	return {
		...page,
		run,
		get,
		add,
		dates,
		press,
		pressed,
		categories,
		weekdays,
		renders: () => get('renders'),
		publish: context.window.bootstrapMetricsAppsData
	};
}

const MANIFEST = {
	'2026-12-19': { Mail: { category: 'Business' }, _system: { locked_ms: 1 } },
	'2026-12-21': { '~_sys': { category: 'Games' }, _sys: {}, Code: {} },
	garbage: { Ghost: { category: 'Music' } },
	'2026-12-20': { Code: { category: 'Developer tools' } }
};

const window_ = fixture();
window_.publish(MANIFEST, {}, { Code: 'icon' });
assert.deepEqual(window_.dates(), [
	['2026-12-21', '21/12/2026'],
	['2026-12-20', '20/12/2026'],
	['2026-12-19', '19/12/2026']
]);
const select = window_.elements.get('date-select');
assert.equal(select.value, '2026-12-21');
assert.equal(select.innerHTML, '', 'nothing but the options is written in the list');
assert.ok(select.children.every((option) => option.tagName === 'option'));
assert.equal(window_.get('currentSelectedDate'), '2026-12-21');
assert.equal(window_.get('appIcons.Code'), 'icon');
assert.equal(window_.renders(), 1);
select.fire('change', { target: { value: '2026-12-19' } });
assert.equal(window_.get('currentSelectedDate'), '2026-12-19');
assert.equal(window_.renders(), 2);
window_.publish(MANIFEST);
assert.equal(select.value, '2026-12-19', 'the chosen day outlives new data');
assert.equal(window_.dates().length, 3, 'the list is written again, not appended');
assert.deepEqual(window_.get('appIcons'), {});
assert.equal(select.listeners.length, 1, 'the filters are bound once');
window_.publish({ '2026-12-01': {} });
assert.equal(select.value, '2026-12-01', 'a day no longer recorded gives way to the newest');
window_.publish(null, null, null);
assert.deepEqual(window_.dates(), []);
assert.equal(window_.get('currentSelectedDate'), null);
assert.deepEqual(window_.get('[manifestData, userCategories, appIcons]'), [{}, {}, {}]);
assert.equal(window_.renders(), 5);
console.log('ok the dates listed are those recorded, the chosen one kept');

const live = fixture();
live.publish({ '2026-12-20': { A: {} } });
live.run('getAggregatedData()');
live.context.window.receive_live_update(null);
assert.equal(live.renders(), 1);
live.context.window.receive_live_update({ '2026-12-21': { B: {} } });
assert.deepEqual(live.get('Object.keys(manifestData)'), ['2026-12-20', '2026-12-21']);
assert.equal(live.renders(), 2);
assert.deepEqual(live.get('Object.keys(getAggregatedData().apps)'), ['A']);
// The day on screen changes in place: the retained figures must not answer.
live.context.window.receive_live_update({ '2026-12-20': { A: {}, C: {} } });
assert.deepEqual(live.get('Object.keys(getAggregatedData().apps)'), ['A', 'C']);
console.log('ok a live update adds its days to those already shown');

const filters = fixture();
filters.publish(MANIFEST);
const container = filters.elements.get('date-select-container');
const period = filters.elements.get('period-select');
assert.equal(period.value, 'week');
period.fire('change', { target: { value: 'all' } });
assert.equal(filters.get('currentPeriod'), 'all');
assert.equal(container.hidden, true, 'no day to choose over the whole history');
period.fire('change', { target: { value: 'day' } });
assert.equal(container.hidden, false);
filters.elements.get('btn-refresh').fire('click');
assert.equal(filters.renders(), 4);
filters.elements.get('btn-add-app').fire('click');
assert.deepEqual(structuredClone(filters.posts.at(-1)), { action: 'pick' });
for (const [id, flag] of [
	['btn-compare-prev', 'currentCompareEnabled'],
	['btn-count-awake', 'currentCountAwake']
]) {
	const button = filters.elements.get(id);
	assert.equal(button['aria-pressed'], 'false', id);
	assert.equal(button.classes.has('active'), false, id);
	const renders = filters.renders();
	button.fire('click');
	assert.equal(filters.get(flag), true, id);
	assert.equal(button['aria-pressed'], 'true', id);
	assert.equal(button.classes.has('active'), true, id);
	assert.equal(filters.renders(), renders + 1, id);
	button.fire('click');
	assert.equal(filters.get(flag), false, id);
	assert.equal(button['aria-pressed'], 'false', id);
}
console.log('ok each filter changes what is drawn and says its state');

const pills = fixture();
pills.run('userCategories = {}');
pills.publish(MANIFEST, { Mail: { type: 'A<"b' } });
const { categories, weekdays } = pills;
// The types of the recorded apps only: not the system entries.
assert.deepEqual(
	categories.buttons.map((button) => button.label),
	['A&lt;&quot;b', 'Développement', 'Général', 'Jeux', 'Musique']
);
assert.deepEqual(pills.pressed(categories), [true, true, true, true, true]);
assert.ok(categories.buttons.every((button) => button.pressed === 'true'));
assert.equal(categories.innerHTML.replace(/<li>.*?<\/li>/g, ''), '', 'nothing between the pills');
let renders = pills.renders();
pills.press(categories, 'Jeux');
assert.deepEqual(pills.get('[...currentCategoryFilter]'), [
	'A<"b',
	'Développement',
	'Général',
	'Musique'
]);
assert.deepEqual(pills.pressed(categories), [true, true, true, false, true]);
assert.equal(categories.buttons[3].pressed, 'false');
assert.equal(categories.buttons[3].getAttribute('class'), 'filter-btn');
assert.equal(categories.buttons[2].getAttribute('class'), 'filter-btn active');
assert.equal(pills.renders(), renders + 1);
pills.publish(MANIFEST, { Mail: { type: 'A<"b' } });
assert.deepEqual(pills.pressed(categories), [true, true, true, false, true]);
pills.press(categories, 'Jeux');
assert.equal(pills.get('currentCategoryFilter'), null, 'all kept is no filter');
assert.deepEqual(pills.pressed(categories), [true, true, true, true, true]);

assert.deepEqual(
	weekdays.buttons.map((button) => button.value),
	['0', '1', '2', '3', '4', '5', '6']
);
assert.deepEqual(
	weekdays.buttons.map((button) => button.label),
	structuredClone(pills.run('weekday_names()'))
);
assert.equal(new Set(weekdays.buttons.map((button) => button.label)).size, 7);
renders = pills.renders();
pills.press(weekdays, '6');
assert.deepEqual(pills.get('[...currentWeekdayFilter]'), [0, 1, 2, 3, 4, 5]);
assert.deepEqual(pills.pressed(weekdays), [true, true, true, true, true, true, false]);
assert.equal(pills.renders(), renders + 1);
pills.publish(MANIFEST);
assert.deepEqual(pills.pressed(weekdays), [true, true, true, true, true, true, false]);
pills.press(weekdays, '0');
assert.deepEqual(pills.get('[...currentWeekdayFilter]'), [1, 2, 3, 4, 5]);
pills.press(weekdays, '0');
pills.press(weekdays, '6');
assert.equal(pills.get('currentWeekdayFilter'), null);
console.log('ok a pill removes one type or weekday, and puts it back');

const system = fixture();
system.publish({ '2026-12-21': { _system: {}, _sys: {}, A: { category: 'Games' } } });
assert.deepEqual(
	system.categories.buttons.map((button) => button.label),
	['Jeux'],
	'the computer itself is no application'
);
system.run('getAggregatedData()');
system.run('var same = manifestData; same["2026-12-21"].B = {}');
system.context.window.bootstrapMetricsAppsData(system.run('same'), system.run('userCategories'));
assert.deepEqual(system.get('Object.keys(getAggregatedData().apps)'), ['A', 'B']);
console.log('ok only applications give types, and data handed again is read again');

const half = fixture();
half.elements.delete('weekday-filter-buttons');
assert.doesNotThrow(() => half.publish(MANIFEST));
assert.equal(half.categories.innerHTML, '');
const other = fixture();
other.elements.delete('category-filter-buttons');
assert.doesNotThrow(() => other.publish(MANIFEST));
assert.equal(other.weekdays.innerHTML, '');
assert.doesNotThrow(() => fixture().run('manifestData = { d: null }; rebuildFilterButtons()'));
for (const missing of ['date-select', 'period-select']) {
	const bare = fixture();
	bare.elements.delete(missing);
	bare.publish(MANIFEST);
	assert.equal(bare.renders(), 0, missing);
}
const toggles = fixture();
toggles.elements.delete('btn-compare-prev');
assert.doesNotThrow(() => toggles.publish(MANIFEST));
console.log('ok a page missing a control draws no filter for it');

// A language received after the data: the selected types stay selected.
const language = fixture();
language.publish({ '2026-12-21': { A: { category: 'Games' }, B: { category: 'Music' } } });
language.press(language.categories, 'Musique');
language.run('getAggregatedData(); var marks = 0; fill_info_marks = () => marks++;');
language.run(
	'window._i18n_strings = { "app_category.games": "Games!", "app_category.music": "Tunes" }'
);
const applied = () =>
	language.listeners.filter(({ name }) => name === 'i18n:applied').forEach((l) => l.callback());
renders = language.renders();
applied();
assert.deepEqual(language.get('[...currentCategoryFilter]'), ['Games!']);
assert.deepEqual(
	language.categories.buttons.map((button) => [button.label, button.active]),
	[
		['Games!', true],
		['Tunes', false]
	]
);
assert.equal(language.get('marks'), 1);
assert.equal(language.renders(), renders + 1);
assert.equal(language.get('window.appsFilterPerformance.entries'), 0);
language.run('currentCategoryFilter = null');
applied();
assert.equal(language.get('currentCategoryFilter'), null);
console.log('ok a change of language keeps the selected types');
