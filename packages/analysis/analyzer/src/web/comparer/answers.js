// packages/analysis/analyzer/src/web/comparer/answers.js

/**
 * ==============================================================================
 * MODULE: Answers of the Comparer
 * DESCRIPTION:
 * The block that opens each view of the Comparer: one sentence, one figure and
 * one drawing, computed from the layouts shown and the settings in use. Nothing
 * here is measured: every value is the engine's, as the cards below read it.
 *
 * FEATURES & RATIONALE:
 * 1. A sentence says what it counts (« of these 5 layouts »), and two values
 *    that differ by less than a reader would feel are said to be level.
 * 2. The page passes what it already knows (its state, its formats); this file
 *    holds no state, so an answer can never be older than its cards.
 * Needs answer_charts.js.
 * ==============================================================================
 */

window.LAYOUT_ANALYSIS_ANSWERS = (function () {
	'use strict';

	// The most rows or columns a drawing names.
	const TOP = 8;
	// Two best values closer than this share of the larger are level.
	const LEVEL_SHARE = 0.01;
	// The marks' distribution: how many ranges of marks it draws.
	const MARK_RANGES = 8;
	// The share of the lowest marks its first column gathers.
	const MARK_TAIL = 0.02;
	const QWERTY_MARK = 100;
	// The bigram classes the drawing of the chains compares.
	const CHAIN_CLASSES = ['hand_change', 'roll_in', 'roll_out', 'sfb', 'lsb', 'scissors', 'repeat'];
	const LAYERS = ['modifier_usage', 'altgr_usage', 'dead_key_usage'];
	// The measure each themed view answers with.
	const LEAD_METRIC = {
		fingers: 'finger_imbalance',
		bigrams: 'sfb',
		trigrams: 'redirect',
		rows: 'distance',
		misc: 'simplicity'
	};

	/** What every answer writes with: the page's words and formats, and its drawings. */
	function kitOf(page) {
		const { state, t, format, percent, measured, metricName } = page;
		const say = (key, values) => t(`layout_analysis.answer.${key}`, values);
		const share = (value) => percent(value, 1);
		const nameOf = (result) => result.layout.name;

		/** A few words of a table's head, written as a sentence. */
		const sentence = (words) =>
			`${words.charAt(0).toLocaleUpperCase(window._i18n_locale)}${words.slice(1)}.`;

		/** A drawing of named values. */
		function columns(label, head, points, write, more) {
			const chart = Object.assign(
				{ label, head, points, format: write, valuesLabel: t('common.chart_values') },
				more
			);
			return (size) => AnswerCharts.columns(chart, size);
		}

		const perLayout = (label, results, value, write, more) =>
			columns(
				label,
				[t('layout_analysis.table.layout'), label],
				results.slice(0, TOP).map((r) => ({ name: nameOf(r), value: value(r) })),
				write,
				Object.assign({ every: true }, more)
			);

		const level = (a, b) =>
			Math.abs(a - b) <= LEVEL_SHARE * Math.max(Math.abs(a), Math.abs(b), Number.EPSILON);

		/** The layout shown in detail, else the first of the ranking. */
		const detailed = () =>
			state.results.find((r) => r.layout.id === state.details) || state.results[0];
		return {
			page,
			state,
			t,
			format,
			percent,
			measured,
			metricName,
			say,
			share,
			nameOf,
			sentence,
			columns,
			perLayout,
			level,
			detailed
		};
	}

	function score(kit) {
		const { page, t, format, say, nameOf, perLayout, level } = kit;
		const rows = page.shown();
		const complete = rows.filter((r) => !r.incomplete);
		const [first, second] = complete.length > 0 ? complete : rows;
		const near = second && level(first.score.mark, second.score.mark);
		return {
			title: near
				? say('near', { a: nameOf(first), b: nameOf(second), n: format(rows.length, 0) })
				: say('lead', { a: nameOf(first), n: format(rows.length, 0) }),
			note: say('score_note'),
			figure: format(first.score.mark, 1),
			unit: say('score_unit', { a: nameOf(first) }),
			draw: perLayout(
				t('layout_analysis.table.score'),
				complete.length > 0 ? complete : rows,
				(r) => Math.max(0, r.score.mark),
				(value) => format(value, 1),
				{ axis: (value) => format(value, 0) }
			)
		};
	}

	/** How the marks spread, and how many beat QWERTY. */
	function table(kit) {
		const { page, t, format, say, share, columns } = kit;
		const marks = page.shown().map((r) => r.score.mark);
		const above = marks.filter((mark) => mark > QWERTY_MARK).length;
		// The few lowest scores share the first column, or their distance would
		// press every other layout into one.
		const sorted = marks.slice().sort((a, b) => a - b);
		const low = Math.floor(sorted[Math.floor(sorted.length * MARK_TAIL)] / 10) * 10;
		const high = sorted[sorted.length - 1];
		const step = Math.max(10, Math.ceil((high - low) / MARK_RANGES / 10) * 10);
		const points = [];
		for (let from = low; from <= high; from += step) {
			const tail = from === low && sorted[0] < low;
			points.push({
				name: tail ? `< ${format(from + step, 0)}` : format(from, 0),
				value: marks.filter((mark) => (tail || mark >= from) && mark < from + step).length
			});
		}
		return {
			title: say('above', { k: format(above, 0), n: format(marks.length, 0) }),
			note: say('above_note', { step: format(step, 0) }),
			figure: share((100 * above) / marks.length),
			unit: say('above_unit'),
			draw: columns(
				say('above_chart'),
				[t('layout_analysis.table.score'), t('layout_analysis.layouts.label')],
				points,
				(value) => format(value, 0),
				{ ordered: true }
			)
		};
	}

	function front(kit) {
		const { page, state, format, say, perLayout } = kit;
		const best = page.front();
		const { x, y } = state.pareto;
		return {
			title: say('front', { k: format(best.length, 0), n: format(page.shown().length, 0) }),
			note: `${page.choice.name(x)} · ${page.choice.name(y)}`,
			// No complete layout: nothing is unbeaten, and a chart needs a value.
			draw:
				best.length > 0
					? perLayout(
							page.choice.name(x),
							best,
							(r) => page.choice.value(r, x),
							(value) => page.choice.text(x, value)
						)
					: null
		};
	}

	/** Who the other analysers put first; while they compute, the page says so. */
	function analysers(kit) {
		const { page, t, format, say, columns } = kit;
		const found = page.analysers();
		if (!found || found.firsts.length === 0)
			return { title: t('layout_analysis.analysers.title'), note: '' };
		const [first] = found.firsts;
		return {
			title: say('analysers', {
				a: first.name,
				k: format(first.value, 0),
				n: format(found.count, 0)
			}),
			draw: columns(
				say('analysers_chart'),
				[t('layout_analysis.table.layout'), say('analysers_chart')],
				found.firsts.slice(0, TOP),
				(value) => format(value, 0),
				{ every: true }
			)
		};
	}

	/** The layout's mark beside the best, the middle one and QWERTY. */
	function details(kit) {
		const { page, state, t, format, metricName, say, nameOf, columns, detailed } = kit;
		const own = detailed();
		const ranked = state.results;
		const standing = Object.entries(page.standing(own)).filter(([, s]) => s.others > 0);
		const [strong] = standing.sort((a, b) => b[1].beats / b[1].others - a[1].beats / a[1].others);
		const beside = [
			own,
			...[ranked[0], ranked[Math.floor(ranked.length / 2)]].filter(
				(r, i, all) => r !== own && all.indexOf(r) === i
			)
		].map((r) => ({ name: nameOf(r), value: Math.max(0, r.score.mark) }));
		if (!beside.some(({ name }) => name === 'QWERTY'))
			beside.push({ name: 'QWERTY', value: QWERTY_MARK });
		return {
			title: say('place', {
				a: nameOf(own),
				rank: format(own.rank, 0),
				n: format(ranked.length, 0)
			}),
			note: strong && strong[1].beats > 0 ? say('strong', { metric: metricName(strong[0]) }) : '',
			figure: format(own.score.mark, 1),
			unit: say('score_unit', { a: nameOf(own) }),
			draw: columns(
				t('layout_analysis.table.score'),
				[t('layout_analysis.table.layout'), t('layout_analysis.table.score')],
				beside,
				(value) => format(value, 1),
				{ every: true, axis: (value) => format(value, 0) }
			)
		};
	}

	/** Each finger's share of the presses, with the share the score aims for. */
	function load(kit) {
		const { t, say, share, nameOf, columns, detailed } = kit;
		const own = detailed();
		const fingers = Object.keys(own.fingerShares);
		const finger = (id) => t(`layout_analysis.finger.${id}`);
		const most = fingers.reduce((a, b) => (own.fingerShares[b] > own.fingerShares[a] ? b : a));
		return {
			title: say('finger', { a: nameOf(own), finger: finger(most) }),
			figure: share(own.fingerShares[most]),
			unit: say('finger_unit'),
			draw: columns(
				t('layout_analysis.details.fingers'),
				[say('finger_head'), t('layout_analysis.details.share_mark')],
				fingers.map((id) => ({ name: finger(id), value: own.fingerShares[id] })),
				share,
				{
					target: {
						name: t('layout_analysis.details.ideal_mark'),
						values: fingers.map((id) => own.idealLoad[id])
					}
				}
			)
		};
	}

	/** Named metrics of one layout, the largest first. */
	function ofLayout(kit, own, ids, label) {
		const { t, metricName, share, nameOf, columns } = kit;
		return columns(
			label,
			[t('layout_analysis.details.metric_column'), nameOf(own)],
			ids
				.map((id) => ({ name: metricName(id), value: own.metrics[id] }))
				.sort((a, b) => b.value - a.value),
			share,
			{ every: true }
		);
	}

	function chains(kit) {
		const { t, metricName, say, share, nameOf, detailed } = kit;
		const own = detailed();
		return {
			title: say('chain', { a: nameOf(own), v: share(own.metrics.sfb) }),
			figure: share(own.metrics.sfb),
			unit: metricName('sfb'),
			draw: ofLayout(kit, own, CHAIN_CLASSES, t('layout_analysis.classes.bigrams'))
		};
	}

	function words(kit) {
		const { page, t, format, say, nameOf, columns, detailed } = kit;
		const own = detailed();
		const efforts = page.words(own);
		if (!efforts || efforts.words.length === 0) return { title: say('follow') };
		const [hardest] = efforts.words;
		const points = t('layout_analysis.unit.points');
		return {
			title: say('word', { a: nameOf(own), word: hardest.word }),
			note: t('layout_analysis.words.mean', {
				mean: format(efforts.mean, 1),
				words: format(efforts.words.length, 0),
				unsupported: format(efforts.unsupported.length, 0)
			}),
			figure: format(hardest.effort, 1),
			unit: points,
			draw: columns(
				t('layout_analysis.words.hardest'),
				[t('layout_analysis.words.word'), points],
				efforts.words.slice(0, TOP).map(({ word, effort }) => ({ name: word, value: effort })),
				(value) => format(value, 1),
				{ every: true }
			)
		};
	}

	function typing(kit) {
		const { t, metricName, say, share, nameOf, detailed } = kit;
		const own = detailed();
		return {
			title: say('layers', { a: nameOf(own), v: share(own.metrics.modifier_usage) }),
			figure: share(own.metrics.modifier_usage),
			unit: metricName('modifier_usage'),
			draw: ofLayout(kit, own, LAYERS, t('layout_analysis.layers.title'))
		};
	}

	/** On how many measures the layout beats more than half of the others. */
	function figures(kit) {
		const { page, t, format, metricName, say, share, nameOf, columns, detailed } = kit;
		const own = detailed();
		const places = Object.entries(page.standing(own))
			.filter(([, s]) => s.others > 0)
			.map(([id, s]) => ({ name: metricName(id), value: (100 * s.beats) / s.others }))
			.sort((a, b) => b.value - a.value);
		if (places.length === 0) return details(kit);
		const strong = places.filter(({ value }) => value > 50).length;
		return {
			title: say('half', {
				a: nameOf(own),
				k: format(strong, 0),
				n: format(places.length, 0)
			}),
			draw: columns(
				say('half_chart'),
				[t('layout_analysis.details.metric_column'), say('half_chart')],
				places.slice(0, TOP),
				share,
				{ every: true }
			)
		};
	}

	/** How many measures each of two layouts wins. */
	function duel(kit) {
		const { page, state, t, format, percent, say, nameOf, detailed } = kit;
		const a = detailed();
		const b = state.results.find((r) => r.layout.id === state.versus);
		if (!b) return { title: t('layout_analysis.frame.diff_title_none') };
		const verdicts = page.differences(a, b).map(({ verdict }) => verdict);
		const count = (verdict) => verdicts.filter((v) => v === verdict).length;
		const scored = verdicts.length - count('none');
		const parts = [
			{ name: say('wins', { a: nameOf(a) }), value: count('better') },
			{ name: say('wins', { a: nameOf(b) }), value: count('worse') },
			{ name: say('same'), value: count('same') }
		]
			.filter(({ value }) => value > 0)
			.sort((x, y) => y.value - x.value);
		const chart = {
			label: say('duel_chart'),
			head: [t('layout_analysis.table.layout'), say('duel_chart')],
			points: parts,
			format: (value) => format(value, 0),
			share: (part) => percent(100 * part, 0),
			valuesLabel: t('common.chart_values')
		};
		return {
			title: say(count('better') === count('worse') ? 'duel_level' : 'duel', {
				a: nameOf(a),
				b: nameOf(b),
				k: format(count('better'), 0),
				n: format(scored, 0)
			}),
			figure: format(a.score.mark, 1),
			unit: `${nameOf(a)} · ${nameOf(b)} ${format(b.score.mark, 1)}`,
			draw: () => AnswerCharts.donut(chart)
		};
	}

	/** The best of some results on one measure. */
	function best(kit, id, results) {
		const { page, t, measured, metricName, say, nameOf, sentence, perLayout, level } = kit;
		const higher = page.better(id) === 'higher';
		const ordered = results
			.filter((r) => Number.isFinite(r.metrics[id]))
			.sort((a, b) => (higher ? b.metrics[id] - a.metrics[id] : a.metrics[id] - b.metrics[id]));
		if (ordered.length === 0) return score(kit);
		const [first, second] = ordered;
		const near = second && level(first.metrics[id], second.metrics[id]);
		return {
			title: say(near ? 'near_on' : 'best_on', {
				metric: metricName(id),
				a: nameOf(first),
				b: near ? nameOf(second) : ''
			}),
			note: sentence(t(`layout_analysis.analysers.better.${higher ? 'higher' : 'lower'}`)),
			figure: measured(id, first.metrics[id]),
			unit: nameOf(first),
			draw: perLayout(
				metricName(id),
				ordered,
				(r) => r.metrics[id],
				(value) => measured(id, value)
			)
		};
	}

	/** Complete layouts only: one that cannot type the text costs nothing. */
	function complete(kit) {
		const { page } = kit;
		const rows = page.shown();
		const whole = rows.filter((r) => !r.incomplete);
		return whole.length > 0 ? whole : rows;
	}

	function custom(kit) {
		const { page, t, say, share, nameOf, columns, detailed } = kit;
		const own = detailed();
		const values = page.own(own);
		if (values.length === 0) return { title: t('layout_analysis.user_metrics.title') };
		return {
			title: say('custom', { metric: values[0].name, a: nameOf(own), v: values[0].text }),
			draw: columns(
				t('layout_analysis.user_metrics.title'),
				[t('layout_analysis.details.metric_column'), nameOf(own)],
				values.slice(0, TOP),
				share,
				{ every: true }
			)
		};
	}

	const VIEWS = {
		overview: score,
		table,
		pareto: front,
		analysers,
		details,
		load,
		chains,
		trace: words,
		typing,
		figures,
		duel,
		heatmaps: (kit) => best(kit, 'home_row', kit.page.boards()),
		custom
	};

	/**
	 * The answers of a mounted Comparer.
	 * @param {object} page
	 * @param {object} page.state - The Comparer's state.
	 * @param {function(string, object=): string} page.t - Its translations.
	 * @param {function(number, number): string} page.format - Writes a number.
	 * @param {function(number, number): string} page.percent - Writes a share.
	 * @param {function(string, number): string} page.measured - A metric's value with its unit.
	 * @param {function(string): string} page.metricName
	 * @param {function(): object[]} page.shown - The results the filters keep, best first.
	 * @param {function(object): object} page.standing - A result's place on each measure.
	 * @param {function(object): object|null} page.words - Its effort per word, null without words.
	 * @param {function(): object[]} page.front - The results no other beats on the two measures.
	 * @param {{name: function, value: function, text: function}} page.choice - How one of
	 *     those two measures is named, read and written: a metric, or the mark itself.
	 * @param {function(object, object): object[]} page.differences - The rows of the face to face.
	 * @param {function(): object[]} page.boards - The results whose boards stand side by side.
	 * @param {function(object): {name: string, value: number, text: string}[]} page.own - The
	 *     visitor's own measures of a result.
	 * @param {function(): object|null} page.analysers - Who each other analyser puts first.
	 * @param {function(string): string} page.better - The way a metric is read.
	 * @returns {function(string, object): object} A view's answer.
	 */
	function create(page) {
		const kit = kitOf(page);
		return function answer(view) {
			if (page.shown().length === 0)
				return { title: page.status() || page.t('layout_analysis.status.empty') };
			if (VIEWS[view]) return VIEWS[view](kit);
			if (!LEAD_METRIC[view]) throw new Error(`comparer/answers.js: no answer for ${view}`);
			return best(kit, LEAD_METRIC[view], complete(kit));
		};
	}

	return { create };
})();
