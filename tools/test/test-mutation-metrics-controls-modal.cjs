// tools/test/test-mutation-metrics-controls-modal.cjs

/**
 * ==============================================================================
 * MODULE: Dashboard Application Window
 * DESCRIPTION:
 * Drives the application filter window of the real typing dashboard page: the
 * list and its search, select all, none and one, the label of the filter
 * button, what stays reachable while the window is open, and how it closes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));
const APPS = ['Éditeur', 'Browser', '<b>"Q&A"'];

/**
 * The typing page with its application window, the page behind it and the
 * control that has the focus.
 */
function open() {
	const page = loadMetricsTypingPage('windows');
	const { context, elements } = page;
	const run = (code) => vm.runInContext(code, context);
	const focused = [];
	const node = (id, tagName = 'DIV') => ({
		id,
		tagName,
		inert: false,
		isConnected: true,
		focus: () => focused.push(id)
	});
	const header = node('header');
	const main = node('main');
	const script = node('', 'SCRIPT');
	const modal = elements.get('app_modal');
	modal.id = 'app_modal';
	modal.tagName = 'DIV';
	modal.inert = false;
	modal.style.display = 'none';
	context.document.body.children = [header, main, modal, script];
	context.document.activeElement = node('opener');
	const search = elements.get('app_search');
	search.focus = () => focused.push('search');
	/** Every refresh the closing asks for, with what a live region is told then. */
	const applied = [];
	context.apply_date_app_filters = () => applied.push(run('page_returning_from_inert'));
	context.test_apps = APPS;
	run(`app_state.available_apps = [...test_apps];
		app_state.selected_apps = new Set(test_apps);
		app_state.app_selection_mode = APP_SELECTION_MODE.ALL;`);
	const text = (key) => {
		assert.ok(context._i18n_strings[key], `${key} is a text of the page`);
		return context._i18n_strings[key];
	};
	const button = elements.get('app_filter_btn');
	const list = elements.get('app_list');
	/** The rows the user sees: name, whether ticked, and the icon. */
	const rows = () =>
		[...(list.innerHTML || '').matchAll(/<li><label class="app-item">(.*?)<\/label><\/li>/g)].map(
			([, row]) => ({
				value: row.match(/value="([^"]*)"/)[1],
				ticked: /value="[^"]*" checked/.test(row),
				name: row.match(/<span class="app-name">(.*?)<\/span>/)[1],
				image: row.match(/<img src="([^"]*)"/)?.[1] ?? null,
				initial: row.match(/class="app-icon-div"[^>]*>(.*?)<\/span>/)?.[1] ?? null,
				color: row.match(/color-mix\(in srgb, ([^,]+), black 60%\)/)?.[1] ?? null
			})
		);
	const selected = () => plain(run('[...app_state.selected_apps]'));
	const mode = () => run('app_state.app_selection_mode');
	const inert = () => [header.inert, main.inert, modal.inert, script.inert];
	const escape = (key = 'Escape') => {
		for (const listener of page.listeners.filter((entry) => entry.name === 'keydown'))
			listener.callback({ key, preventDefault() {}, target: {} });
	};
	return {
		page,
		context,
		elements,
		run,
		node,
		modal,
		search,
		list,
		button,
		focused,
		applied,
		text,
		rows,
		selected,
		mode,
		inert,
		escape
	};
}

// ====================================
// ====================================
// ======= 1/ Open and Close ==========
// ====================================
// ====================================

