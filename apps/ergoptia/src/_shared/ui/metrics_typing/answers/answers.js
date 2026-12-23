// _shared/ui/metrics_typing/answers/answers.js

/**
 * ==============================================================================
 * MODULE: Answers of the Typing Window
 * DESCRIPTION:
 * Writes the sentence, the figure and the drawing that open each view of the
 * typing metrics (answer_page.js). Every sentence is computed from the filtered
 * data the cards below read, so it follows every filter; none is a fixed claim.
 *
 * FEATURES & RATIONALE:
 * 1. A trend is told only when the first and last thirds of the period differ by
 *    more than a day-to-day variation, else the sentence gives the average.
 * 2. Nothing recorded says so, in the same words on every view.
 * ==============================================================================
 */

const ANSWERS_SAME_SPEED = 1; // Two applications closer than this, in words per minute, are as fast.
const ANSWERS_TOP = 12;
const ANSWERS_EIGHT_FINGERS = [
	'r_pinky',
	'r_ring',
	'r_mid',
	'r_idx',
	'l_idx',
	'l_mid',
	'l_ring',
	'l_pinky'
];
// The streaks above which the wellness signal rises (render_wellness_kpi).
const ANSWERS_STREAK_LIMITS = [6, 12];

/** The speed of the selection, over time. */
function answer_speed() {
	const days = answer_days(day_speed);
	if (!days.length) return answer_nothing();
	const average = app_state.average_wpm;
	const trend = answer_trend(days);
	const unit = _t('ui_typing.answer.speed_unit');
	return {
		title: trend
			? answer_text('speed_trend', {
					before: number_text(trend.before),
					after: number_text(trend.after)
				})
			: answer_text('speed_steady', { value: number_text(average) }),
		note: trend ? answer_text('trend_note') : '',
		figure: number_text(average, 1),
		unit,
		draw: answer_line(days, _t('ui_typing.h3_speed'), unit, (value) => number_text(value, 1))
	};
}

/** The speed in each application, the fastest first. */
function answer_speed_apps() {
	const apps = _apps_data
		.filter(({ cpm }) => cpm > 0)
		.map(({ name, cpm }) => ({ name, value: cpm / 5 }))
		.sort((a, b) => b.value - a.value);
	if (apps.length < 2) return answer_speed();
	const [first, second] = apps;
	const near = first.value - second.value < ANSWERS_SAME_SPEED;
	const unit = answer_text('speed_in', { app: first.name });
	return {
		title: near
			? answer_text('speed_near', { app: first.name, other: second.name })
			: answer_text('speed_app', { app: first.name }),
		figure: number_text(first.value, 1),
		unit,
		draw: answer_columns(
			apps.slice(0, ANSWERS_TOP),
			_t('ui_typing.h3_speed'),
			[_t('ui_typing.answer.app'), _t('ui_typing.unit_mpm')],
			(value) => number_text(value, 1),
			{ every: true, axis: (value) => number_text(value) }
		)
	};
}

/** The share of right keys, over time. */
function answer_errors() {
	const days = answer_days(day_precision);
	if (!days.length) return answer_nothing();
	const typed = Object.values(app_state.time_series).reduce(
		(sum, day) => {
			const share = day_precision(day);
			return share === null
				? sum
				: { keys: sum.keys + day.daily_chars, right: sum.right + share * day.daily_chars };
		},
		{ keys: 0, right: 0 }
	);
	const average = typed.right / typed.keys;
	const trend = answer_trend(days);
	return {
		title: answer_text('errors', { count: number_text(100 - average, 1) }),
		note: trend
			? answer_text('errors_trend', {
					before: number_text(100 - trend.before, 1),
					after: number_text(100 - trend.after, 1)
				})
			: '',
		figure: percent_text(average),
		unit: _t('ui_typing.answer.errors_unit'),
		draw: answer_line(
			days,
			_t('ui_typing.h3_precision'),
			_t('ui_typing.answer.errors_unit'),
			percent_text
		)
	};
}

/** The day with the most characters, among the selected ones. */
function answer_records() {
	const days = answer_days((day) => day.raw_chars || null);
	if (!days.length) return answer_nothing();
	const best = days.reduce((top, each) => (each.value > top.value ? each : top));
	return {
		title: answer_text('records', {
			day: answer_date(best.day, { day: 'numeric', month: 'long' })
		}),
		figure: answer_count(best.value),
		unit: _t('ui_typing.answer.records_unit'),
		draw: answer_columns(
			days.map(({ day, value }) => ({ name: answer_date(day), value })),
			_t('ui_typing.answer.records_chart'),
			[_t('ui_typing.answer.day'), _t('ui_typing.col_chars')],
			answer_count,
			{ ordered: true }
		)
	};
}

