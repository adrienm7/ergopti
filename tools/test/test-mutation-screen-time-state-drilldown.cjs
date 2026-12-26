// tools/test/test-mutation-screen-time-state-drilldown.cjs

/**
 * ==============================================================================
 * MODULE: Drill-Down of an Application
 * DESCRIPTION:
 * Opens and closes the drill-down of the real apps page and states what it
 * shows, what stays reachable behind it and where the focus goes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsAppsPage } = require('./support/metrics-apps-page.cjs');

/** The page with the drill-down's own nodes and the columns it asks for. */
function fixture() {
	const page = loadMetricsAppsPage();
	const { context, elements } = page;
	const document = context.document;
	const focus = [];
	const node = (id, more = {}) => {
		const element = {
			id,
			innerHTML: '',
			textContent: '',
			isConnected: true,
			listeners: [],
			focus() {
				focus.push(id);
				document.activeElement = this;
			},
			addEventListener(name, callback) {
				this.listeners.push({ name, callback });
			},
			...more
		};
		elements.set(id, element);
		return element;
	};
	const modal = node('app_drilldown_modal', { hidden: true, tagName: 'DIV' });
	for (const id of [
		'app_modal_title',
		'app_modal_tiles',
		'app_modal_dests',
		'app_modal_layouts',
		'app_modal_records',
		'app_modal_assist',
		'app_modal_hourly',
		'app_modal_close'
	])
		node(id);
	const behind = [
		{ tagName: 'HEADER', inert: false },
		{ tagName: 'MAIN', inert: false },
		modal,
		{ tagName: 'SCRIPT', inert: false }
	];
	document.body.children.push(...behind);
	const charts = [];
	context.AnswerCharts.columns = (chart, size) => {
		charts.push(structuredClone({ chart: { ...chart, format: chart.format(1234) }, size }));
		return '<svg/>';
	};
	const show = (apps) => {
		context.apps = JSON.stringify(apps);
		vm.runInContext('window._lastAggData = { apps: JSON.parse(apps) }', context);
	};
	const text = (id) => elements.get(id).innerHTML.replace(/[\u202f\u00a0]/g, ' ');
	const open = context.window.openAppDrilldown;
	const close = context.window.closeAppDrilldown;
	return {
		context,
		document,
		modal,
		behind,
		node,
		elements,
		show,
		text,
		open,
		close,
		focus,
		charts
	};
}

const figure = (name, value, detail) =>
	`<div><dt>${name}</dt><dd><strong>${value}</strong> <small>${detail}</small></dd></div>`;
const pair = (name, count) =>
	`<li class="pair"><bdi>${name}</bdi><data value="${count}">${count}</data></li>`;
const items = (...lines) => lines.map((line) => `<li>${line}</li>`).join('');

const FULL = {
	time_ms: 600000,
	typing_time: 150000,
	chars: 1234,
	bs_total: 308.5,
	session_count: 3,
	session_longest_ms: 300000,
	session_longest_chars: 4567,
	focus_latency_sum_ms: 9000,
	focus_latency_count: 2,
	burst_max_cpm: 321,
	cascade_count: 7,
	hs_chars: 617,
	llm_chars: 123.4,
	switches: { a: 1, b: 9, c: 3, d: 4, e: 5, f: 6, g: 7, h: 8, '<i>': 2 },
	modal_layouts: { 'fr<': 4, us: 40 },
	modal_hourly: { '09': { chars: 12 }, 23: { chars: 1234 } }
};