{
	const view = open();
	view.search.value = 'typed earlier';
	view.run('open_app_modal()');
	assert.equal(view.modal.style.display, 'flex');
	assert.equal(view.search.value, '', 'the search starts empty');
	assert.deepEqual(view.focused, ['search']);
	assert.deepEqual(view.inert(), [true, true, false, false], 'only the window is reachable');
	assert.equal(view.rows().length, APPS.length);

	// Opened again from inside: the first opener is still the one to come back to.
	view.context.document.activeElement = view.node('inside');
	view.run('open_app_modal()');
	view.focused.length = 0;
	view.run('close_app_modal()');
	assert.equal(view.modal.style.display, 'none');
	assert.deepEqual(view.inert(), [false, false, false, false]);
	assert.deepEqual(view.applied, [true], 'the figures follow, and the page says so a frame later');
	assert.equal(view.run('page_returning_from_inert'), false);
	assert.equal(view.button.innerText, view.text('ui_typing.apps_all'));
	assert.deepEqual(view.focused, ['opener']);

	view.run('close_app_modal()');
	assert.deepEqual(view.applied, [true, false], 'a closed window comes back from nothing');
	assert.deepEqual(view.focused, ['opener'], 'and takes no focus');
}
for (const [label, opener] of [
	['a removed control', { isConnected: false, focus: () => assert.fail('focused a removed one') }],
	['a control that cannot take it', { isConnected: true, focus: 'no' }],
	['no control', null]
]) {
	const view = open();
	view.context.document.activeElement = opener;
	view.run('open_app_modal()');
	view.run('close_app_modal()');
	assert.equal(view.modal.style.display, 'none', label);
	assert.deepEqual(view.focused, ['search'], label);
}
{
	// A refresh that fails leaves the page's announcements as they were.
	const view = open();
	view.context.apply_date_app_filters = () => {
		throw new Error('no table');
	};
	view.run('open_app_modal()');
	assert.throws(() => view.run('close_app_modal()'), /no table/);
	assert.equal(view.run('page_returning_from_inert'), false);
}
{
	const view = open();
	view.escape();
	assert.deepEqual(view.applied, [], 'Escape with no window open changes nothing');
	view.run('open_app_modal()');
	view.escape('Enter');
	assert.equal(view.modal.style.display, 'flex');
	view.escape();
	assert.equal(view.modal.style.display, 'none');
	assert.equal(view.applied.length, 1);
	view.elements.delete('app_modal');
	view.escape();
	assert.equal(view.applied.length, 1);
}
{
	const view = open();
	view.elements.delete('app_search');
	view.run('open_app_modal()');
	assert.equal(view.modal.style.display, 'flex', 'a window without a search box opens');
	assert.equal(view.rows().length, APPS.length);
}

// ====================================
// ====================================
// ======= 2/ Selecting ===============
// ====================================
// ====================================

{
	const view = open();
	const tick = (value, checked) => {
		view.context.box = { value, checked };
		view.run('toggle_app_selection(box)');
	};
	view.run('deselect_all_apps()');
	assert.deepEqual(view.selected(), []);
	assert.equal(view.mode(), 'none');
	assert.deepEqual(
		view.rows().map((row) => row.ticked),
		[false, false, false]
	);
	tick('Browser', true);
	assert.deepEqual(view.selected(), ['Browser']);
	assert.equal(view.mode(), 'subset');
	tick('Browser', false);
	assert.deepEqual(view.selected(), []);
	assert.equal(view.mode(), 'none');
	for (const app of APPS) tick(app, true);
	assert.equal(view.mode(), 'all');
	tick('Browser', false);
	assert.equal(view.mode(), 'subset');
	view.run('select_all_apps()');
	assert.deepEqual(view.selected(), APPS);
	assert.equal(view.mode(), 'all');
	assert.deepEqual(
		view.rows().map((row) => row.ticked),
		[true, true, true]
	);
	// A stale name ticked from elsewhere is dropped by « all ».
	tick('Gone', true);
	view.run('select_all_apps()');
	assert.deepEqual(view.selected(), APPS);
}

// ====================================
// ====================================
// ======= 3/ The button label ========
// ====================================
// ====================================

{
	const view = open();
	const label = (selected, mode, available = APPS) => {
		view.context.case_of = { selected, mode, available };
		view.run(`app_state.available_apps = [...case_of.available];
			app_state.selected_apps = new Set(case_of.selected);
			app_state.app_selection_mode = case_of.mode;
			update_app_btn_text();`);
		return [view.button.innerText, view.button.classList.contains('active')];
	};
	assert.deepEqual(label(APPS, 'all'), [view.text('ui_typing.apps_all'), true]);
	const some = view.text('ui_typing.apps_some').replace('{n}', '2').replace('{total}', '3');
	assert.deepEqual(label(APPS.slice(1), 'subset'), [some, false]);
	assert.deepEqual(label([], 'none'), [view.text('ui_typing.apps_none'), false]);
	assert.deepEqual(label(APPS, 'all'), [view.text('ui_typing.apps_all'), true]);
	// Nothing recorded and « none » chosen: the button does not claim all of them.
	assert.deepEqual(label([], 'none', []), [view.text('ui_typing.apps_none'), false]);
	assert.deepEqual(label([], 'all', []), [view.text('ui_typing.apps_all'), true]);

	// A new interface language rewrites the declared label: the count comes back.
	label(APPS.slice(1), 'subset');
	view.button.innerText = 'declared';
	for (const listener of view.page.listeners.filter((entry) => entry.name === 'i18n:applied'))
		if (listener.callback === view.context.update_app_btn_text) listener.callback();
	assert.equal(view.button.innerText, some);
	view.elements.delete('app_filter_btn');
	view.run('update_app_btn_text()');
}

