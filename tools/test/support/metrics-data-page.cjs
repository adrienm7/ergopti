// tools/test/support/metrics-data-page.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Data Page Fixture
 * DESCRIPTION:
 * Loads the real typing statistics page with a fixed day and owned timers, then
 * reads what its cards, tables and requests show.
 * ==============================================================================
 */

'use strict';

const vm = require('node:vm');
const { loadMetricsTypingPage } = require('./metrics-apps-page.cjs');

// The day every test reads as « today ».
const TODAY = '2026-09-07';

/** Removes the markup of a piece of the page, keeping its words. */
function words(html) {
	return String(html)
		.replace(/<button[\s\S]*?<\/button>/g, ' ')
		.replace(/<svg[\s\S]*?<\/svg>/g, ' ')
		.replace(/<[^>]*>/g, ' ')
		.replace(/[\s\u00A0\u202F]+/g, ' ')
		.trim();
}

/** The rows of the body of a table, each as the words of its cells. */
function rows(html) {
	const body = /<tbody>([\s\S]*?)<\/tbody>/.exec(String(html));
	if (!body) return [];
	return [...body[1].matchAll(/<tr[^>]*>([\s\S]*?)<\/tr>/g)].map((row) =>
		[...row[1].matchAll(/<td[^>]*>([\s\S]*?)<\/td>/g)].map((cell) => words(cell[1]))
	);
}

/** One n-gram entry as the hosts send it. */
function item(count, extra = {}) {
	return { c: count, t: count * 100, e: 0, hs: 0, llm: 0, o: 0, ...extra };
}

/**
 * Loads the page as one host runs it.
 * @param {string} [host] macos, linux or windows.
 * @returns {object} The page's context and readers of what it shows.
 */
function typingPage(host = 'macos') {
	const page = loadMetricsTypingPage(host);
	const context = page.context;
	const timers = new Map();
	let nextTimer = 0;
	context.setTimeout = (callback, delay) => {
		timers.set(++nextTimer, { callback, delay: delay || 0 });
		return nextTimer;
	};
	context.clearTimeout = (id) => timers.delete(id);
	context.requestAnimationFrame = (callback) => context.setTimeout(callback, 0);
	context.get_local_date_string = () => TODAY;
	const element = (id) => page.elements.get(id);
	let revision = 0;
	const api = {
		page,
		context,
		timers,
		element,
		state: vm.runInContext('app_state', context),
		run: (code) => vm.runInContext(code, context),
		html: (id) => element(id)?.innerHTML ?? '',
		text: (id) => words(element(id)?.innerHTML ?? ''),
		rows: (id) => rows(element(id)?.innerHTML ?? ''),
		/** Runs the timers due within a delay, those they arm included. */
		advance(delay = 100) {
			for (let pass = 0; pass < 10; pass++) {
				const due = [...timers].filter(([, timer]) => timer.delay <= delay);
				if (!due.length) return;
				for (const [id, timer] of due) if (timers.delete(id)) timer.callback();
			}
		},
		/** Publishes a manifest and its first n-gram reply, as the macOS host does. */
		publish(manifest, range = {}, assets = {}) {
			revision++;
			return context.publishTypingMetricsData(
				{
					manifest,
					initial_data: { historical: {}, today: {}, ...range },
					app_icons: {},
					kc_layout: {},
					...assets
				},
				{ manifest_revision: revision, assets_revision: revision }
			);
		},
		/** Answers the request the page is waiting for. */
		reply(range) {
			return context.receive_range_data(range, api.state.active_range_request_id);
		},
		/** The request the macOS host would poll, once the dispatch delay passed. */
		polled() {
			api.advance();
			return context._lua_request === null ? null : JSON.parse(context._lua_request);
		},
		/** Sets the period fields. */
		period(start, end) {
			element('date_start').value = start;
			element('date_end').value = end;
		},
		/** Selects only the named applications. */
		apps(...names) {
			api.state.selected_apps = new Set(names);
			api.state.app_selection_mode = names.length ? 'subset' : 'none';
		},
		/** Turns one of the source or case buttons on or off. */
		toggle(id, on) {
			element(id).classList[on ? 'add' : 'remove']('active');
		},
		/** Recomputes the cards and tables from the data already accepted. */
		filter() {
			context.compute_manifest_metrics();
			context.apply_local_filters();
		}
	};
	return api;
}

/** The test runner of one check file: every case runs, and the exit code tells a failure. */
function runner() {
	let passed = 0;
	let failed = 0;
	return {
		test(name, callback) {
			try {
				callback();
				passed++;
				console.log(`ok ${name}`);
			} catch (error) {
				failed++;
				console.error(`FAIL ${name}: ${error.message}`);
			}
		},
		report(title) {
			console.log(`${title}: ${passed} passed, ${failed} failed`);
			process.exitCode = failed ? 1 : 0;
		}
	};
}

/** The column headers of a table: its sort mark, alignment, title and click code. */
function heads(page, id) {
	return [...page.html(id).matchAll(/<th ([^>]*)>([\s\S]*?)<\/th>/g)].map((match) => ({
		sort: /aria-sort="(\w+)"/.exec(match[1])?.[1],
		align: /text-align:(\w+)/.exec(match[1])[1],
		title: words(match[2].replace(/<\/?button[^>]*>/g, '')),
		click: /onclick="([^"]+)"/.exec(match[2])[1]
	}));
}

module.exports = { TODAY, typingPage, words, rows, item, runner, heads };