const page = fixture();
page.show({ 'Éditeur <1>': FULL });
page.open('Éditeur <1>');
assert.equal(page.modal.hidden, false);
assert.equal(page.elements.get('app_modal_title').textContent, 'Éditeur <1>');
assert.equal(
	page.text('app_modal_tiles'),
	[
		figure('Temps', '10 min', ''),
		figure('Frappe active', '2 min', '25,0 % du temps d’écran'),
		figure('Caractères', '1 234', '123 car./min'),
		figure('Séances', '3', 'plus longue : 5 min'),
		figure('Délai avant la première touche', '5 s', 'sur 2 ouvertures'),
		figure('Retours arrière', '309', '25,0 % de retours arrière')
	].join('')
);
assert.equal(
	page.text('app_modal_dests'),
	[
		['b', 9],
		['h', 8],
		['g', 7],
		['f', 6],
		['e', 5],
		['d', 4],
		['c', 3],
		['&lt;i&gt;', 2]
	]
		.map(([name, count]) => pair(name, count))
		.join(''),
	'the eight most frequent destinations, the most frequent first'
);
assert.equal(page.text('app_modal_layouts'), pair('us', 40) + pair('fr&lt;', 4));
assert.equal(
	page.text('app_modal_records'),
	items(
		'Plus longue séance : 5 min',
		'Plus longue, en caractères: 4 567',
		'Meilleure pointe : 321 CPM',
		'Retours arrière d’affilée : 7'
	)
);
assert.equal(
	page.text('app_modal_assist'),
	items(
		'Hotstrings : 617 car. (50,0%)',
		'IA : 123 car. (10,0%)',
		'Caractères tapés au total : 1 234'
	)
);
assert.equal(page.charts.length, 1);
const { chart, size } = page.charts[0];
assert.equal(chart.label, 'Activité par heure');
assert.deepEqual(chart.head, ['Heure', 'Caractères']);
assert.equal(chart.ordered, true);
assert.equal(chart.format.replace(/\s/g, ' '), '1 234');
assert.equal(chart.points.length, 24);
assert.deepEqual(
	chart.points.map((point) => point.value),
	Array.from({ length: 24 }, (_, hour) => ({ 9: 12, 23: 1234 })[hour] ?? 0)
);
assert.equal(chart.points[9].name.replace(/\s/g, ' '), '09 h');
assert.deepEqual(size, { width: 600, height: 190 });
assert.equal(page.elements.get('app_modal_hourly').innerHTML, '<svg/>');
console.log('ok the drill-down shows the figures of one application');

const bare = fixture();
bare.show({ Vide: {} });
bare.open('Vide');
assert.equal(
	bare.text('app_modal_tiles'),
	[
		figure('Temps', '0 min', ''),
		figure('Frappe active', '0 min', ''),
		figure('Caractères', '0', ''),
		figure('Séances', '0', ''),
		figure('Délai avant la première touche', '—', ''),
		figure('Retours arrière', '0', '')
	].join('')
);
assert.equal(bare.text('app_modal_dests'), '<li>aucun passage vers une autre application</li>');
assert.equal(bare.text('app_modal_layouts'), '<li>aucun layout enregistré</li>');
assert.equal(bare.text('app_modal_records'), items('aucun record sur la période'));
assert.equal(
	bare.text('app_modal_assist'),
	items('Hotstrings : 0 car. (0,0%)', 'IA : 0 car. (0,0%)', 'Caractères tapés au total : 0')
);
console.log('ok an application with no figure says so');

// Each ratio is said only when both of its terms are there.
const tiles = (app) => {
	const one = fixture();
	one.show({ A: app });
	one.open('A');
	return one.text('app_modal_tiles');
};
assert.match(
	tiles({ time_ms: 0, typing_time: 0, chars: 5 }),
	/<strong>5<\/strong> <small><\/small>/
);
assert.match(tiles({ time_ms: 30000, chars: 0 }), /<strong>0<\/strong> <small><\/small>/);
const none = tiles({ time_ms: 30000, chars: 0, session_longest_ms: 0 });
assert.ok(none.includes(figure('Caractères', '0', '')), 'no density without a character');
assert.ok(none.includes(figure('Séances', '0', '')), 'no longest session without a session');
const unwritten = fixture();
unwritten.show({ A: { chars: 0 } });
unwritten.open('A');
assert.match(unwritten.text('app_modal_assist'), /Hotstrings : 0 car\. \(0,0%\)/);
assert.match(tiles({ time_ms: 30000, chars: 1 }), /2 car\.\/min/);
assert.match(tiles({ time_ms: 30000, typing_time: 30000 }), /100,0 % du temps/);
assert.match(tiles({ chars: 1, bs_total: 1 }), /100,0 % de retours/);
assert.match(tiles({ chars: 0, bs_total: 4 }), /<strong>4<\/strong> <small><\/small>/);
assert.match(tiles({ session_longest_ms: 1 }), /plus longue : 1 ms/);
assert.match(
	tiles({ focus_latency_sum_ms: 500, focus_latency_count: 1 }),
	/<strong>500 ms<\/strong> <small>sur 1 ouvertures<\/small>/
);
console.log('ok a ratio with a missing term is left out');

