// tools/test/test-mutation-metrics-tools-page-entry.cjs

/**
 * ==============================================================================
 * MODULE: Typing Page Entry Point Test
 * DESCRIPTION:
 * What main.js binds on the typing dashboard: the keyboard shortcuts, Escape
 * closing one thing at a time, the find field, the redraw once a language
 * lands, the views, and the table boxes that scroll by keyboard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { createClassList } = require('./support/class-list.cjs');

const REDRAWN = [
	'fill_info_marks',
	'show_more_rows_button',
	'render_sfb_kpi',
	'render_lexical_kpi',
	'render_rhythm_kpi',
	'render_sessions_kpi',
	'render_charmix_kpi',
	'render_records_kpi',
	'_render_activity_calendar',
	'render_apps_kpi',
	'compute_manifest_metrics',
	'apply_local_filters'
];
const STUBS = [
	...REDRAWN,
	'render_media_keys',
	'wire_info_marks',
	'register_chart_parts',
	'draw_waiting',
	'render_answer_leads',
	'show_find_bar',
	'close_find_bar',
	'close_app_modal',
	'find_in_page'
];

// ====================================
// ======= 1/ The page it binds =======
// ====================================

/** An element with what main.js reads and writes. */
function element(properties = {}) {
	const listeners = {};
	return {
		style: {},
		attributes: {},
		classList: createClassList(),
		focused: 0,
		addEventListener(name, callback) {
			(listeners[name] ??= []).push(callback);
		},
		fire(name, event = {}) {
			const sent = { target: this, prevented: false, ...event };
			sent.preventDefault = () => (sent.prevented = true);
			(listeners[name] || []).forEach((callback) => callback(sent));
			return sent;
		},
		setAttribute(name, value) {
			this.attributes[name] = value;
		},
		removeAttribute(name) {
			delete this.attributes[name];
			if (name === 'tabindex') delete this.tabIndex;
		},
		focus() {
			this.focused++;
		},
		...properties
	};
}

/** A heading: its words, then an info tooltip the box name leaves out. */
function heading(words) {
	const node = element({ words, tip: 'Explanation' });
	node.cloneNode = (deep) => {
		let tip = node.tip;
		return {
			get textContent() {
				return deep ? node.words + tip : '';
			},
			querySelectorAll: (selector) =>
				selector === '.tooltip' ? [{ remove: () => (tip = '') }] : []
		};
	};
	return node;
}

/** A table box that fits, in a card titled by `title` (null: no card). */
function box(title, { block = true } = {}) {
	const card = title && {
		querySelector: (selector) => (selector === 'h2, h3' ? title : null)
	};
	return element({
		title,
		clientHeight: 100,
		scrollHeight: 100,
		clientWidth: 200,
		scrollWidth: 200,
		closest: (selector) => (block && selector === '.expanded-kpi-block' ? card : null),
		parentElement: block ? null : card
	});
}

/** The theme tokens of the page: named colors, and who hears an appearance change. */
function themeStub(state) {
	return {
		color: (name) => `color of ${name}`,
		onAppearanceChange: (callback) => (state.appearance = callback)
	};
}

/** A browser observer of one kind, which records what it watches. */
function observerStub(kind, observers) {
	return class {
		constructor(callback) {
			this.callback = callback;
		}
		observe(target, options) {
			assert.ok(target, `a ${kind} observer watches a node`);
			observers.push({ kind, target, options, callback: this.callback });
		}
	};
}

/**
 * Loads the real script in a page of its own.
 * @param {object} [options] - { ids, boxes, chart }.
 */
function load({ ids = {}, boxes = [], chart = true } = {}) {
	const calls = [];
	const observers = [];
	const elements = {
		measure_search: element(),
		find_bar: element(),
		find_input: element(),
		app_modal: element(),
		metrics_table_panel: element({ clientWidth: 500 }),
		metrics_table: element({ offsetWidth: 400 }),
		...ids
	};
	const document = element({
		body: {},
		getElementById: (id) => elements[id] ?? null,
		querySelectorAll: (selector) => (selector === '.ekpi-table-wrap' ? boxes : [])
	});
	const observer = (kind) => observerStub(kind, observers);
	const state = { wired: null, shown: 'overview', tooltip: false, appearance: null };
	const context = vm.createContext({
		document,
		app_state: {},
		typing_answer: { id: 'answer' },
		getComputedStyle: (node) => ({ fontFamily: node === document.body ? 'PageFont' : '' }),
		ThemeTokens: themeStub(state),
		AnswerPage: {
			wire(options) {
				state.wired = options;
				return {
					current: () => state.shown,
					refresh: () => calls.push('page.refresh'),
					show: (view) => {
						state.shown = view;
						calls.push(`page.show ${view}`);
					}
				};
			}
		},
		MutationObserver: observer('mutation'),
		ResizeObserver: observer('resize'),
		_t: (key) => `{count} ${key}`
	});
	context.window = context;
	STUBS.forEach(
		(name) =>
			(context[name] = (...args) =>
				calls.push([name, ...args.filter((arg) => typeof arg !== 'object')].join(' ')))
	);
	context.dismiss_info_marks = () => {
		calls.push('dismiss_info_marks');
		return state.tooltip;
	};
	context.name_keycode_layout = (source, meta) => ({ named: source, meta });
	if (chart) context.Chart = { defaults: { font: {} } };
	vm.runInContext(fs.readFileSync(shared('ui', 'metrics_typing', 'main.js'), 'utf8'), context);
	return {
		context,
		document,
		elements,
		calls,
		observers,
		state,
		/** The calls made since the last look. */
		taken: () => calls.splice(0),
		/** What the browser tells the watchers of `target` about one change. */
		changed(target, type) {
			observers
				.filter(
					(one) =>
						one.target === target &&
						(one.kind === 'resize'
							? type === 'size'
							: type === 'rows'
								? one.options.childList && one.options.subtree
								: type === 'text' && one.options.characterData && one.options.subtree)
				)
				.forEach((one) => one.callback());
		}
	};
}