/** The hours at which the typing falls. */
function answer_rhythm() {
	const hours = Object.entries(app_state.hourly_series)
		.map(([hour, { c }]) => ({ hour: Number(hour), value: c || 0 }))
		.sort((a, b) => a.hour - b.hour);
	const best = hours.reduce((top, each) => (each.value > top.value ? each : top));
	if (!best.value) return answer_nothing();
	const name = (hour) =>
		locale_formatter(Intl.DateTimeFormat, { hour: 'numeric', timeZone: 'UTC' }).format(
			new Date(hour * 3600000)
		);
	const total = hours.reduce((sum, { value }) => sum + value, 0);
	const first = hours.findIndex(({ value }) => value > 0);
	const last = hours.length - 1 - [...hours].reverse().findIndex(({ value }) => value > 0);
	return {
		title: answer_text('rhythm', { hour: name(best.hour), next: name((best.hour + 1) % 24) }),
		figure: percent_text((best.value / total) * 100, 0),
		unit: _t('ui_typing.answer.rhythm_unit'),
		draw: answer_columns(
			hours.slice(first, last + 1).map(({ hour, value }) => ({ name: name(hour), value })),
			_t('ui_typing.answer.rhythm_chart'),
			[_t('ui_typing.answer.hour'), _t('ui_typing.col_chars')],
			answer_count,
			{ ordered: true }
		)
	};
}

/** The sessions, and the applications they were in. */
function answer_sessions() {
	const apps = {};
	let active_ms = 0;
	_foreach_filtered_app((app, _day, name) => {
		apps[name] = (apps[name] || 0) + (app.session_count_total || 0);
		active_ms += app.session_total_active_ms || 0;
	});
	const points = Object.entries(apps)
		.map(([name, value]) => ({ name, value }))
		.filter(({ value }) => value > 0)
		.sort((a, b) => b.value - a.value);
	const count = points.reduce((sum, { value }) => sum + value, 0);
	if (!count) return answer_nothing();
	return {
		title: answer_text('sessions', { duration: duration_text(active_ms / count) }),
		figure: answer_count(count),
		unit: _t('ui_typing.unit_sessions'),
		draw: answer_columns(
			points.slice(0, ANSWERS_TOP),
			_t('ui_typing.h2_sessions'),
			[_t('ui_typing.answer.app'), _t('ui_typing.unit_sessions')],
			answer_count,
			{ every: true }
		)
	};
}

/** The most frequent entries of an n-gram dictionary. */
function answer_top(dictionary, keep) {
	return Object.entries(dictionary || {})
		.map(([name, item]) => ({ name, value: item.count || 0 }))
		.filter(({ name, value }) => value > 0 && keep(name))
		.sort((a, b) => b.value - a.value);
}

const answer_is_letter = (name) => /^\p{L}$/u.test(name);

/** The most typed letter, or word. */
function answer_most_typed(entries, sentence, unit, head) {
	if (!entries.length) return answer_nothing();
	const total = entries.reduce((sum, { value }) => sum + value, 0);
	return {
		title: answer_text(sentence, { name: entries[0].name }),
		figure: percent_text((entries[0].value / total) * 100),
		unit: _t(`ui_typing.answer.${unit}`),
		draw: answer_columns(
			entries.slice(0, ANSWERS_TOP),
			_t(`ui_typing.answer.${unit}_chart`),
			[head, _t('ui_typing.answer.times')],
			answer_count
		)
	};
}

/** A key or a sequence as plain words: « a », « Espace », « e␣d ». */
function answer_key_name(key) {
	if (app_state.current_tab === 'kc') return window.keycode_layout[key] || key;
	if (key === ' ') return _t('key_name.space');
	return key_tokens(key)
		.map((token) => (token === ' ' ? '␣' : (CONTROL_KEY_SYMBOLS[token.toLowerCase()] ?? token)))
		.join('');
}

