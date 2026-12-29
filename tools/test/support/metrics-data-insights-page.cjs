// tools/test/support/metrics-data-insights-page.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Insight Cards Fixture
 * DESCRIPTION:
 * Loads the real typing statistics page with a set of dictionaries or a day by
 * day manifest, then reads what an insight card and its detail table show.
 * ==============================================================================
 */

'use strict';

const { typingPage, words } = require('./metrics-data-page.cjs');

/**
 * Loads the page holding the given figures, every named application selected.
 * @param {object} [figures] data (dictionaries), days (manifest), live (today's
 *     applications), apps (selected names), start and end (period fields).
 * @returns {object} The page of the data fixture.
 */
function insightsPage({ data = {}, days = {}, live = null, apps, start = '', end = '' } = {}) {
	const page = typingPage();
	const seen = [...Object.values(days), live || {}].flatMap((day) =>
		Object.keys(day || {}).map((key) => key.replace(/^~/, ''))
	);
	Object.assign(page.state.data, data);
	page.context.metrics_manifest = days;
	page.state.today_live_data = live;
	page.state.range_data_landed = true;
	page.apps(...(apps || [...new Set(seen), 'Unknown']));
	page.period(start, end);
	return page;
}

/** The words of each element, in the order named. */
function shown(page, ...ids) {
	return ids.map((id) => page.text(id));
}

/** Whether a card shows its figures; otherwise the line in their place. */
function card(page, prefix) {
	const loading = page.element(`${prefix}_loading`);
	const details = page.element(`${prefix}_details`);
	if (details.style.display === 'flex' && loading.style.display === 'none') return 'figures';
	if (details.style.display === 'none' && loading.style.display === '') return loading.textContent;
	return `mixed: ${loading.style.display} / ${details.style.display}`;
}

/** The titles of a sortable table, each with its alignment and announced order. */
function head(page, id) {
	const cells = /<thead><tr>([\s\S]*?)<\/tr><\/thead>/.exec(page.html(id));
	if (!cells) return [];
	return [...cells[1].matchAll(/<th ([^>]*)>([\s\S]*?)<\/th>/g)].map(([, attributes, inner]) => ({
		title: words(inner.replace(/<\/?button[^>]*>/g, '')),
		align: /text-align:(\w+)/.exec(attributes)[1],
		order: /aria-sort="(\w+)"/.exec(attributes)?.[1] ?? null,
		action: /onclick="([^"]*)"/.exec(inner)[1]
	}));
}

/** The first cell of every row of a table. */
function firstCells(page, id) {
	return page.rows(id).map((row) => row[0]);
}

/** The interface text of a typing key. */
function label(page, key) {
	return page.context._t(['ui_typing', key].join('.'));
}

module.exports = { insightsPage, shown, card, head, firstCells, label, words };
