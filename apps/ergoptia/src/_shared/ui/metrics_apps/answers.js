// _shared/ui/metrics_apps/answers.js

/**
 * ==============================================================================
 * MODULE: Answers of the Screen-Time Window
 * DESCRIPTION:
 * Writes the sentence, the figure and the drawing that open each view
 * (answer_page.js). Every sentence is computed from the projection of the
 * current filters, the one the cards below read; none is a fixed claim.
 * ==============================================================================
 */

const ANSWER_APPS = 8;
const ANSWER_WINDOWS = 6;
const ANSWER_GOAL_DAYS = 30;
const SAME_SHARE = 2; // Two applications closer than this, in points of share, take as much time.

const nothingRecorded = () => ({ title: _t('ui_typing.answer.nothing') });

/** Columns of durations, drawn in hours or in minutes. */
function durationColumns(points, label, first, more) {
	const scale = durationScale(points.map(({ value }) => value));
	return answer_columns(
		points.map(({ name, value }) => ({ name, value: scale.of(value) })),
		label,
		[first, _t('ui_apps.col_duration')],
		scale.format,
		{ axis: scale.axis, ...more }
	);
}

/** The time on screen at each hour, from the first hour used to the last. */
function hourPoints(aggData) {
	const hours = HOURS_OF_DAY.map((hour, i) => ({
		hour: i,
		name: hourName(i),
		value: (aggData.rich.by_hour[hour] || { time_ms: 0 }).time_ms
	}));
	const used = hours.filter(({ value }) => value > 0);
	return used.length ? hours.slice(used[0].hour, used[used.length - 1].hour + 1) : [];
}

const hourColumns = (points) =>
	durationColumns(points, _t('ui_apps.answer.hours_chart'), _t('ui_typing.answer.hour'), {
		ordered: true
	});

/** Where the time goes, day by day; one day alone, hour by hour. */
function answerDays(aggData, apps) {
	const total = sumOf(apps.map((app) => app.timeMs));
	if (!total) return nothingRecorded();
	const days = selectedDays(aggData);
	const types = Object.create(null);
	Object.entries(aggData.rich.by_category).forEach(([name, type]) => (types[name] = type.time_ms));
	const lead = topKey(types);
	return {
		title: answer_fill(_t(days.length > 1 ? 'ui_apps.answer.days' : 'ui_apps.answer.one_day'), {
			duration: formatDuration(total / days.length)
		}),
		note: answer_fill(_t('ui_apps.answer.days_note'), {
			type: lead[0],
			share: percent_text((lead[1] / total) * 100, 0)
		}),
		figure: formatDuration(total),
		unit: _t('ui_apps.answer.days_unit'),
		draw:
			days.length > 1
				? durationColumns(
						days.map((day) => ({ name: day.name, value: day.time_ms })),
						_t('ui_apps.answer.days_chart'),
						_t('ui_apps.col_day'),
						{ ordered: true }
					)
				: hourColumns(hourPoints(aggData))
	};
}

/** The hour the screen is used the most. */
function answerHours(aggData) {
	const points = hourPoints(aggData);
	if (!points.length) return nothingRecorded();
	const best = points.reduce((top, hour) => (hour.value > top.value ? hour : top));
	return {
		title: answer_fill(_t('ui_apps.answer.hours'), {
			hour: best.name,
			next: hourName((best.hour + 1) % 24)
		}),
		figure: percent_text((best.value / sumOf(points.map(({ value }) => value))) * 100, 0),
		unit: _t('ui_apps.answer.hours_unit'),
		draw: hourColumns(points)
	};
}

