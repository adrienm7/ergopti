// tools/test/ui-pages/support/metrics_apps_drawn_page.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Drawings Harness
 * DESCRIPTION:
 * The screen-time page with its charts and its maps kept as they are given, its
 * markup read as marks and as cells, and the applications of its cards.
 * ==============================================================================
 */

'use strict';

const vm = require('node:vm');
const { loadMetricsAppsPage } = require('../../support/metrics-apps-page.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));
const spaced = (text) => text.replace(/[\u00a0\u202f]/g, ' ');
const upTo = (count) => Array.from({ length: count }, (_, at) => at);
const MINUTE = 60000;
const HOUR = 60 * MINUTE;
// Joined: a prefix written whole would read as a use of every text under it.
const U = ['ui_apps', ''].join('.');
/** The texts that take values; every other key reads as itself. */
const TEXTS = {
	[`${U}boxplot_tip`]: '{n} / {q1} / {med} / {q3}',
	[`${U}boxplot_scale`]: '0 to {max}',
	[`${U}value_cpm`]: '{n} a minute',
	[`${U}row_tooltip`]: 'see {name}',
	[`${U}cmp_window`]: '{cur} after {prev}'
};

/** The page with the places asked for, its charts and its maps kept as they are given. */
function open(...ids) {
	const { context, elements } = loadMetricsAppsPage();
	for (const id of ids) elements.set(id, context.document.createElement('div'));
	context._t = (key) => TEXTS[key] ?? key;
	const map = { labels: [], cells: [] };
	const { map_label, map_cell } = context;
	context.map_label = (...given) => (map.labels.push(given), map_label(...given));
	context.map_cell = (...given) => (map.cells.push(given), map_cell(...given));
	context.write_map = (_, words, drawing) => Object.assign(map, { words, drawing });
	context.show_latest_weeks = () => {};
	context.document.querySelector = () => null;
	const html = (id) => spaced(elements.get(id).innerHTML);
	/** The marks of a drawing: each tag with its attributes. */
	const marks = (markup, tag) =>
		[...markup.matchAll(new RegExp(`<${tag} ([^>]*?)/?>`, 'g'))].map(([, attributes]) =>
			Object.fromEntries(
				[...attributes.matchAll(/([\w-]+)="([^"]*)"/g)].map(([, name, value]) => [name, value])
			)
		);
	/** The cells of a table, a figure told from a text. */
	const table = (id) =>
		[...html(id).matchAll(/<tr>(.*?)<\/tr>/gs)].map(([, row]) =>
			[...row.matchAll(/<td([^>]*)>(.*?)<\/td>/gs)].map(([, kind, cell]) =>
				kind === ' class="num"' ? { num: cell } : cell
			)
		);
	const evaluate = (code) => vm.runInContext(code, context);
	return { context, elements, map, html, marks, table, evaluate };
}
const num = (figure) => ({ num: figure });
/** A chart without what writes its values. */
const settings = ({ points, format, axis, share, valuesLabel, ...chart }) => plain(chart);
const pairs = ({ points }) => plain(points).map(({ name, value }) => [spaced(name), value]);

/** An application as the cards are given it. */
const appOf = (more = {}) => ({
	name: 'Mail',
	category: 'Work',
	score: 2,
	timeMs: HOUR,
	chars: 10,
	typingShare: 5,
	density: 1234,
	sessions: 3,
	latencyMs: 100,
	hotstringShare: 1,
	fingerStreak: 4,
	holdMs: 80,
	destinations: [
		['Web', 2],
		['Chat', 1]
	],
	...more
});

module.exports = { HOUR, MINUTE, U, appOf, num, open, pairs, plain, settings, spaced, upTo };