/** A loaded page that is ready, with its calls forgotten. */
function ready(options) {
	const page = load(options);
	page.document.fire('DOMContentLoaded');
	page.taken();
	return page;
}

// ================================================
// ======= 2/ A language or a look changes ========
// ================================================

{
	const page = load();
	page.document.fire('i18n:applied');
	assert.deepEqual(page.taken(), ['render_media_keys', ...REDRAWN.filter(notMetrics)]);
	assert.equal(page.context.Chart.defaults.color, 'color of metrics-text-muted');
	assert.equal(page.context.Chart.defaults.font.family, 'PageFont');
	assert.equal(page.context.keycode_layout, undefined, 'no layout to name yet');

	page.context.keycode_layout_source = { 0: 'q' };
	page.context.driver_meta = { os: 'win' };
	page.context.app_state.did_apply_initial_reset = true;
	page.document.fire('i18n:applied');
	assert.deepEqual(page.context.keycode_layout, {
		named: { 0: 'q' },
		meta: { os: 'win' }
	});
	assert.deepEqual(page.taken(), ['render_media_keys', ...REDRAWN], 'the views too, once reset');
}

function notMetrics(name) {
	return name !== 'compute_manifest_metrics';
}

{
	// Before Chart.js is there, a redraw still draws everything else.
	const page = load({ chart: false });
	page.document.fire('i18n:applied');
	assert.ok(page.taken().includes('apply_local_filters'));

	const loaded = ready();
	loaded.context.Chart.defaults.color = 'stale';
	loaded.state.appearance();
	assert.deepEqual(loaded.taken(), REDRAWN.filter(notMetrics), 'a new look draws again');
	assert.equal(loaded.context.Chart.defaults.color, 'color of metrics-text-muted');
}

// ====================================
// ======= 3/ Ready, and views ========
// ====================================

{
	const page = load();
	page.document.fire('DOMContentLoaded');
	assert.equal(page.context.Chart.defaults.color, 'color of metrics-text-muted');
	assert.deepEqual(page.taken(), [
		'register_chart_parts',
		'fill_info_marks',
		'wire_info_marks',
		'draw_waiting overview'
	]);
	const { wired } = page.state;
	assert.equal(wired.answer, page.context.typing_answer);
	assert.equal(wired.measures, 'h2, h3, .split-label');
	assert.equal(wired.found(3), '3 ui_typing.page_found');

	wired.onShow('overview');
	assert.deepEqual(page.taken(), ['draw_waiting overview', 'render_answer_leads']);
	wired.onShow('speed');
	assert.deepEqual(page.taken(), ['draw_waiting speed']);

	page.context.app_state.on_render();
	assert.deepEqual(page.taken(), ['page.refresh', 'render_answer_leads']);
	page.context.show_typing_view('speed');
	assert.deepEqual(page.taken(), ['page.show speed', 'page.refresh'], 'no lead off the overview');
}

// ====================================
// ======= 4/ The shortcuts ===========
// ====================================

