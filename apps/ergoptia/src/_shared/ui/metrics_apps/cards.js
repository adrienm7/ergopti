// _shared/ui/metrics_apps/cards.js

/**
 * ==============================================================================
 * MODULE: Figures of the Screen-Time Window
 * DESCRIPTION:
 * Writes the figures of each view, with the few words that say what each counts.
 * Every function reads the projection of the current filters (state.js).
 * ==============================================================================
 */

const NO_FIGURE = '—';
const STREAK_CHARS = 1000;
const STREAK_MS = 30 * MINUTE_MS;
// The fewest characters, and corrections, that make a rate worth ranking.
const RATED_CHARS = 200;
const RATED_CORRECTIONS = 5;
const DAY_MINUTES = 24 * 60;

function setText(id, text) {
	const element = $id(id);
	if (element) element.textContent = text;
}

/** A figure and its words; what counts nothing shows a dash, and why. */
function setFact(id, measured, figure, detail, missing = '') {
	setText(id, measured ? figure() : NO_FIGURE);
	setText(`${id}-detail`, measured ? detail() : missing);
}

const sumOf = (values) => values.reduce((sum, value) => sum + value, 0);

/** Every passage from one application to another. */
function countSwitches(aggData) {
	return sumOf(
		Object.values(aggData.apps).map((app) => sumOf(Object.values(app.switches || {}).map(Number)))
	);
}

/** The key that holds the most, or null. */
function topKey(totals) {
	return Object.entries(totals || {}).reduce(
		(top, entry) => (entry[1] > (top ? top[1] : 0) ? entry : top),
		null
	);
}

const clockText = (minutes) =>
	`${String(Math.floor(minutes / 60)).padStart(2, '0')}:${String(minutes % 60).padStart(2, '0')}`;

/** The share of the screen time spent typing, and the hours of the days. */
function renderDaysFacts(aggData) {
	const { time, typing, by_date: days } = aggData.rich;
	const share = time.focus_ms > 0 ? (time.active_ms / time.focus_ms) * 100 : 0;
	setText('kpi-active-time', formatDuration(time.active_ms));
	setText(
		'kpi-active-ratio',
		time.focus_ms > 0
			? answer_fill(_t('ui_apps.kpi_share_of_screen'), { share: percent_text(share) })
			: ''
	);

	// The usual hours: the mean of each day's own first and last key. The first
	// key of the first day and the last key of the last one are no day's hours.
	const bounded = Object.values(days).filter((day) => day.first_min !== null);
	const mean = (field) => Math.round(answer_mean(bounded.map((day) => day[field])));
	const typed = bounded.length > 0;
	setText(
		'kpi-day-bounds',
		typed ? `${clockText(mean('first_min'))} → ${clockText(mean('last_min'))}` : NO_FIGURE
	);
	setText(
		'kpi-day-amplitude',
		typed
			? answer_fill(_t('ui_apps.kpi_day_length'), {
					duration: formatDuration((mean('last_min') - mean('first_min')) * MINUTE_MS)
				})
			: _t('ui_apps.kpi_no_keystrokes')
	);

	const density = time.focus_ms > 0 ? typing.chars / (time.focus_ms / MINUTE_MS) : 0;
	setText('kpi-density', density > 0 ? number_text(density) : NO_FIGURE);
}