/** The share of the time in applications marked productive, or the way to mark them. */
function answerFocus(aggData, apps) {
	const split = aggData.rich.prod_split;
	const total = split.positive_ms + split.neutral_ms + split.negative_ms;
	if (!total) return nothingRecorded();
	if (apps.every(({ score }) => score === 0))
		return {
			title: _t('ui_apps.answer.focus_unmarked'),
			note: _t('ui_apps.answer.focus_how')
		};
	const share = percent_text((split.positive_ms / total) * 100, 0);
	const parts = [
		{ name: _t('ui_apps.productive'), value: split.positive_ms },
		{ name: _t('ui_apps.neutral'), value: split.neutral_ms },
		{ name: _t('ui_apps.distracting'), value: split.negative_ms }
	].filter(({ value }) => value > 0);
	return {
		title: answer_fill(_t('ui_apps.answer.focus'), { share }),
		figure: formatDuration(split.positive_ms),
		unit: _t('ui_apps.answer.focus_unit'),
		draw: () =>
			AnswerCharts.donut({
				...answer_chart(
					_t('ui_apps.chart_prod_vs_dist'),
					[_t('ui_apps.col_category'), _t('ui_apps.col_duration')],
					parts,
					formatDuration
				),
				share: (part) => percent_text(part * 100, 0)
			})
	};
}

/** The goal of the day, and the days before it against the same goal. */
function answerRecords() {
	const days = recordedDays();
	const day = goalDay(days);
	if (!day) return nothingRecorded();
	const goal = window._goalStore.daily_min * MINUTE_MS;
	const shown = days.slice(0, days.indexOf(day) + 1).slice(-ANSWER_GOAL_DAYS);
	const scale = durationScale(shown.map(({ active }) => active).concat(goal));
	return {
		title:
			day.active >= goal
				? answer_fill(_t('ui_apps.answer.goal_done'), { duration: formatDuration(day.active) })
				: answer_fill(_t('ui_apps.answer.goal_left'), {
						duration: formatDuration(goal - day.active)
					}),
		note: _t('ui_apps.answer.goal_note'),
		figure: percent_text((day.active / goal) * 100, 0),
		unit: answer_fill(_t('ui_apps.answer.goal_unit'), {
			day: answer_date(day.key, { day: 'numeric', month: 'long' })
		}),
		draw: answer_columns(
			shown.map(({ key, active }) => ({ name: answer_date(key), value: scale.of(active) })),
			_t('ui_apps.answer.goal_chart'),
			[_t('ui_apps.col_day'), _t('ui_apps.h2_active_time')],
			scale.format,
			{
				ordered: true,
				axis: scale.axis,
				target: { name: '', values: shown.map(() => scale.of(goal)) }
			}
		)
	};
}

/** The application that takes the most time. */
function answerApps(_aggData, apps) {
	const total = sumOf(apps.map((app) => app.timeMs));
	if (!total) return nothingRecorded();
	const share = (app) => (app.timeMs / total) * 100;
	const [first, second] = apps;
	const near = second && share(first) - share(second) < SAME_SHARE;
	return {
		title: near
			? answer_fill(_t('ui_apps.answer.apps_near'), { app: first.name, other: second.name })
			: answer_fill(_t('ui_apps.answer.apps'), {
					app: first.name,
					share: percent_text(share(first), 0)
				}),
		figure: formatDuration(first.timeMs),
		unit: answer_fill(_t('ui_apps.kpi_in_app'), { name: first.name }),
		draw: durationColumns(
			apps.slice(0, ANSWER_APPS).map((app) => ({ name: app.name, value: app.timeMs })),
			_t('ui_apps.answer.apps_chart'),
			_t('ui_apps.col_app'),
			{ every: true }
		)
	};
}

/** The application most of the text is typed in. */
function answerTyping(_aggData, apps) {
	const typed = apps.filter((app) => app.chars > 0).sort((a, b) => b.chars - a.chars);
	if (!typed.length) return nothingRecorded();
	const total = sumOf(typed.map((app) => app.chars));
	return {
		title: answer_fill(_t('ui_apps.answer.typing'), {
			app: typed[0].name,
			share: percent_text((typed[0].chars / total) * 100, 0)
		}),
		figure: number_text(typed[0].chars),
		unit: answer_fill(_t('ui_apps.answer.chars_in_app'), { app: typed[0].name }),
		draw: answer_columns(
			typed.slice(0, ANSWER_APPS).map((app) => ({ name: app.name, value: app.chars })),
			_t('ui_apps.answer.typing_chart'),
			[_t('ui_apps.col_app'), _t('ui_apps.col_chars')],
			answer_count,
			{ every: true }
		)
	};
}