{
	const page = ready();
	const press = (key, modifiers = {}) => page.document.fire('keydown', { key, ...modifiers });
	for (const modifier of ['metaKey', 'ctrlKey']) {
		const search = press('k', { [modifier]: true });
		assert.equal(search.prevented, true);
		assert.deepEqual(page.taken(), []);
		const find = press('f', { [modifier]: true });
		assert.equal(find.prevented, true);
		assert.deepEqual(page.taken(), ['show_find_bar']);
	}
	assert.equal(page.elements.measure_search.focused, 2);
	for (const key of ['k', 'f', 'a', 'Enter']) assert.equal(press(key).prevented, false);
	assert.equal(press('a', { ctrlKey: true }).prevented, false);
	assert.deepEqual(page.taken(), [], 'letters typed without Ctrl or Cmd are just typed');
	assert.equal(page.elements.measure_search.focused, 2);

	// Escape: the help, then the find bar, then the application window.
	const escape = () => {
		press('Escape');
		return page.taken();
	};
	page.state.tooltip = true;
	page.elements.find_bar.style.display = 'flex';
	page.elements.app_modal.style.display = 'flex';
	assert.deepEqual(escape(), ['dismiss_info_marks']);
	page.state.tooltip = false;
	assert.deepEqual(escape(), ['dismiss_info_marks', 'close_find_bar']);
	page.elements.find_bar.style.display = 'none';
	assert.deepEqual(escape(), ['dismiss_info_marks', 'close_app_modal']);
	page.elements.app_modal.style.display = 'none';
	assert.deepEqual(escape(), ['dismiss_info_marks']);
}
{
	const page = ready({ ids: { find_bar: null, app_modal: null } });
	page.document.fire('keydown', { key: 'Escape' });
	assert.deepEqual(page.taken(), ['dismiss_info_marks'], 'a page without either');
}

// ================================================
// ======= 5/ The find field and the window =======
// ================================================

{
	const page = ready();
	const input = page.elements.find_input;
	const type = (key, shiftKey = false) => {
		const sent = input.fire('keydown', { key, shiftKey });
		return [sent.prevented, page.taken()];
	};
	assert.deepEqual(type('Enter'), [true, ['find_in_page true']]);
	assert.deepEqual(type('Enter', true), [true, ['find_in_page false']]);
	assert.deepEqual(type('Escape'), [true, ['close_find_bar']]);
	assert.deepEqual(type('a'), [false, []]);
	input.fire('input');
	assert.deepEqual(page.taken(), ['find_in_page true'], 'results appear as the query is typed');

	const modal = page.elements.app_modal;
	modal.fire('click', { target: {} });
	assert.deepEqual(page.taken(), [], 'a click inside the window keeps it open');
	modal.fire('click');
	assert.deepEqual(page.taken(), ['close_app_modal']);

	ready({ ids: { find_input: null, app_modal: null } });
}
for (const missing of ['metrics_table_panel', 'metrics_table']) {
	const page = load({ ids: { [missing]: null } });
	assert.throws(() => page.document.fire('DOMContentLoaded'), /metrics table panel missing/);
}

// ===================================================
// ======= 6/ Boxes that scroll by keyboard ==========
// ===================================================

{
	const title = heading(' Words\n  typed ');
	const wide = box(title);
	const tall = box(heading('Hands'), { block: false });
	const untitled = box(null);
	wide.scrollWidth = 300;
	const page = ready({ boxes: [wide, tall, untitled] });
	const named = { tabindex: '0', role: 'region', 'aria-label': 'Words typed' };
	assert.deepEqual(wide.attributes, named, 'a scrolling box is a stop named by its card');
	assert.deepEqual(tall.attributes, {}, 'a box that fits is no stop');
	assert.deepEqual(untitled.attributes, {});

	tall.scrollHeight = 101;
	untitled.scrollHeight = 400;
	page.changed(tall, 'rows');
	page.changed(untitled, 'size');
	assert.deepEqual(tall.attributes, { tabindex: '0', role: 'region', 'aria-label': 'Hands' });
	assert.deepEqual(untitled.attributes, { tabindex: '0' }, 'no name, so no region');

	wide.scrollWidth = 200;
	page.changed(wide, 'size');
	assert.deepEqual(wide.attributes, {});

	// The heading is translated, or emptied, after the box was wired.
	wide.scrollWidth = 201;
	page.changed(wide, 'size');
	title.words = 'Mots';
	page.changed(title, 'text');
	assert.equal(wide.attributes['aria-label'], 'Mots');
	title.words = 'Mots saisis';
	page.changed(title, 'rows');
	assert.equal(wide.attributes['aria-label'], 'Mots saisis');
	title.words = '';
	page.changed(title, 'text');
	assert.deepEqual(wide.attributes, { tabindex: '0' });
}

// The main table: a stop only once it is wider than its panel.
{
	const page = ready();
	const { metrics_table: table, metrics_table_panel: panel } = page.elements;
	assert.equal(panel.tabIndex, undefined);
	assert.equal(panel.classList.contains('table-container-scrolls'), false);
	table.offsetWidth = 501;
	page.changed(table, 'size');
	assert.equal(panel.tabIndex, 0);
	assert.equal(panel.classList.contains('table-container-scrolls'), true);
	table.offsetWidth = 500;
	page.changed(panel, 'size');
	assert.equal(panel.tabIndex, undefined);
	assert.equal(panel.classList.contains('table-container-scrolls'), false);
}
{
	const wide = element({ offsetWidth: 900 });
	const page = ready({ ids: { metrics_table: wide } });
	assert.equal(page.elements.metrics_table_panel.tabIndex, 0, 'wired already too wide');
}

console.log('[OK] typing page entry point: shortcuts, redraws, views and scrolling boxes.');
