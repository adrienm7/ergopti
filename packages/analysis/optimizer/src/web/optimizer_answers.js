// packages/analysis/optimizer/src/web/optimizer_answers.js

/**
 * ==============================================================================
 * MODULE: Answers of the Optimiser
 * DESCRIPTION:
 * The block that opens each view of the Optimiser: one sentence, one figure and
 * one drawing, computed from the search on screen. Nothing here is measured:
 * every value is the one the cards below read. Before a run, a view says what
 * to do for its answer. Needs answer_charts.js.
 * ==============================================================================
 */

window.LAYOUT_OPTIMIZER_ANSWERS = (function () {
	'use strict';

	const QWERTY = { name: 'QWERTY', value: 100 };
	// The most swaps and existing layouts a drawing names.
	const TOP = 6;

	/** What every answer writes with: the page's words and its drawings. */
	function kitOf(page) {
		const { t, number } = page;
		const say = (key, values) => t(`layout_optimizer.answer.${key}`, values);
		const mark = (value) => number(value, 1);
		/** Columns of marks: each layout beside QWERTY, which reads 100. */
		const marks = (points) => (size) =>
			AnswerCharts.columns(
				{
					label: t('layout_analysis.table.score'),
					head: [t('layout_analysis.table.layout'), t('layout_analysis.table.score')],
					points: points.map(({ name, value }) => ({ name, value: Math.max(0, value) })),
					format: mark,
					axis: (value) => number(value, 0),
					valuesLabel: t('common.chart_values'),
					every: true
				},
				size
			);
		const scoreOf = (name) => t('layout_analysis.answer.score_unit', { a: name });
		return { page, t, number, say, mark, marks, scoreOf };
	}

	function prepare({ page, t, say, mark, marks, scoreOf }) {
		const start = page.state.preparedMark;
		const answer = { title: say('prepare'), note: t('layout_optimizer.intro') };
		if (!start) return answer;
		const points = [{ name: start.name, value: start.mark }];
		if (!start.name.startsWith(QWERTY.name)) points.push(QWERTY);
		return Object.assign(answer, {
			figure: mark(start.mark),
			unit: scoreOf(start.name),
			draw: marks(points)
		});
	}

	function result({ page, t, say, mark, marks, scoreOf }) {
		const { state } = page;
		if (!state.bestLayout || !state.startResult) return { title: say('none') };
		const { name } = state.startInUse;
		const from = state.startResult.score.mark;
		const to = page.markOf(state.bestTotal);
		const values = { name, from: mark(from), to: mark(to) };
		return {
			title: values.from === values.to ? say('same', values) : say('gain', values),
			figure: mark(to),
			unit: scoreOf(state.bestLayout.name),
			draw: marks([
				{ name, value: from },
				{ name: t('layout_optimizer.result.best'), value: to },
				QWERTY
			])
		};
	}

	/** Which existing layout comes close, in the words of the library's verdict. */
	function others({ page, t, say, mark, marks, scoreOf }) {
		const { state } = page;
		const summary = state.librarySummary;
		if (!summary) return { title: say('none') };
		const { best } = summary;
		const existing = [best].concat(summary.closest.filter((entry) => entry.id !== best.id));
		return {
			title: say(`library.${summary.verdict}`, { name: best.name }),
			figure: mark(best.mark),
			unit: scoreOf(best.name),
			draw: marks(
				[
					{ name: t('layout_optimizer.result.best_board'), value: page.markOf(state.bestTotal) }
				].concat(
					existing.slice(0, TOP - 1).map((entry) => ({ name: entry.name, value: entry.mark }))
				)
			)
		};
	}

	function swaps({ page, t, number, say }) {
		const found = page.swaps();
		if (!found) return { title: say('swaps') };
		if (found.swaps.length === 0)
			return { title: t('layout_analysis.swaps.none', { total: found.total }) };
		const gain = (value) => `+${number(value, 2)}`;
		const points = found.swaps
			.slice(0, TOP)
			.map(({ keys, gain: value }) => ({ name: keys.join(' ↔ '), value }));
		const unit = t('layout_analysis.unit.points');
		const [first] = found.swaps;
		return {
			title: say('swap', { a: first.keys[0], b: first.keys[1] }),
			figure: gain(first.gain),
			unit,
			draw: (size) =>
				AnswerCharts.columns(
					{
						label: t('layout_analysis.swaps.pairs_title'),
						head: [t('layout_analysis.swaps.pairs_title'), unit],
						points,
						format: gain,
						axis: (value) => number(value, 1),
						valuesLabel: t('common.chart_values'),
						every: true
					},
					size
				)
		};
	}

	const VIEWS = { prepare, result, others, swaps };

	/**
	 * The answers of a mounted Optimiser.
	 * @param {object} page
	 * @param {object} page.state - The page's state.
	 * @param {function(string, object=): string} page.t - Its translations.
	 * @param {function(number, number): string} page.number - Writes a number.
	 * @param {function(number): number} page.markOf - A total as a mark, QWERTY reading 100.
	 * @param {function(): {swaps: object[], total: number}|null} page.swaps - The swaps found.
	 * @returns {function(string): object} A view's answer.
	 */
	function create(page) {
		const kit = kitOf(page);
		return (view) => VIEWS[view](kit);
	}

	return { create };
})();