/** How well the time was used, and how long the sessions last. */
function renderFocusFacts(aggData, apps) {
	const { by_hour: hours, weekday_category: weekdays, sessions, long_sessions } = aggData.rich;
	const time = sumOf(apps.map((app) => app.timeMs));
	const score = time > 0 ? sumOf(apps.map((app) => app.score * app.timeMs)) / (time * 2) : 0;
	setFact(
		'kpi-productivity',
		time > 0,
		() => percent_text(score * 100, 0),
		() => _t('ui_apps.detail_productivity_score'),
		_t('ui_apps.kpi_no_data')
	);

	const best = Object.entries(hours)
		.filter(([, hour]) => hour.time_ms > 0)
		.map(([name, hour]) => ({ name, score: (hour.score_x_ms || 0) / hour.time_ms }))
		.reduce((top, hour) => (!top || hour.score > top.score ? hour : top), null);
	setFact(
		'kpi-best-hour',
		best !== null,
		() => hourName(Number(best.name)),
		() => _t('ui_apps.kpi_best_hour_score').replace('{score}', number_text(best.score, 2)),
		_t('ui_apps.kpi_no_focus_tracked')
	);

	// The type that leads the weekday of today, else the first one recorded.
	const names = weekday_names();
	const leaders = Object.entries(weekdays)
		.map(([day, types]) => ({ day: Number(day), type: topKey(types) }))
		.filter(({ type }) => type)
		.map(({ day, type }) => ({ day, type: type[0] }));
	const today = (new Date().getDay() + 6) % 7;
	const leader = leaders.find(({ day }) => day === today) || leaders[0];
	setFact(
		'kpi-dom-cat',
		Boolean(leader),
		() => leader.type,
		() => leaders.map(({ day, type }) => `${names[day]} : ${type}`).join(' · '),
		_t('ui_apps.kpi_no_day_data')
	);

	const mean = sessions.count > 0 ? sessions.total_active_ms / sessions.count : 0;
	setText('kpi-sessions-count', number_text(sessions.count));
	setText(
		'kpi-sessions-mean',
		mean > 0 ? _t('ui_apps.kpi_session_mean').replace('{dur}', formatDuration(mean)) : ''
	);
	setText(
		'kpi-longest-session',
		sessions.longest_ms > 0 ? formatDuration(sessions.longest_ms) : NO_FIGURE
	);
	setText(
		'kpi-longest-session-app',
		sessions.longest_ms > 0
			? _t('ui_apps.kpi_in_app').replace('{name}', sessions.longest_app)
			: _t('ui_apps.kpi_no_session')
	);
	setText('kpi-tx-long-sessions', number_text(long_sessions));
	setText(
		'kpi-tx-long-sessions-detail',
		_t(long_sessions > 0 ? 'ui_apps.kpi_app_days_90' : 'ui_apps.kpi_no_long_session')
	);
}

/**
 * What each recorded day holds, whatever the filters: a streak and a goal are
 * read over all the data.
 * @returns {{key: string, ts: number, chars: number, active: number}[]} Oldest first.
 */
function recordedDays() {
	return Object.keys(manifestData || {})
		.map((key) => ({ key, ts: parseDateKey(key), chars: 0, active: 0 }))
		.filter((day) => !isNaN(day.ts))
		.sort((a, b) => a.ts - b.ts)
		.map((day) => {
			Object.entries(manifestData[day.key] || {}).forEach(([name, app]) => {
				if (name === '_sys' || name === '_system') return;
				day.chars += app.chars || 0;
				day.active += app.time || 0;
			});
			return day;
		});
}

/** The most days in a row that fit. Adjacent dates stay so across a clock change. */
function longestStreak(days, fits) {
	let best = 0;
	let current = 0;
	days.forEach((day, i) => {
		const follows = i > 0 && shiftMetricsDay(day.ts, -1) === days[i - 1].ts;
		current = fits(day) ? (follows ? current : 0) + 1 : 0;
		best = Math.max(best, current);
	});
	return best;
}

// The goal lives as long as the window: a page the macOS host serves as text has
// no storage of its own.
window._goalStore = window._goalStore || { daily_min: 120 };

/** The day the goal is read on: the one chosen, else the last recorded. */
function goalDay(days) {
	return days.find((day) => day.key === currentSelectedDate) || days[days.length - 1] || null;
}

function editGoal() {
	const answer = prompt(_t('ui_apps.goal_prompt'), String(window._goalStore.daily_min));
	const minutes = parseInt(answer || '', 10);
	if (!(minutes > 0 && minutes < DAY_MINUTES)) return;
	window._goalStore.daily_min = minutes;
	renderDashboard();
	// Said only when the goal changes: opening the view reads the card itself.
	setText('kpi-goal-status', $id('kpi-goal-progress').textContent);
}