// ====================================
// ====================================
// ======= 4/ The list and search =====
// ====================================
// ====================================

{
	const view = open();
	view.context.window.app_icons = { Browser: 'data:image/png;base64,AAAA', Éditeur: '' };
	view.run('render_app_list()');
	const escaped = '&lt;b&gt;&quot;Q&amp;A&quot;';
	assert.deepEqual(
		view.rows().map((row) => [row.name, row.value, row.ticked, row.image, row.initial]),
		[
			['Éditeur', 'Éditeur', true, null, 'É'],
			['Browser', 'Browser', true, 'data:image/png;base64,AAAA', null],
			[escaped, escaped, true, null, '&lt;']
		],
		'names are shown as text, an icon replaces the initial'
	);
	const search = (value) => {
		view.search.value = value;
		view.run('render_app_list()');
		return view.rows().map((row) => row.name);
	};
	assert.deepEqual(search('OWS'), ['Browser'], 'whatever the capitals');
	// The same letter typed composed or as a letter and its accent.
	assert.deepEqual(search('é'.normalize('NFD')), ['Éditeur']);
	view.run(`app_state.available_apps = ['${'Élan'.normalize('NFD')}']`);
	assert.deepEqual(search('é'.normalize('NFC')).length, 1);
	assert.equal(view.rows()[0].initial, 'É'.normalize('NFC'));
	assert.deepEqual(search('zzz'), []);
	assert.ok(view.list.innerHTML.includes(view.text('ui_typing.no_app_found')));
	view.elements.delete('app_search');
	view.run('render_app_list()');
	assert.equal(view.rows().length, 1, 'no search box: every application');
	view.elements.delete('app_list');
	view.run('render_app_list()');
}
{
	// The initial is a whole visible character; names of Object are no icons.
	const view = open();
	const family = '👨‍👩‍👧';
	view.context.window.app_icons = {};
	view.context.names = [`${family} chat`, 'constructor', 'ße'];
	view.run(
		'app_state.available_apps = [...names]; app_state.selected_apps = new Set(); render_app_list()'
	);
	assert.deepEqual(
		view.rows().map((row) => [row.image, row.initial, row.ticked]),
		[
			[null, family, false],
			[null, 'C', false],
			[null, 'SS', false]
		]
	);
	view.context.window.app_icons = null;
	view.run('render_app_list()');
	assert.equal(view.rows()[1].initial, 'C');
}

// =====================================
// =====================================
// ======= 5/ Badge colors =============
// =====================================
// =====================================

{
	const view = open();
	const color = (name) => {
		view.context.app_name = name;
		return view.run('get_app_color(app_name)');
	};
	const token = (name) => view.run(`ThemeTokens.color('${name}')`);
	// An application keeps the color it had in the previous session.
	for (const [name, expected] of [
		['', 'blue'],
		['Code', 'hue-af52de'],
		['Terminal', 'red'],
		['Mail', 'hue-77dd77'],
		['A very long application name, well past the hash', 'green'],
		['Éditeur de texte', 'hue-30b0c7'],
		['abc', 'hue-ff6b00']
	])
		assert.equal(color(name), token(expected), name);
	view.run(`app_state.available_apps = ['Code']; render_app_list()`);
	assert.equal(view.rows()[0].color, token('hue-af52de'), 'the badge carries that color');
}

// A browser without grapheme segmentation still shows one initial.
{
	const context = vm.createContext({
		ThemeTokens: { color: (name) => name },
		Intl: {},
		window: {},
		document: { addEventListener() {} }
	});
	vm.runInContext(fs.readFileSync(shared('ui', 'metrics_typing', 'modal.js'), 'utf8'), context);
	const initial = (name) => {
		context.app_name = name;
		return vm.runInContext('appInitial(app_name)', context);
	};
	assert.equal(initial('élan'.normalize('NFD')), 'É'.normalize('NFC'));
	assert.equal(initial('🚀 Launcher'), '🚀', 'a symbol is not cut in two');
	assert.equal(initial(''), '');
}
{
	const view = open();
	assert.equal(view.run(`appInitial('')`), '', 'a nameless application has no initial');
}

// An application left out has a box that carries nothing but what it is.
{
	const view = open();
	view.run('app_state.selected_apps = new Set(); render_app_list()');
	const [box] = view.list.innerHTML.match(/<input [^>]*>/);
	assert.deepEqual(
		[...box.matchAll(/ ([a-z]+)(="[^"]*")?/g)].map(([, name]) => name),
		['type', 'value', 'onchange']
	);
}

console.log('test-mutation-metrics-controls-modal: all checks passed.');
