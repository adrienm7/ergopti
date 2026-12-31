// tools/test/outside_lots/support/screen_time_cards.cjs

/**
 * ==============================================================================
 * MODULE: Screen Time Cards
 * DESCRIPTION:
 * Draws the cards of the screen time page on data of the case, and reads what was
 * drawn.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, screenTimePage } = require('./statistics_page.cjs');
const { plain } = require('./page_scripts.cjs');

const HOUR = 3600000;

const MINUTE = 60000;

/** The page with these places; the charts asked for are kept, by the place they went to. */
function open(...ids) {
	const page = screenTimePage(ids);
	const charts = [];
	const keep = (kind) => (chart, size) =>
		`<chart ${charts.push({ kind, chart, size: plain(size ?? null) })}>`;
	for (const kind of ['columns', 'donut']) page.context.AnswerCharts[kind] = keep(kind);
	for (const kind of ['stacked', 'pairs', 'spans']) page.context.CardCharts[kind] = keep(kind);
	return {
		...page,
		/** The chart written in a place, its values as they are read. */
		chart(id) {
			const found = /<chart (\d+)>/.exec(page.elements.get(id).innerHTML);
			assert.ok(found, `${id} holds ${page.html(id)}`);
			const { kind, chart, size } = charts[found[1] - 1];
			const { format, axis, share, label, head, valuesLabel, points, ...more } = chart;
			assert.equal(read(valuesLabel), 'common.chart_values');
			return {
				kind,
				size,
				label: read(label),
				head: plain(head).map(read),
				points: plain(points).map(({ name, value, values }) => [read(name), values ?? value]),
				format: (value) => read(format(value)),
				...(axis && { axis: (value) => read(axis(value)) }),
				...(share && { share: (value) => read(share(value)) }),
				...plain(more)
			};
		},
		/** The cells of a table, row by row, then the ones aligned as figures. */
		table(id) {
			const html = page.html(id);
			const rows = [...html.matchAll(/<tr>(.*?)<\/tr>/gs)].map(([, row]) =>
				[...row.matchAll(/<td([^>]*)>(.*?)<\/td>/gs)].map(([, attributes, text]) => [
					text,
					attributes === ' class="num"'
				])
			);
			return {
				rows: rows.map((cells) => cells.map(([text]) => text)),
				figures: (rows[0] ?? []).map(([, figure]) => figure)
			};
		}
	};
}

const empty = (key) => `<p class="chart-empty">${key}</p>`;

const rich = (values, apps = {}) => ({ apps, timeline: {}, rich: values });

module.exports = { HOUR, MINUTE, empty, open, rich };
