// _shared/ui/metrics_typing/answers/answer_parts.js

/**
 * ==============================================================================
 * MODULE: Parts of the Typing Answers
 * DESCRIPTION:
 * What the answers of the typing window (answers.js) read: a sentence of their
 * catalogue and the days of the selection. How they are drawn is shared with the
 * screen-time window (metrics_answer_parts.js).
 * ==============================================================================
 */

/** A sentence of the catalogue with its values filled in. */
function answer_text(key, values = {}) {
	return answer_fill(_t(`ui_typing.answer.${key}`), values);
}

/** The view's words when the selection holds nothing it counts. */
const answer_nothing = () => ({ title: answer_text('nothing') });

/**
 * The days of the selection that a measure can be read on.
 * @param {function(object): (number|null)} measure
 * @returns {{day: string, value: number}[]} Oldest first.
 */
function answer_days(measure) {
	return Object.keys(app_state.time_series)
		.sort()
		.map((day) => ({ day, value: measure(app_state.time_series[day]) }))
		.filter(({ value }) => value !== null && Number.isFinite(value));
}

/** The same days as the named points of a chart. */
function answer_day_points(days) {
	const name = answer_day_names(days.map(({ day }) => day));
	return days.map(({ day, value }) => ({ name: name(day), value }));
}
