// _shared/ui/answer_charts.js

// ==============================================================================
// MODULE: Answer Charts
// DESCRIPTION:
// Draws the chart of an answer block: the coloured block that opens each tab of
// the dashboards and of the analyser with a sentence, a figure and a picture.
// Each function takes plain numbers and returns markup, so a page writes it in
// one go and nothing is measured twice.
//
// FEATURES & RATIONALE:
// 1. No library and no colour of its own: every mark wears the hue of the
//    subject class around it (answer_page.css), in both appearances.
// 2. Honest axes: columns start at zero; a line keeps its own bounds and writes
//    them. A donut is for the parts of a whole, six at most, each named beside
//    its slice.
// 3. A caption names every drawing, and the same values follow as a table one
//    click away, for the keyboard and for a screen reader.
// 4. Drawn for the width it is given: the names that do not fit are left out of
//    the picture, never out of the table.
//
// Classic script, WebView2 87 and macOS 11. Needs dom_utils.js.
// ==============================================================================

var AnswerCharts = (function () {
	'use strict';

	var MAX_SLICES = 6;
	// Geometry in the drawing's own units, one unit per CSS pixel at 100 %.
	var PLOT_TOP = 20;
	var PLOT_BOTTOM = 26;
	var AXIS_GAP = 8;
	var LETTER = 7.5;
	var COLUMN_SHARE = 0.62;
	var COLUMN_WIDEST = 40;
	var COLUMN_RADIUS = 4;
	var DONUT_SIZE = 240;
	var DONUT_OUTER = 76;
	var DONUT_INNER = 47;
	var DONUT_LABEL = 90;
	var DONUT_GAP = 0.014;
	// Below this share a slice has no room for its label beside it.
	var DONUT_LABEL_SHARE = 0.035;
	var NICE_STEPS = [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10];

	/** The smallest round number at or above a value. */
	function roundUp(value) {
		if (!(value > 0)) return 1;
		var power = Math.pow(10, Math.floor(Math.log10(value)));
		for (var i = 0; i < NICE_STEPS.length; i++)
			if (NICE_STEPS[i] * power >= value * (1 - 1e-9)) return NICE_STEPS[i] * power;
		throw new Error('answer_charts.js: no round number above ' + value);
	}

	function fixed(value) {
		return String(Math.round(value * 10) / 10);
	}

	function requireNumbers(values) {
		if (!values.length || !values.every(Number.isFinite))
			throw new Error('answer_charts.js: a chart needs finite numbers');
	}

	/** One text of a drawing. */
	function text(x, y, words, options) {
		var o = options || {};
		return (
			'<text x="' +
			fixed(x) +
			'" y="' +
			fixed(y) +
			'"' +
			(o.anchor ? ' text-anchor="' + o.anchor + '"' : '') +
			(o.strong ? ' class="strong"' : '') +
			'>' +
			escapeHtml(words) +
			'</text>'
		);
	}

	/** The figure around a drawing: its picture, then its values as a table. */
	function figure(kind, chart, width, height, marks) {
		if (!chart.label || !chart.head || !chart.valuesLabel)
			throw new Error(
				'answer_charts.js: a chart needs its label, its table head and its values label'
			);
		var rows = chart.points
			.map(function (point) {
				return (
					'<tr><th scope="row">' +
					escapeHtml(point.name) +
					'</th><td>' +
					escapeHtml(chart.format(point.value)) +
					'</td></tr>'
				);
			})
			.join('');
		return (
			'<figure class="answer-chart is-' +
			kind +
			'"><svg role="img" aria-label="' +
			escapeHtml(chart.label) +
			'" viewBox="0 0 ' +
			fixed(width) +
			' ' +
			fixed(height) +
			'">' +
			marks +
			'</svg><details><summary>' +
			escapeHtml(chart.valuesLabel) +
			'</summary><table><thead><tr><th scope="col">' +
			escapeHtml(chart.head[0]) +
			'</th><th scope="col">' +
			escapeHtml(chart.head[1]) +
			'</th></tr></thead><tbody>' +
			rows +
			'</tbody></table></details></figure>'
		);
	}

	/** The horizontal lines of a plot and the value of each, written at the start. */
	function grid(ticks, y, left, right, format) {
		return ticks
			.map(function (tick) {
				return (
					'<line x1="' +
					fixed(left) +
					'" x2="' +
					fixed(right) +
					'" y1="' +
					fixed(y(tick)) +
					'" y2="' +
					fixed(y(tick)) +
					'"/>' +
					text(left - AXIS_GAP, y(tick) + 5, format(tick), { anchor: 'end' })
				);
			})
			.join('');
	}

	/** The room the longest of some words takes, letters as wide as the block writes them. */
	function roomFor(words, scale) {
		return (
			Math.max.apply(
				null,
				words.map(function (word) {
					return String(word).length;
				})
			) *
			LETTER *
			scale
		);
	}

	/**
	 * Columns over time or over categories.
	 * @param {object} chart
	 * @param {{name: string, value: number}[]} chart.points
	 * @param {string} chart.label - What the drawing shows, in a sentence.
	 * @param {[string, string]} chart.head - The two column names of its table.
	 * @param {string} chart.valuesLabel - The words that open the table.
	 * @param {function(number): string} chart.format - Writes one value.
	 * @param {function(number): string} [chart.axis] - Writes one value of the axis.
	 * @param {{name: string, values: number[]}} [chart.target] - A mark over each column.
	 * @param {boolean} [chart.every] - Whether each column carries its value.
	 * @param {{width: number, height: number, letters?: number}} size
	 * @returns {string} Markup.
	 */
	function columns(chart, size) {
		var values = chart.points.map(function (point) {
			return point.value;
		});
		var targets = chart.target ? chart.target.values : [];
		requireNumbers(values.concat(targets));
		var scale = size.letters || 1;
		var axis = chart.axis || chart.format;
		var top = roundUp(Math.max.apply(null, values.concat(targets)));
		var ticks = [0, top / 2, top];
		var left = roomFor(ticks.map(axis), scale) + AXIS_GAP * 2;
		var step = (size.width - left) / values.length;
		var y = function (value) {
			return PLOT_TOP + (1 - value / top) * (size.height - PLOT_TOP - PLOT_BOTTOM);
		};
		var names = chart.points.map(function (point) {
			return point.name;
		});
		var skip = Math.max(1, Math.ceil((roomFor(names, scale) + AXIS_GAP) / step));
		var highest = values.indexOf(Math.max.apply(null, values));
		var wide = Math.min(COLUMN_WIDEST, step * COLUMN_SHARE);
		var marks = grid(ticks, y, left, size.width, axis);
		values.forEach(function (value, i) {
			var middle = left + step * (i + 0.5);
			if (value > 0) {
				var radius = Math.min(COLUMN_RADIUS, wide / 2, y(0) - y(value));
				marks +=
					'<path class="mark" d="M' +
					fixed(middle - wide / 2) +
					' ' +
					fixed(y(0)) +
					'V' +
					fixed(y(value) + radius) +
					'q0-' +
					fixed(radius) +
					' ' +
					fixed(radius) +
					'-' +
					fixed(radius) +
					'h' +
					fixed(wide - radius * 2) +
					'q' +
					fixed(radius) +
					' 0 ' +
					fixed(radius) +
					' ' +
					fixed(radius) +
					'V' +
					fixed(y(0)) +
					'Z"/>';
			}
			if (chart.target)
				marks +=
					'<line class="target" x1="' +
					fixed(middle - step * 0.4) +
					'" x2="' +
					fixed(middle + step * 0.4) +
					'" y1="' +
					fixed(y(targets[i])) +
					'" y2="' +
					fixed(y(targets[i])) +
					'"/>';
			var written = chart.format(value);
			if (i === highest || (chart.every && step > roomFor([written], scale)))
				// Above the column and above its target, so that neither crosses the figure.
				marks += text(middle, y(Math.max(value, targets[i] || 0)) - 6, written, {
					anchor: 'middle',
					strong: true
				});
			if (i % skip === 0 && middle + roomFor([names[i]], scale) / 2 <= size.width + LETTER)
				marks += text(middle, size.height - 6, names[i], { anchor: 'middle' });
		});
		return figure('columns', chart, size.width, size.height, marks);
	}

	/**
	 * A line over time, with the days as dots behind it.
	 * @param {object} chart - As columns(); `points` in time order, and
	 *     `chart.smooth`: number[], the drawn line; `chart.marks`: {index, name}[],
	 *     the names under the axis; `chart.bounds`: [number, number].
	 * @param {{width: number, height: number, letters?: number}} size
	 * @returns {string} Markup.
	 */
	function line(chart, size) {
		var values = chart.points.map(function (point) {
			return point.value;
		});
		requireNumbers(values.concat(chart.smooth, chart.bounds));
		if (chart.smooth.length !== values.length)
			throw new Error('answer_charts.js: the line and its days differ in length');
		var scale = size.letters || 1;
		var axis = chart.axis || chart.format;
		var low = chart.bounds[0];
		var high = chart.bounds[1];
		if (!(high > low)) throw new Error('answer_charts.js: a line needs two different bounds');
		var ticks = [low, (low + high) / 2, high];
		var last = chart.smooth[chart.smooth.length - 1];
		var ending = chart.format(last);
		var left = roomFor(ticks.map(axis), scale) + AXIS_GAP * 2;
		var right = size.width - roomFor([ending], scale) - AXIS_GAP * 2;
		var x = function (index) {
			return values.length === 1 ? right : left + (index / (values.length - 1)) * (right - left);
		};
		var y = function (value) {
			return PLOT_TOP + (1 - (value - low) / (high - low)) * (size.height - PLOT_TOP - PLOT_BOTTOM);
		};
		var marks = grid(ticks, y, left, right, axis);
		marks += values
			.map(function (value, i) {
				return '<circle class="day" cx="' + fixed(x(i)) + '" cy="' + fixed(y(value)) + '" r="2"/>';
			})
			.join('');
		marks +=
			'<path class="trend" d="M' +
			chart.smooth
				.map(function (value, i) {
					return fixed(x(i)) + ' ' + fixed(y(value));
				})
				.join('L') +
			'"/><circle class="mark" cx="' +
			fixed(right) +
			'" cy="' +
			fixed(y(last)) +
			'" r="4.5"/>';
		marks += text(right + AXIS_GAP + 2, y(last) + 5, ending, { strong: true });
		var free = 0;
		chart.marks.forEach(function (mark) {
			var at = x(mark.index);
			if (at < free || at + roomFor([mark.name], scale) > size.width) return;
			marks += text(at, size.height - 6, mark.name);
			free = at + roomFor([mark.name], scale) + AXIS_GAP;
		});
		return figure('line', chart, size.width, size.height, marks);
	}

	/**
	 * The parts of a whole, each named beside its slice.
	 * @param {object} chart - As columns(); the points are the parts, largest
	 *     first, at most six: the caller gathers the rest in the last one.
	 * @returns {string} Markup.
	 */
	function donut(chart) {
		var values = chart.points.map(function (point) {
			return point.value;
		});
		requireNumbers(values);
		if (values.length > MAX_SLICES)
			throw new Error('answer_charts.js: a donut holds ' + MAX_SLICES + ' parts at most');
		var total = values.reduce(function (sum, value) {
			return sum + value;
		}, 0);
		if (!(total > 0) || Math.min.apply(null, values) < 0)
			throw new Error('answer_charts.js: a donut needs the parts of a positive whole');
		var centre = DONUT_SIZE / 2;
		var place = function (angle, radius) {
			return (
				fixed(centre + Math.cos(angle) * radius) + ' ' + fixed(centre + Math.sin(angle) * radius)
			);
		};
		var from = -Math.PI / 2;
		var marks = '';
		var parts = chart.points
			.map(function (point, i) {
				var share = point.value / total;
				var to = from + share * 2 * Math.PI;
				var middle = (from + to) / 2;
				// A full ring has no edge to separate it from another part.
				var gap = share < 1 ? DONUT_GAP : 1e-4;
				var start = from + gap;
				var end = Math.max(start + 1e-3, to - gap);
				var large = end - start > Math.PI ? 1 : 0;
				marks +=
					'<path class="part part-' +
					(i + 1) +
					'" d="M' +
					place(start, DONUT_OUTER) +
					'A' +
					DONUT_OUTER +
					' ' +
					DONUT_OUTER +
					' 0 ' +
					large +
					' 1 ' +
					place(end, DONUT_OUTER) +
					'L' +
					place(end, DONUT_INNER) +
					'A' +
					DONUT_INNER +
					' ' +
					DONUT_INNER +
					' 0 ' +
					large +
					' 0 ' +
					place(start, DONUT_INNER) +
					'Z"/>';
				if (share >= DONUT_LABEL_SHARE)
					marks += text(
						centre + Math.cos(middle) * DONUT_LABEL,
						centre + Math.sin(middle) * DONUT_LABEL + 5,
						String(i + 1),
						{ anchor: 'middle', strong: true }
					);
				from = to;
				return (
					'<li><strong>' +
					escapeHtml(chart.share(share)) +
					'</strong> ' +
					escapeHtml(point.name) +
					' <small>' +
					escapeHtml(chart.format(point.value)) +
					'</small></li>'
				);
			})
			.join('');
		return figure('donut', chart, DONUT_SIZE, DONUT_SIZE, marks).replace(
			'</svg>',
			'</svg><ol>' + parts + '</ol>'
		);
	}

	return { columns: columns, line: line, donut: donut, roundUp: roundUp };
})();