function renderGoal(days) {
	const goal = window._goalStore.daily_min;
	const day = goalDay(days);
	const done = day ? day.active / MINUTE_MS : 0;
	const share = Math.min(100, (done / goal) * 100);
	setText('kpi-goal-value', `${goal}${NBSP}min`);
	setText('kpi-goal-progress', `${Math.round(done)} / ${goal}${NBSP}min`);
	setText('kpi-goal-status', '');
	setText(
		'kpi-goal-detail',
		share >= 100
			? _t('ui_apps.goal_reached')
			: _t('ui_apps.goal_remaining').replace('{pct}', number_text(100 - share))
	);
	const bar = $id('kpi-goal-bar');
	if (bar) bar.value = share;
	const button = $id('kpi-goal-value');
	if (button && !button._bound) {
		button.addEventListener('click', editGoal);
		button._bound = true;
	}
}

/** The goal, the streaks and the day with the most text. */
function renderRecordsFacts(aggData) {
	const days = recordedDays();
	renderGoal(days);
	[
		['kpi-streak-chars', (day) => day.chars >= STREAK_CHARS, 'ui_apps.kpi_streak_chars'],
		['kpi-streak-focus', (day) => day.active >= STREAK_MS, 'ui_apps.kpi_streak_focus']
	].forEach(([id, fits, words]) => {
		const streak = longestStreak(days, fits);
		setText(id, number_text(streak));
		setText(`${id}-detail`, _t(streak > 0 ? words : 'ui_apps.kpi_never_reached'));
	});
	const best = Object.entries(aggData.rich.by_date).reduce(
		(top, [day, { chars }]) => (chars > (top ? top.chars : 0) ? { day, chars } : top),
		null
	);
	setFact(
		'kpi-rec-day-chars',
		best !== null,
		() => number_text(best.chars),
		() => _t('ui_apps.kpi_day_best').replace('{date}', formatDisplayDate(best.day))
	);
}

/** How much of the time the first applications take. */
function renderAppsFacts(_aggData, apps) {
	const time = sumOf(apps.map((app) => app.timeMs));
	const first = apps.slice(0, 3);
	const share = (part) => percent_text((sumOf(part.map((app) => app.timeMs)) / time) * 100, 0);
	setText('kpi-top-trio-share', time > 0 ? share(first) : NO_FIGURE);
	setText('kpi-top-trio-list', first.map((app) => app.name).join(' · '));
	setFact(
		'kpi-focus-index',
		time > 0,
		() => share(first.slice(0, 1)),
		() => _t('ui_apps.kpi_in_app').replace('{name}', first[0].name)
	);
}

/** The application with the highest rate, among those that count enough. */
function highestRate(aggData, enough, rate) {
	return Object.entries(aggData.apps)
		.filter(([, app]) => enough(app))
		.map(([name, app]) => ({ name, rate: rate(app) }))
		.reduce((top, app) => (!top || app.rate > top.rate ? app : top), null);
}

/** Where the typing goes wrong, and what it is made of. */
function renderTypingFacts(aggData) {
	const { typing, layouts } = aggData.rich;
	const wrong = highestRate(
		aggData,
		(app) => app.chars >= RATED_CHARS,
		(app) => (app.bs_total / app.chars) * 100
	);
	setFact(
		'kpi-tx-error-app',
		wrong !== null,
		() => wrong.name,
		() => answer_fill(_t('ui_apps.kpi_backspace_share'), { share: percent_text(wrong.rate) }),
		_t('ui_apps.kpi_no_enough_typing')
	);
	const slow = highestRate(
		aggData,
		(app) => app.recovery_count >= RATED_CORRECTIONS,
		(app) => app.recovery_sum_ms / app.recovery_count
	);
	setFact(
		'kpi-tx-recovery-app',
		slow !== null,
		() => slow.name,
		() => answer_fill(_t('ui_apps.kpi_on_average'), { duration: duration_text(slow.rate) }),
		_t('ui_apps.kpi_no_enough_errors')
	);
	const layout = topKey(layouts);
	setText('kpi-tx-layouts', number_text(Object.keys(layouts).length));
	setText(
		'kpi-tx-layouts-detail',
		layout ? _t('ui_apps.kpi_top_layout').replace('{name}', layout[0]) : ''
	);
	setText(
		'kpi-tx-autorepeat',
		typing.chars > 0 ? percent_text((typing.auto_repeat_count / typing.chars) * 100) : NO_FIGURE
	);
	setText(
		'kpi-tx-autorepeat-detail',
		typing.auto_repeat_count > 0
			? `${number_text(typing.auto_repeat_count)} ${_t('ui_apps.h2_autorepeat')}`
			: _t('ui_apps.kpi_no_repeat')
	);
}

