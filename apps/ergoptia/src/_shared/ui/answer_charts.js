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
// Classic script, WebView2 87 and macOS 11. Needs answer_drawing.js.
// ==============================================================================

var AnswerCharts = (function () {
	'use strict';

	var MAX_SLICES = 6;
	// Geometry in the drawing's own units, one unit per CSS pixel at 100 %.
	var PLOT_TOP = 20;
	var PLOT_BOTTOM = 26;
	var AXIS_GAP = AnswerDrawing.AXIS_GAP;
	var LETTER = AnswerDrawing.LETTER;
	// The height of a line of names, of a row, and the space under a written figure.
	var LINE = 16;
	var ROW = 28;
	var FIGURE_GAP = 9;
	// What the ground of a written figure keeps clear on each side of it.
	var GROUND_EDGE = 4;
	// The most a row's name may take of the width.
	var ROW_NAMES = 0.45;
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

	var fixed = AnswerDrawing.fixed;
	var requireNumbers = AnswerDrawing.requireNumbers;
	var text = AnswerDrawing.text;
	var figure = AnswerDrawing.figure;
	var grid = AnswerDrawing.grid;
	var roomFor = AnswerDrawing.roomFor;
	var roundUp = AnswerDrawing.roundUp;

	function valuesOf(chart) {
		return chart.points.map(function (point) {
			return point.value;
		});
	}

	/** One mark, its attributes given as numbers. */
	function shape(name, kind, at) {
		var attributes = Object.keys(at).map(function (key) {
			return ' ' + key + '="' + fixed(at[key]) + '"';
		});
		return '<' + name + ' class="' + kind + '"' + attributes.join('') + '/>';
	}

	/** One column, its top corners round. */
	function columnMark(middle, wide, top, base) {
		var radius = Math.min(COLUMN_RADIUS, wide / 2, base - top);
		var r = fixed(radius);
		return (
			'<path class="mark" d="M' +
			fixed(middle - wide / 2) +
			' ' +
			fixed(base) +
			('V' + fixed(top + radius)) +
			('q0-' + r + ' ' + r + '-' + r) +
			('h' + fixed(wide - radius * 2)) +
			('q' + r + ' 0 ' + r + ' ' + r) +
			('V' + fixed(base) + 'Z"/>')
		);
	}

	/**
	 * The names under an ordered axis: as many as fit, the first and the last kept.
	 * The last one is held inside the drawing.
	 * @returns {string[][]} One list of lines per point, empty where none is written.
	 */
	function thinned(points, left, step, width, scale) {
		var last = points.length - 1;
		var middle = function (i) {
			return Math.min(left + step * (i + 0.5), width - (i === last ? half(i) : 0));
		};
		var half = function (i) {
			return roomFor([points[i].name], scale) / 2;
		};
		var free = -Infinity;
		return points.map(function (point, i) {
			var from = middle(i) - half(i);
			var to = middle(i) + half(i) + AXIS_GAP;
			var fits = from >= free && middle(i) + half(i) <= width + LETTER * 2;
			var clear = i === last || to <= middle(last) - half(last);
			if (!fits || !clear) return [];
			free = to;
			return [point.name];
		});
	}

	/** A name on lines of `most` letters; only a word longer than that is cut. */
	function linesOf(name, most) {
		var rest = '{0,' + (most - 1) + '}';
		return name.match(new RegExp('[^ ].' + rest + '(?= |$)|[^ ]{1,' + most + '}', 'g')) || [];
	}

	/**
	 * The names of categories, on two lines at most.
	 * @returns {string[][]|null} Null when a name does not fit its column.
	 */
	function wrapped(points, step, scale) {
		var most = Math.max(1, Math.floor((step - AXIS_GAP / 2) / (LETTER * scale)));
		var all = points.map(function (point) {
			return linesOf(point.name, most);
		});
		return all.every(function (lines, i) {
			return lines.length && lines.length <= 2 && lines.join(' ') === points[i].name;
		})
			? all
			: null;
	}

	/** The same values as bars, one per line: every name has its room. */
	function rows(chart, size) {
		var scale = size.letters || 1;
		var values = valuesOf(chart);
		var targets = chart.target ? chart.target.values : [];
		var top = Math.max.apply(null, values.concat(targets));
		var names = chart.points.map(function (point) {
			return point.name;
		});
		// A long name goes above its bar, on its own lines.
		var beside = roomFor(names, scale) + AXIS_GAP * 2;
		var above = beside > size.width * ROW_NAMES;
		var left = above ? 0 : beside;
		var right = size.width - roomFor(values.map(chart.format), scale) - AXIS_GAP;
		var most = Math.max(1, Math.round(size.width / (LETTER * scale)));
		var thick = ROW * scale;
		var bar = 0;
		var x = function (value) {
			// Rows of zeros have no largest value to be in proportion to: their bars are empty.
			var share = top > 0 ? value / top : 0;
			return left + share * Math.max(0, right - left);
		};
		var marks = '';
		values.forEach(function (value, i) {
			if (above)
				linesOf(names[i], most).forEach(function (words) {
					bar += LINE * scale;
					marks += text(0, bar, words);
				});
			var base = bar + thick / 2 + 5;
			if (!above) marks += text(0, base, names[i]);
			marks += shape('rect', 'mark', {
				x: left,
				y: bar + thick * 0.2,
				width: x(value) - left,
				height: thick * 0.6,
				rx: 3
			});
			if (chart.target) {
				var aim = x(targets[i]);
				marks += shape('line', 'target', { x1: aim, x2: aim, y1: bar + 2, y2: bar + thick - 2 });
			}
			marks += text(size.width, base, chart.format(value), {
				anchor: 'end',
				strong: true
			});
			bar += thick;
		});
		return figure('rows', chart, size.width, bar, marks);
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
	 * @param {boolean} [chart.rows] - Rows at any width.
	 * @param {boolean} [chart.ordered] - Whether the names follow an order (days,
	 *     hours) and may be thinned out; the names of categories are all written, and
	 *     become rows where their columns are too narrow for them.
	 * @param {{width: number, height: number, letters?: number}} size
	 * @returns {string} Markup.
	 */
	function columns(chart, size) {
		var values = valuesOf(chart);
		var targets = chart.target ? chart.target.values : [];
		requireNumbers(values.concat(targets));
		var scale = size.letters || 1;
		var axis = chart.axis || chart.format;
		var top = roundUp(Math.max.apply(null, values.concat(targets)));
		// Whole counts have whole ticks: the middle of 0 to 25 was written 13.
		while (values.every(Number.isInteger) && top % 2 !== 0) top = roundUp(top * 1.01);
		var ticks = [0, top / 2, top];
		var left = roomFor(ticks.map(axis), scale) + AXIS_GAP * 2;
		var step = (size.width - left) / values.length;
		var names = chart.ordered
			? thinned(chart.points, left, step, size.width, scale)
			: wrapped(chart.points, step, scale);
		if (chart.rows || !names) return rows(chart, size);
		var lines = names.reduce(function (most, name) {
			return Math.max(most, name.length);
		}, 0);
		var y = function (value) {
			var bottom = PLOT_BOTTOM + Math.max(0, lines - 1) * LINE * scale;
			return PLOT_TOP + (1 - value / top) * (size.height - PLOT_TOP - bottom);
		};
		var highest = values.indexOf(Math.max.apply(null, values));
		var wide = Math.min(COLUMN_WIDEST, step * COLUMN_SHARE);
		// A written figure stays inside the plot, off the values of its axis.
		var held = function (middle, words) {
			var half = roomFor([words], scale) / 2;
			return Math.max(left + half, Math.min(size.width - half, middle));
		};
		var marks = grid(ticks, y, left, size.width, axis);
		values.forEach(function (value, i) {
			var middle = left + step * (i + 0.5);
			if (value > 0) {
				marks += columnMark(middle, wide, y(value), y(0));
			}
			if (chart.target)
				marks += shape('line', 'target', {
					x1: middle - step * 0.4,
					x2: middle + step * 0.4,
					y1: y(targets[i]),
					y2: y(targets[i])
				});
			var written = chart.format(value);
			var room = roomFor([written], scale);
			if (i === highest || (chart.every && step > room)) {
				// Above the column; above its target too where the target would cross it.
				var aim = targets[i] || 0;
				var clear = y(value) - y(aim) >= FIGURE_GAP + LINE * scale;
				var foot = y(clear ? value : Math.max(value, aim)) - FIGURE_GAP;
				var at = held(middle, written);
				marks +=
					shape('rect', 'ground', {
						x: at - room / 2 - GROUND_EDGE,
						y: foot - 12 * scale,
						width: room + GROUND_EDGE * 2,
						height: LINE * scale
					}) + text(at, foot, written, { anchor: 'middle', strong: true });
			}
			names[i].forEach(function (words, row) {
				var below = (lines - 1 - row) * LINE * scale;
				var at = Math.min(middle, size.width - roomFor([words], scale) / 2);
				marks += text(at, size.height - 6 - below, words, { anchor: 'middle' });
			});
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
		var values = valuesOf(chart);
		requireNumbers(values.concat(chart.smooth, chart.bounds));
		if (chart.smooth.length !== values.length)
			throw new Error('answer_charts.js: the line and its days differ in length');
		var scale = size.letters || 1;
		var axis = chart.axis || chart.format;
		var low = chart.bounds[0];
		var high = chart.bounds[1];
		if (!(high > low)) throw new Error('answer_charts.js: a line needs two different bounds');
		var ticks = [low, (low + high) / 2, high];
		var last = chart.smooth[values.length - 1];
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
				return shape('circle', 'day', { cx: x(i), cy: y(value), r: 2 });
			})
			.join('');
		marks +=
			'<path class="trend" d="M' +
			chart.smooth
				.map(function (value, i) {
					return fixed(x(i)) + ' ' + fixed(y(value));
				})
				.join('L') +
			'"/>' +
			shape('circle', 'mark', { cx: right, cy: y(last), r: 4.5 });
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
		var values = valuesOf(chart);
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
		// A whole circle takes two arcs: SVG draws nothing for one whose ends meet.
		// The hole turns the other way, so it stays empty.
		var circle = function (radius, sweep) {
			var half = 'A' + [radius, radius, 0, 0, sweep, ''].join(' ');
			var top = place(-Math.PI / 2, radius);
			return 'M' + top + half + place(Math.PI / 2, radius) + half + top + 'Z';
		};
		var from = -Math.PI / 2;
		var marks = '';
		var parts = chart.points
			.map(function (point, i) {
				var share = point.value / total;
				var to = from + share * 2 * Math.PI;
				var middle = (from + to) / 2;
				var start = from + DONUT_GAP;
				var end = Math.max(start + 1e-3, to - DONUT_GAP);
				var arc = function (radius, sweep) {
					var large = end - start > Math.PI ? 1 : 0;
					return 'A' + [radius, radius, 0, large, sweep, ''].join(' ');
				};
				var outline =
					share < 1
						? 'M' +
							place(start, DONUT_OUTER) +
							arc(DONUT_OUTER, 1) +
							place(end, DONUT_OUTER) +
							'L' +
							place(end, DONUT_INNER) +
							arc(DONUT_INNER, 0) +
							place(start, DONUT_INNER) +
							'Z'
						: circle(DONUT_OUTER, 1) + circle(DONUT_INNER, 0);
				marks += '<path class="part part-' + (i + 1) + '" d="' + outline + '"/>';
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

	return {
		columns: columns,
		line: line,
		donut: donut,
		roundUp: roundUp,
		thinned: thinned,
		COLUMN_SHARE: COLUMN_SHARE,
		COLUMN_WIDEST: COLUMN_WIDEST,
		PLOT_TOP: PLOT_TOP,
		PLOT_BOTTOM: PLOT_BOTTOM
	};
})();
