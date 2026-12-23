// _shared/ui/card_charts.js

// ==============================================================================
// MODULE: Card Charts
// DESCRIPTION:
// The charts a card draws that an answer block never needs: columns made of
// parts, columns that span from one value to another, and two measures of the
// same names side by side. Same rules as answer_charts.js: no library, no colour
// of its own, axes that start at zero, every value in the table one click away.
//
// Classic script, WebView2 87 and macOS 11. Needs answer_charts.js.
// ==============================================================================

var CardCharts = (function () {
	'use strict';

	// The tints that tell the parts of a column apart (answer_page.css), the last
	// one kept for « the rest »: more could not be told apart in one hue.
	var MAX_PARTS = 5;
	var PART_GAP = 1;
	var ROW = 44;
	var BAR = 13;

	var D = AnswerDrawing;

	/** The place of each column, and the names under the axis. */
	function layout(chart, size, ticks) {
		var left = D.roomFor(ticks.map(chart.axis), 1) + D.AXIS_GAP * 2;
		var step = (size.width - left) / chart.points.length;
		var names = AnswerCharts.thinned(chart.points, left, step, size.width, 1);
		var bottom = size.height - AnswerCharts.PLOT_BOTTOM;
		var middle = function (i) {
			return left + step * (i + 0.5);
		};
		var written = names
			.map(function (name, i) {
				if (!name.length) return '';
				var at = Math.min(middle(i), size.width - D.roomFor(name, 1) / 2);
				return D.text(at, size.height - 6, name[0], { anchor: 'middle' });
			})
			.join('');
		return {
			left: left,
			middle: middle,
			wide: Math.min(AnswerCharts.COLUMN_WIDEST, step * AnswerCharts.COLUMN_SHARE),
			names: written,
			/** The height of a share of the plot. */
			y: function (share) {
				return AnswerCharts.PLOT_TOP + (1 - share) * (bottom - AnswerCharts.PLOT_TOP);
			}
		};
	}

	/** Marks that show their values on hover give them to the keyboard too. */
	function requireId(chart) {
		if (!/^[a-z][a-z0-9_]*$/.test(chart.id || ''))
			throw new Error('card_charts.js: invalid id ' + chart.id);
	}

	function segment(tint, middle, wide, top, height, words) {
		return (
			'<rect class="' +
			tint +
			'" x="' +
			D.fixed(middle - wide / 2) +
			'" y="' +
			D.fixed(top) +
			'" width="' +
			D.fixed(wide) +
			'" height="' +
			D.fixed(height) +
			'"><title>' +
			escapeHtml(words) +
			'</title></rect>'
		);
	}

	/** The parts of a chart by name, each beside its tint. */
	function legend(parts, tints) {
		return (
			'<ul class="chart-parts">' +
			parts
				.map(function (name, i) {
					return '<li class="' + tints[i] + '">' + escapeHtml(name) + '</li>';
				})
				.join('') +
			'</ul>'
		);
	}

	/**
	 * Columns made of parts, over days or hours.
	 * @param {object} chart - `id`: the id its values take, unique on the page; `label`, `valuesLabel`, `format`, `axis` as
	 *     AnswerCharts.columns(); `head`: the name of the first column then the
	 *     parts; `points`: {name, values}[], a value per part.
	 * @param {{width: number, height: number}} size
	 * @returns {string} Markup.
	 */
	function stacked(chart, size) {
		requireId(chart);
		var parts = chart.head.slice(1);
		if (!parts.length || parts.length > MAX_PARTS)
			throw new Error('card_charts.js: a column holds 1 to ' + MAX_PARTS + ' parts');
		var totals = chart.points.map(function (point) {
			D.requireNumbers(point.values);
			return point.values.reduce(function (sum, value) {
				return sum + value;
			}, 0);
		});
		var top = AnswerCharts.roundUp(Math.max.apply(null, totals));
		var ticks = [0, top / 2, top];
		var place = layout(chart, size, ticks);
		var y = function (value) {
			return place.y(value / top);
		};
		var tints = parts.map(function (_, i) {
			return 'tint-' + (i + 1);
		});
		var marks = D.grid(ticks, y, place.left, size.width, chart.axis);
		chart.points.forEach(function (point, i) {
			var under = 0;
			point.values.forEach(function (value, part) {
				if (!(value > 0)) return;
				var high = y(under) - y(under + value);
				marks += segment(
					tints[part],
					place.middle(i),
					place.wide,
					y(under + value),
					Math.max(high - PART_GAP, high / 2),
					parts[part] + ' · ' + chart.format(value) + ' (' + point.name + ')'
				);
				under += value;
			});
		});
		return (
			legend(parts, tints) +
			D.figure('columns', chart, size.width, size.height, marks + place.names)
		);
	}

	/**
	 * Columns that run from one value to another: the hours of a day.
	 * @param {object} chart - As stacked(), each point's `values` being its two
	 *     ends; `bounds`: [number, number]; `ticks`: number[].
	 * @param {{width: number, height: number}} size
	 * @returns {string} Markup.
	 */
	function spans(chart, size) {
		requireId(chart);
		var low = chart.bounds[0];
		var place = layout(chart, size, chart.ticks);
		var y = function (value) {
			return place.y((value - low) / (chart.bounds[1] - low));
		};
		var marks = D.grid(chart.ticks, y, place.left, size.width, chart.axis);
		chart.points.forEach(function (point, i) {
			D.requireNumbers(point.values);
			var top = y(point.values[1]);
			marks += segment(
				'tint-1',
				place.middle(i),
				place.wide,
				top,
				Math.max(2, y(point.values[0]) - top),
				point.name + ' : ' + point.values.map(chart.format).join(' → ')
			);
		});
		return D.figure('columns', chart, size.width, size.height, marks + place.names);
	}

	/**
	 * Two measures of the same names, one bar under the other, on one scale.
	 * @param {object} chart - As stacked(), two values per point.
	 * @param {{width: number}} size
	 * @returns {string} Markup.
	 */
	function pairs(chart, size) {
		var tints = ['tint-1', 'tint-3'];
		var all = [];
		chart.points.forEach(function (point) {
			all = all.concat(point.values);
		});
		D.requireNumbers(all);
		var top = Math.max.apply(null, all) || 1;
		var right = size.width - D.roomFor(all.map(chart.format), 1) - D.AXIS_GAP;
		var marks = '';
		chart.points.forEach(function (point, i) {
			var y = i * (ROW + BAR);
			marks += D.text(0, y + 14, point.name);
			point.values.forEach(function (value, part) {
				var at = y + 20 + part * (BAR + 4);
				marks +=
					'<rect class="' +
					tints[part] +
					'" x="0" y="' +
					at +
					'" width="' +
					D.fixed((value / top) * right) +
					'" height="' +
					BAR +
					'" rx="3"/>' +
					D.text(size.width, at + BAR - 1, chart.format(value), { anchor: 'end' });
			});
		});
		return (
			legend(chart.head.slice(1), tints) +
			D.figure('rows', chart, size.width, chart.points.length * (ROW + BAR), marks)
		);
	}

	return { stacked: stacked, spans: spans, pairs: pairs, MAX_PARTS: MAX_PARTS };
})();