/** The window most of the text is typed in. */
function answerWindows(aggData) {
	const windows = rankWindows(aggData);
	if (!windows.length) return { title: _t('ui_apps.empty_windows') };
	const total = sumOf(windows.map(({ chars }) => chars));
	const [first] = windows;
	return {
		title: answer_fill(_t('ui_apps.answer.windows'), {
			share: percent_text((first.chars / total) * 100, 0)
		}),
		note: `${first.title} (${first.app})`,
		figure: number_text(first.chars),
		unit: _t('ui_apps.answer.windows_unit'),
		draw: answer_columns(
			windows.slice(0, ANSWER_WINDOWS).map(({ title, chars }) => ({ name: title, value: chars })),
			_t('ui_apps.chart_top_windows'),
			[_t('ui_apps.col_window'), _t('ui_apps.col_chars')],
			answer_count
		)
	};
}

/** How long before the application changes; day by day, or between which ones. */
function answerSwitches(aggData) {
	const count = countSwitches(aggData);
	if (!count) return { title: _t('ui_apps.empty_app_switches') };
	const days = selectedDays(aggData);
	const daily = days.length > 1;
	const pairs = rankPairs(aggData)
		.slice(0, ANSWER_WINDOWS)
		.map(({ from, to, count: value }) => ({ name: `${from} → ${to}`, value }));
	return {
		title: answer_fill(_t('ui_apps.answer.switches'), {
			duration: formatDuration(aggData.rich.time.focus_ms / count)
		}),
		figure: number_text(count),
		unit: _t('ui_apps.answer.switches_unit'),
		draw: answer_columns(
			daily ? days.map((day) => ({ name: day.name, value: Number(day.switches) })) : pairs,
			_t(daily ? 'ui_apps.answer.switches_chart' : 'ui_apps.chart_top_switch_pairs'),
			[_t(daily ? 'ui_apps.col_day' : 'ui_apps.col_from'), _t('ui_apps.col_switches')],
			answer_count,
			{ ordered: daily }
		)
	};
}

/** How long the computer rested, against the time it was used. */
function answerComputer(aggData) {
	const { focus_ms: used, passive_locked_ms: locked, passive_sleep_ms: asleep } = aggData.rich.time;
	const rest = locked + asleep;
	if (!used && !rest) return nothingRecorded();
	const parts = [
		{ name: _t('ui_apps.computer_used'), value: used },
		{ name: _t('ui_apps.computer_locked'), value: locked },
		{ name: _t('ui_apps.computer_asleep'), value: asleep }
	].filter(({ value }) => value > 0);
	return {
		title: rest
			? answer_fill(_t('ui_apps.answer.computer'), { duration: formatDuration(rest) })
			: _t('ui_apps.answer.computer_awake'),
		figure: number_text(aggData.rich.time.passive_count),
		unit: _t('ui_apps.answer.computer_unit'),
		draw: () =>
			AnswerCharts.donut({
				...answer_chart(
					_t('ui_apps.answer.computer_chart'),
					[_t('ui_apps.col_state'), _t('ui_apps.col_duration')],
					parts,
					formatDuration
				),
				share: (part) => percent_text(part * 100, 0)
			})
	};
}

const SCREEN_ANSWERS = {
	days: answerDays,
	hours: answerHours,
	focus: answerFocus,
	records: answerRecords,
	apps: answerApps,
	typing: answerTyping,
	windows: answerWindows,
	switches: answerSwitches,
	computer: answerComputer
};

/** The answer of a view, or null while its data has not landed. */
function screenAnswer(view) {
	const build = SCREEN_ANSWERS[view];
	if (!build) throw new Error(`answers.js: no answer for the view ${view}`);
	const aggData = window._lastAggData;
	return aggData ? build(aggData, rankApps(aggData)) : null;
}