/** How often the application changes, and what each change costs. */
function renderSwitchesFacts(aggData) {
	const { time, focus_latency: latency } = aggData.rich;
	const switches = countSwitches(aggData);
	setText(
		'kpi-hopping-rate',
		time.focus_ms > 0 ? number_text(switches / (time.focus_ms / MINUTE_MS), 1) : NO_FIGURE
	);
	setText('kpi-depth-mean', switches > 0 ? formatDuration(time.focus_ms / switches) : NO_FIGURE);
	const pivot = topKey(
		Object.fromEntries(
			Object.entries(aggData.apps).map(([name, app]) => [
				name,
				Object.keys(app.switches || {}).length
			])
		)
	);
	setText('kpi-pivot-app', pivot ? pivot[0] : NO_FIGURE);
	setText(
		'kpi-pivot-detail',
		_t(pivot ? 'ui_apps.kpi_towards_apps' : 'ui_apps.kpi_no_switch').replace(
			'{n}',
			pivot ? pivot[1] : ''
		)
	);
	setFact(
		'kpi-tx-focus-lat',
		latency.count > 0,
		() => duration_text(latency.sum_ms / latency.count),
		() => _t('ui_apps.kpi_focus_taken').replace('{n}', number_text(latency.count)),
		_t('ui_apps.kpi_not_measured')
	);
}

/** When the computer rests, and where it is used. */
function renderComputerFacts(aggData) {
	const { time, system } = aggData.rich;
	const rest = time.passive_locked_ms + time.passive_sleep_ms;
	setText('kpi-sys-passive', number_text(time.passive_count));
	setText(
		'kpi-sys-passive-detail',
		time.passive_count > 0
			? _t('ui_apps.kpi_lock_sleep_cumul').replace('{dur}', formatDuration(rest))
			: _t('ui_apps.kpi_no_lock')
	);
	setText(
		'kpi-sys-lock-vs-sleep',
		rest > 0
			? `${formatDuration(time.passive_locked_ms)} / ${formatDuration(time.passive_sleep_ms)}`
			: NO_FIGURE
	);
	setText('kpi-unlocks', number_text(aggData._sys.unlock || 0));
	setText('kpi-sys-night', number_text(system.night_wake_count));
	setText(
		'kpi-sys-night-detail',
		_t(system.night_wake_count > 0 ? 'ui_apps.kpi_night_wakes' : 'ui_apps.kpi_sleep_intact')
	);
	setFact(
		'kpi-sys-awake',
		time.awake_ms > 0,
		() => formatDuration(time.awake_ms),
		() => _t(currentCountAwake ? 'ui_apps.kpi_awake_included' : 'ui_apps.kpi_awake_excluded'),
		_t('ui_apps.kpi_never_active')
	);

	const level = (value) => percent_text(value, 0);
	setFact(
		'kpi-sys-battery',
		system.battery_count > 0,
		() => level(system.battery_sum / system.battery_count),
		() =>
			system.battery_min === null
				? ''
				: `${level(system.battery_min)} → ${level(system.battery_max)}`,
		_t('ui_apps.kpi_no_data')
	);
	setFact(
		'kpi-sys-mute',
		system.audio_muted_ms > 0,
		() => formatDuration(system.audio_muted_ms),
		() => '',
		_t('ui_apps.kpi_no_mute')
	);
	setText('kpi-sys-wifi', number_text(system.wifi_changes));
	setText(
		'kpi-sys-wifi-detail',
		_t(system.wifi_changes > 0 ? 'ui_apps.kpi_wifi_switches' : 'ui_apps.kpi_no_mobility')
	);
	const network = topKey(aggData._sys.wifi);
	setText('kpi-wifi', network ? network[0] : NO_FIGURE);
	const spaces = systemKpiReading(
		system.space_switches,
		(window.metricsUnmeasured || {}).space_switches,
		'ui_apps.kpi_space_switches'
	);
	setText('kpi-sys-spaces', spaces.value);
	setText('kpi-sys-spaces-detail', spaces.detail);
}
