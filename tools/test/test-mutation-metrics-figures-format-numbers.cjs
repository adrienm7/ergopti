// tools/test/test-mutation-metrics-figures-format-numbers.cjs

/**
 * ==============================================================================
 * MODULE: Typing Dashboard Numbers, Dates And Trend Arrows
 * DESCRIPTION:
 * The real typing page writes a number in full below a million and compact from
 * it on, with the exact value on hover; a chart's title names its day, and the
 * trend arrow points up, down or across as the series goes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

const { context } = loadMetricsTypingPage();
const run = (code) => vm.runInContext(code, context);
const plain = (text) => String(text).replace(/[\u00A0\u202F]/g, ' ');

run(`Date = class extends Date {
	constructor(...parts) { super(...(parts.length ? parts : [2026, 0, 5, 23, 30])); }
}`);
assert.equal(context.get_local_date_string(), '2026-01-05');
assert.equal(context.format_date_iso(new Date(2026, 9, 25)), '2026-10-25');
assert.equal(context.escape_html('<a>'), '&lt;a&gt;');

const parts = (value) => {
	const { text, abbreviated } = context.format_number_parts(value);
	return [plain(text), abbreviated];
};
assert.deepEqual(parts(999_999), ['999 999', false]);
assert.deepEqual(parts(1_000_000), ['1 M', true]);
assert.deepEqual(parts(-1_000_000), ['-1 M', true]);
assert.deepEqual(parts(1_250_000), ['1,3 M', true]);
assert.deepEqual(parts(0.123456789), ['0,123456789', false], 'every digit below a million');

const text = (value) => plain(context.format_number_plain(value));
assert.equal(text(1e-21), '0', 'twenty decimals are the most a number is written with');
assert.equal(text(null), '0');
assert.equal(text(undefined), '0');
assert.equal(text('abc'), '0');
assert.equal(text('1234.5'), '1 234,5');
assert.equal(text(0), '0');

const tooltip = (shown, exact, value) =>
	`<data class="num-tooltip" value="${value}" title="${exact}">${shown}</data>`;
const html = (value) => plain(context.format_number(value));
for (const missing of [null, undefined, 'abc', Number.NaN]) assert.equal(html(missing), '0');
assert.equal(html(999), '999');
assert.equal(html('12'), '12');
assert.equal(html(1000), tooltip('1 000', '1 000', 1000));
assert.equal(html(-1000), tooltip('-1 000', '-1 000', -1000));
assert.equal(html('2500000'), tooltip('2,5 M', '2 500 000', 2500000));
assert.equal(
	plain(context.wrap_exact_tooltip('1,2 M', '1200000.5')),
	tooltip('1,2 M', '1 200 000,5', 1200000.5)
);

// A chart's title names the recorded day of its timestamp.
const title = (ms) => run('tooltipTitleCallback')([{ parsed: { x: ms } }]);
for (let day = 0; day < 7; day++) {
	const name = context._t(`ui_typing.day_${day}`);
	assert.equal(title(Date.UTC(2026, 2, 1 + day, 12)), `${name} 0${1 + day}/03/2026`);
}
assert.equal(title(Date.UTC(2026, 10, 30)), `${context._t('ui_typing.day_1')} 30/11/2026`);

/** The arrow of a series: its direction, its name and the lines drawn. */
const arrow = (points) => {
	const svg = context.get_trend_svg(points);
	const [, direction, name] = /^<svg class="trend-svg (\w+)" role="img" aria-label="([^"]*)"/.exec(
		svg
	);
	assert.equal(name, context._t(`ui_typing.trend_${direction}`));
	const shape = [...svg.matchAll(/(?:x1|y1|x2|y2)="(\d+)"|points="([^"]+)"/g)]
		.map((match) => match[1] ?? match[2])
		.join('|');
	const drawn = {
		stable: '5|12|19|12|12 5 19 12 12 19',
		up: '7|17|17|7|7 7 17 7 17 17',
		down: '7|7|17|17|17 7 17 17 7 17'
	};
	assert.equal(shape, drawn[direction]);
	return direction;
};
assert.equal(arrow(null), 'stable');
assert.equal(arrow([]), 'stable');
assert.equal(arrow([5]), 'stable');
assert.equal(arrow([5, 5, 5]), 'stable');
assert.equal(arrow([1, 2]), 'up');
assert.equal(arrow([2, 1]), 'down');
// A slope of one hundredth of the peak is still flat.
assert.equal(arrow([99, 100]), 'stable');
assert.equal(arrow([100, 99]), 'stable');
assert.equal(arrow([98, 100]), 'up');
assert.equal(arrow([100, 98]), 'down');
// The slope is the fitted one, over every point.
assert.equal(arrow([10, 0, 0, 11]), 'up');
assert.equal(arrow([11, 0, 0, 10]), 'down');
assert.equal(arrow([0, 9, 9, 0]), 'stable');
assert.equal(arrow([50, 0, 60, 0, 52]), 'stable');
assert.equal(arrow([100, 101.5, 103, 104.5]), 'up');
assert.equal(arrow([100, 100.9, 101.8, 102.7]), 'stable');

console.log('PASS numbers, dates and trend arrows of the typing dashboard');
