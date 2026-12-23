// _shared/ui/answer_drawing.js

// ==============================================================================
// MODULE: Answer Drawing
// DESCRIPTION:
// What every chart of an answer block is drawn with (answer_charts.js): the texts
// of a drawing and the room they take, the grid and its round numbers, and the
// figure that holds the picture and its values as a table.
//
// Classic script, WebView2 87 and macOS 11. Needs dom_utils.js.
// ==============================================================================

var AnswerDrawing = (function () {
	'use strict';

	// In the drawing's own units, one unit per CSS pixel at 100 %.
	var AXIS_GAP = 8;
	var LETTER = 7.5;
	var NICE_STEPS = [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10];

	/** The smallest round number at or above a value. */
	function roundUp(value) {
		if (!(value > 0)) return 1;
		var power = Math.pow(10, Math.floor(Math.log10(value)));
		for (var i = 0; i < NICE_STEPS.length; i++)
			if (NICE_STEPS[i] * power >= value * (1 - 1e-9)) return NICE_STEPS[i] * power;
		throw new Error('answer_drawing.js: no round number above ' + value);
	}

	function fixed(value) {
		return String(Math.round(value * 10) / 10);
	}

	function requireNumbers(values) {
		if (!values.length || !values.every(Number.isFinite))
			throw new Error('answer_drawing.js: a chart needs finite numbers');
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

	/**
	 * The figure around a drawing: its picture, then its values as a table, one
	 * column per entry of `chart.head`. A chart whose marks show their values on
	 * hover names that table by `chart.id`, for the keyboard.
	 */
	function figure(kind, chart, width, height, marks) {
		if (!chart.label || !chart.head || !chart.valuesLabel)
			throw new Error(
				'answer_drawing.js: a chart needs its label, its table head and its values label'
			);
		var rows = chart.points
			.map(function (point) {
				return (
					'<tr><th scope="row">' +
					escapeHtml(point.name) +
					'</th><td>' +
					(point.values || [point.value])
						.map(function (value) {
							return escapeHtml(chart.format(value));
						})
						.join('</td><td>') +
					'</td></tr>'
				);
			})
			.join('');
		return (
			'<svg class="is-' +
			kind +
			'" role="img" aria-label="' +
			escapeHtml(chart.label) +
			'" viewBox="0 0 ' +
			fixed(width) +
			' ' +
			fixed(height) +
			'"' +
			(chart.id ? ' data-keyboard-equivalent="#' + chart.id + '"' : '') +
			'>' +
			marks +
			'</svg><details><summary' +
			(chart.id ? ' id="' + chart.id + '"' : '') +
			'>' +
			escapeHtml(chart.valuesLabel) +
			'</summary><table><thead><tr><th scope="col">' +
			chart.head.map(escapeHtml).join('</th><th scope="col">') +
			'</th></tr></thead><tbody>' +
			rows +
			'</tbody></table></details>'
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

	return {
		AXIS_GAP: AXIS_GAP,
		LETTER: LETTER,
		fixed: fixed,
		requireNumbers: requireNumbers,
		text: text,
		figure: figure,
		grid: grid,
		roomFor: roomFor,
		roundUp: roundUp
	};
})();