const records = (app) => {
	const one = fixture();
	one.show({ A: app });
	one.open('A');
	return one.text('app_modal_records');
};
for (const key of [
	'session_longest_ms',
	'session_longest_chars',
	'burst_max_cpm',
	'cascade_count'
]) {
	assert.doesNotMatch(records({ [key]: 1 }), /aucun record/, key);
	assert.match(records({ [key]: 0 }), /aucun record/, key);
}
const share = fixture();
share.show({ A: { chars: 1, hs_chars: 1 } });
share.open('A');
assert.match(share.text('app_modal_assist'), /Hotstrings : 1 car\. \(100,0%\)/);
console.log('ok each record is listed only when there is one');

// Opening, keyboard containment, closing.
const open = fixture();
const opener = open.node('opener');
open.document.activeElement = opener;
open.show({ A: {}, B: {} });
open.open('nobody');
assert.equal(open.modal.hidden, true, 'an unknown application opens nothing');
assert.deepEqual(open.focus, []);
open.close();
assert.equal(open.modal.hidden, true);
assert.deepEqual(open.focus, [], 'closing a closed drill-down moves nothing');
assert.deepEqual(
	open.behind.map((node) => node.inert),
	[false, false, undefined, false]
);

open.open('A');
assert.deepEqual(open.focus, ['app_modal_close']);
assert.deepEqual(
	open.behind.map((node) => node.inert),
	[true, true, undefined, false],
	'everything behind is inert, the drill-down and the scripts excepted'
);
// Redrawn while open (a new publication): the first opener is still the one.
open.open('B');
assert.equal(open.elements.get('app_modal_title').textContent, 'B');
assert.equal(open.modal.listeners.length, 1, 'the backdrop listens once');
const click = open.modal.listeners[0];
assert.equal(click.name, 'click');
click.callback({ target: open.elements.get('app_modal_title') });
assert.equal(open.modal.hidden, false, 'a click inside the card keeps it');
click.callback({ target: open.modal });
assert.equal(open.modal.hidden, true);
assert.deepEqual(
	open.behind.map((node) => node.inert),
	[false, false, undefined, false]
);
assert.deepEqual(open.focus.slice(-1), ['opener']);
assert.equal(open.focus.filter((id) => id === 'opener').length, 1);
open.close();
assert.equal(open.focus.filter((id) => id === 'opener').length, 1);
console.log('ok the drill-down holds the focus and gives it back');

for (const [label, unusable] of [
	['removed from the page', { isConnected: false }],
	['not focusable', { isConnected: true, focus: null }],
	['none', null]
]) {
	const gone = fixture();
	gone.document.activeElement = unusable && { focus: () => assert.fail(label), ...unusable };
	gone.show({ A: {} });
	gone.open('A');
	assert.doesNotThrow(() => gone.close(), label);
	assert.equal(gone.modal.hidden, true, label);
}
const unloaded = fixture();
assert.doesNotThrow(() => unloaded.open('A'), 'no figures yet');
assert.equal(unloaded.modal.hidden, true);
const absent = fixture();
absent.show({ A: {} });
absent.elements.delete('app_drilldown_modal');
absent.document.body.children.length = 0;
assert.doesNotThrow(() => absent.open('A'));
assert.doesNotThrow(() => absent.close());
assert.deepEqual(absent.charts, []);
console.log('ok a drill-down with nothing to show stays shut');

// The last script of the page starts it and declares what the hosts call.
const started = loadMetricsAppsPage();
const run = (code) => vm.runInContext(code, started.context);
run(
	'var calls = []; wireViews = () => calls.push("views"); initDashboard = () => calls.push("init")'
);
// Shared scripts listen too; the page's own start is the last one declared.
started.listeners
	.filter(({ name }) => name === 'DOMContentLoaded')
	.at(-1)
	.callback();
assert.deepEqual(run('calls.join()'), 'views,init');
started.context.window.publishMetricsAppsData(
	{},
	{},
	{},
	{ manifest_revision: 0, categories_revision: 0 }
);
assert.equal(started.context.window.publishMetricsAppsCategories({}, 1), true);
assert.equal(started.context.window.publishMetricsAppsCategories({}, 1), false);
console.log('ok the page starts once parsed and takes the publications');