/** The head of the table on screen, whichever is chosen. */
function answer_table() {
	const rows = app_state.rendered_list.filter(({ count }) => count > 0);
	if (!rows.length) return answer_nothing();
	const total = rows.reduce((sum, { count }) => sum + count, 0);
	const points = rows
		.sort((a, b) => b.count - a.count)
		.slice(0, ANSWERS_TOP)
		.map(({ key, count }) => ({ name: answer_key_name(key), value: count }));
	const table = _t(document.getElementById(`tab_${app_state.current_tab}`).dataset.i18n);
	return {
		title: answer_text('tables', { name: points[0].name }),
		figure: percent_text((points[0].value / total) * 100),
		unit: answer_text('tables_unit', { table }),
		draw: answer_columns(points, table, [table, _t('ui_typing.answer.times')], answer_count)
	};
}

/** The finger that types the most, against an even share. */
function answer_load() {
	const usage = {};
	_dist_data.forEach(({ finger, usage_pct }) => (usage[finger] = usage_pct));
	const points = ANSWERS_EIGHT_FINGERS.map((finger) => ({
		name: finger_full_name(finger),
		value: usage[finger] || 0
	}));
	const total = points.reduce((sum, { value }) => sum + value, 0);
	if (!total) return answer_nothing();
	const most = points.reduce((top, each) => (each.value > top.value ? each : top));
	return {
		title: answer_text('load', { finger: most.name }),
		note: answer_text('load_note', { share: percent_text(total / 8) }),
		figure: percent_text(most.value),
		unit: _t('ui_typing.answer.load_unit'),
		draw: answer_columns(
			points,
			_t('ui_typing.answer.load_chart'),
			[_t('ui_typing.sfb_table_finger'), _t('ui_typing.answer.load_unit')],
			percent_text,
			{
				every: true,
				axis: (value) => percent_text(value, 0),
				target: { name: '', values: points.map(() => total / 8) }
			}
		)
	};
}

/** The pairs one finger types twice in a row. */
function answer_sequences() {
	const share = app_state.sfb_share;
	if (share === null) return answer_nothing();
	const same = _sfb_data
		.map(({ pair, count }) => ({ name: pair, value: count }))
		.sort((a, b) => b.value - a.value);
	return {
		title: answer_text('sequences', { count: number_text(share, 1) }),
		note: same.length ? answer_text('sequences_note', { pair: same[0].name }) : '',
		figure: percent_text(share),
		unit: _t('ui_typing.answer.sequences_unit'),
		draw: same.length
			? answer_columns(
					same.slice(0, ANSWERS_TOP),
					_t('ui_typing.answer.sequences_chart'),
					[_t('ui_typing.sfb_table_pair'), _t('ui_typing.answer.times')],
					answer_count
				)
			: undefined
	};
}

/** The wellness signal, and the two streaks it watches against their limits. */
function answer_health() {
	const signal = document.getElementById('wellness_val').textContent.trim();
	const streaks = [0, 0];
	_foreach_filtered_app((app) => {
		streaks[0] = Math.max(streaks[0], app.same_finger_streak_max || 0);
		streaks[1] = Math.max(streaks[1], app.same_hand_streak_max || 0);
	});
	if (!streaks[1]) return answer_nothing();
	return {
		title: answer_text('health', { signal }),
		note: answer_text('health_note'),
		draw: answer_columns(
			[
				{ name: _t('ui_typing.lbl_same_finger_streak'), value: streaks[0] },
				{ name: _t('ui_typing.lbl_same_hand_streak'), value: streaks[1] }
			],
			answer_text('health_note'),
			[_t('ui_typing.answer.signal'), _t('ui_typing.unit_keyspressed')],
			answer_count,
			{ every: true, target: { name: '', values: ANSWERS_STREAK_LIMITS } }
		)
	};
}

/** Characters written by the shortcuts and the AI, day by day, less what triggered them. */
const answer_saved_day = (day) =>
	Math.max(0, (day.hs_chars || 0) - (day.hs_input_chars || 0)) +
	Math.max(0, (day.llm_chars || 0) - (day.llm_input_chars || 0));

/** The time saved. */
function answer_gains() {
	const days = answer_days(answer_saved_day);
	const saved = days.reduce((sum, { value }) => sum + value, 0);
	const written = Object.values(app_state.time_series).reduce((sum, { chars }) => sum + chars, 0);
	if (!saved) return answer_nothing();
	return {
		title: answer_text('gains', {
			duration: document.getElementById('roi_time_saved').textContent.trim()
		}),
		note: answer_text('gains_note'),
		figure: percent_text((saved / written) * 100),
		unit: _t('ui_typing.answer.gains_unit'),
		draw: answer_columns(
			days.map(({ day, value }) => ({ name: answer_date(day), value })),
			_t('ui_typing.unit_chars_saved'),
			[_t('ui_typing.answer.day'), _t('ui_typing.unit_chars_saved')],
			answer_count,
			{ ordered: true }
		)
	};
}

