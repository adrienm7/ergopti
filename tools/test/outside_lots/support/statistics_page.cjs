// tools/test/outside_lots/support/statistics_page.cjs

/**
 * ==============================================================================
 * MODULE: Statistics Pages With Plain Words
 * DESCRIPTION:
 * The real screen-time and typing windows, their catalogue replaced by one that
 * shows which sentence was asked and which values it received:
 * « ui.key duration=2 h ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const {
	loadMetricsAppsPage,
	loadMetricsTypingPage
} = require('../../support/metrics-apps-page.cjs');

/** What draws and says the page, which its HTML names: a check is found by the scripts it names. */
const SCREEN_TIME = ['charts.js', 'answers.js'];
const TYPING = ['charts.js', 'answers/answers.js'];
const VALUES = ['app', 'other', 'share', 'duration', 'hour', 'next', 'type', 'name', 'day', 'n'];
const MORE = [
	'value',
	'before',
	'after',
	'count',
	'finger',
	'pair',
	'signal',
	'since',
	'table',
	'med',
	'q1',
	'q3',
	'max',
	'cur',
	'prev'
];
const NAMES = [...VALUES, ...MORE];
const UNFILLED = new RegExp(` (?:${NAMES.join('|')})=\\{\\w+\\}`, 'g');

/** What a sentence reads, its unbreakable spaces as spaces and what nobody filled left out. */
const read = (text) =>
	String(text)
		.replace(UNFILLED, '')
		.replace(/[\u00a0\u202f]/g, ' ');

/** A loaded page with these places, empty, and its words made plain. */
function plainPage(page, drawnBy, ids) {
	const { context, elements, posts, scripts } = page;
	for (const script of drawnBy) assert.ok(scripts.includes(script), `the page loads ${script}`);
	const words = NAMES.map((name) => ` ${name}={${name}}`).join('');
	context._i18n_strings = new Proxy({}, { get: (_, key) => `${String(key)}${words}` });
	for (const id of ids) elements.set(id, context.document.createElement('div'));
	return {
		context,
		elements,
		posts,
		read,
		/** The markup written in a place. */
		html: (id) => read(elements.get(id).innerHTML),
		/** Gives values to variables the page declares for itself. */
		set(values) {
			context.__given = values;
			for (const name of Object.keys(values)) vm.runInContext(`${name} = __given.${name}`, context);
		}
	};
}

/**
 * The screen-time window.
 * @param {string[]} [ids] The places it finds, empty.
 * @returns {{context: object, elements: Map, posts: object[], read: Function, html: Function, set: Function}}
 */
const screenTimePage = (ids = []) => plainPage(loadMetricsAppsPage(), SCREEN_TIME, ids);

/** The typing window, the same way. */
const typingPage = (ids = []) => plainPage(loadMetricsTypingPage(), TYPING, ids);

module.exports = { read, screenTimePage, typingPage };