/** The share of the text one source wrote, day by day. */
function answer_source(source, used, unit) {
	const days = answer_days((day) =>
		day.chars > 0 ? (day[`${source}_chars`] / day.chars) * 100 : null
	);
	const total = Object.values(app_state.time_series).reduce(
		(sum, day) => ({ all: sum.all + day.chars, own: sum.own + day[`${source}_chars`] }),
		{ all: 0, own: 0 }
	);
	if (!total.own) return answer_nothing();
	return {
		title: answer_text(source, { share: percent_text((total.own / total.all) * 100) }),
		figure: document.getElementById(used).textContent.replace(unit, '').trim(),
		unit,
		draw: answer_line(
			days,
			_t(`ui_typing.answer.${source}_chart`),
			_t(`ui_typing.answer.${source}_chart`),
			percent_text
		)
	};
}

/** The months that hold data, whatever the period chosen: this view is the store's. */
function answer_store() {
	const months = {};
	Object.keys(window.metrics_manifest || {}).forEach((day) => {
		if (/^\d{4}-\d{2}-\d{2}$/.test(day))
			months[day.slice(0, 7)] = (months[day.slice(0, 7)] || 0) + 1;
	});
	const names = Object.keys(months).sort();
	if (!names.length) return answer_nothing();
	return {
		title: answer_text('store', {
			since: answer_date(`${names[0]}-01`, { month: 'long', year: 'numeric' })
		}),
		figure: answer_count(Object.values(months).reduce((sum, value) => sum + value, 0)),
		unit: _t('ui_typing.answer.store_unit'),
		draw: answer_columns(
			names.map((month) => ({
				name: answer_date(`${month}-01`, { month: 'short' }),
				value: months[month]
			})),
			_t('ui_typing.answer.store_chart'),
			[_t('ui_typing.answer.month'), _t('ui_typing.answer.store_unit')],
			answer_count,
			{ every: true, ordered: true }
		)
	};
}

const TYPING_ANSWERS = {
	overview: answer_speed,
	records: answer_records,
	speed: answer_speed_apps,
	errors: answer_errors,
	rhythm: answer_rhythm,
	sessions: answer_sessions,
	keyboard: () =>
		answer_most_typed(
			answer_top(app_state.data.c, answer_is_letter),
			'keyboard',
			'keyboard_unit',
			_t('ui_typing.answer.key')
		),
	load: answer_load,
	sequences: answer_sequences,
	health: answer_health,
	gains: answer_gains,
	hotstrings: () => answer_source('hs', 'hs_val', _t('ui_typing.unit_activations')),
	ai: () => answer_source('llm', 'llm_val', _t('ui_typing.unit_activations')),
	tables: answer_table,
	words: () =>
		answer_most_typed(
			answer_top(app_state.data.w, (name) => /\p{L}/u.test(name)),
			'words',
			'words_unit',
			_t('ui_typing.answer.word')
		),
	store: answer_store
};

/** The answer of a view, or null while its data has not landed. */
function typing_answer(view) {
	const build = TYPING_ANSWERS[view];
	if (!build) throw new Error(`answers.js: no answer for the view ${view}`);
	return app_state.data && app_state.time_series ? build() : null;
}

// The summaries of the overview: each opens the view that holds the detail.
const ANSWER_LEADS = [
	['errors', 'orange'],
	['gains', 'violet'],
	['load', 'red']
];

/** Writes the overview's summaries, from the very answers of the views they open. */
function render_answer_leads() {
	const list = document.getElementById('answer_leads');
	if (!list || typeof show_typing_view !== 'function') return;
	const items = ANSWER_LEADS.map(([view, hue]) => ({ view, hue, ...typing_answer(view) }));
	const html = items
		.map(
			({ view, hue, title, figure, unit }) =>
				`<li class="subject-${hue}"><button type="button" onclick="show_typing_view('${view}')">` +
				(figure ? `<strong>${escape_html(figure)}</strong> ${escape_html(unit)}` : '') +
				`<small>${escape_html(title)}</small></button></li>`
		)
		.join('');
	if (list.innerHTML !== html) list.innerHTML = html;
}
