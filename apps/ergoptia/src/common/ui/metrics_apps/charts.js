// common/ui/metrics_apps/charts.js

/**
 * ==============================================================================
 * MODULE: Drawings of the Screen-Time Window
 * DESCRIPTION:
 * Draws the charts, the maps and the tables of the cards, from the projection of
 * the current filters (state.js).
 *
 * FEATURES & RATIONALE:
 * 1. Drawn as SVG markup in the hue of the view: no chart library to load, and a
 *    change of appearance needs no redraw.
 * 2. Every drawing gives its values as text, as a table or a list one click away
 *    (WCAG 1.1.1, 1.4.13).
 * ==============================================================================
 */

const CARD_HEIGHT = 190;
const CARD_WIDTH = 600; // A card not laid out yet is drawn at this width.
// Beyond these, the applications and the types of a chart are gathered.
const NAMED_PARTS = 4;
const HOURS_OF_DAY = Array.from({ length: 24 }, (_, hour) => String(hour).padStart(2, '0'));

/** An hour as the interface language writes it: « 14 h », « 2 PM ». */
function hourName(hour) {
	// Never cut at the end of a line: « 10 h » is one word.
	return locale_formatter(Intl.DateTimeFormat, { hour: 'numeric', timeZone: 'UTC' })
		.format(new Date(hour * HOUR_MS))
		.replace(/\s/g, NBSP);
}

/**
 * Writes a chart into its card, drawn for the card's width; the values a reader
 * opened stay open.
 * @param {string} id
 * @param {function({width: number, height: number}): string} draw - Its markup.
 */
function drawCard(id, draw) {
	const card = $id(id);
	if (!card) return;
	const values = card.querySelector ? card.querySelector('details') : null;
	const open = Boolean(values && values.open);
	card.innerHTML = draw({ width: card.clientWidth || CARD_WIDTH, height: CARD_HEIGHT });
	if (open && card.querySelector('details')) card.querySelector('details').open = true;
}

/** A card whose drawing would be empty says so. */
function emptyCard(id, key) {
	const card = $id(id);
	if (card) card.innerHTML = `<p class="chart-empty">${escapeHtml(_t(key))}</p>`;
}

/** The days of the selection, oldest first. */
function selectedDays(aggData) {
	const days = aggData.rich.by_date;
	const keys = Object.keys(days).sort();
	const name = answer_day_names(keys);
	return keys.map((key) => ({ key, name: name(key), ...days[key] }));
}

/**
 * The names that hold the most, the rest gathered under one name.
 * @param {Object<string, number>} totals
 * @returns {{names: string[], place: function(string): number}} `place` gives
 *     the part a name belongs to.
 */
function gatherParts(totals) {
	const ranked = Object.entries(totals)
		.filter(([, value]) => value > 0)
		.sort((a, b) => b[1] - a[1])
		.map(([name]) => name);
	const named = ranked.length > NAMED_PARTS + 1 ? ranked.slice(0, NAMED_PARTS) : ranked;
	const names = named.length < ranked.length ? [...named, _t('ui_apps.others')] : named;
	return {
		names,
		place: (name) => (named.includes(name) ? named.indexOf(name) : names.length - 1)
	};
}

/** The values of one column of a stacked chart, by part. */
function partValues(parts, totals) {
	const values = parts.names.map(() => 0);
	Object.entries(totals || {}).forEach(([name, value]) => {
		if (value > 0) values[parts.place(name)] += value;
	});
	return values;
}

/** Columns made of parts, their values durations. */
function drawTimeByPart(id, label, first, columns, parts) {
	const scale = durationScale(columns.map(({ values }) => sumOf(values)));
	drawCard(id, (size) =>
		CardCharts.stacked(
			{
				id: `${id}_values`,
				label,
				valuesLabel: _t('common.chart_values'),
				head: [first, ...parts.names],
				points: columns.map(({ name, values }) => ({ name, values: values.map(scale.of) })),
				format: scale.format,
				axis: scale.axis
			},
			size
		)
	);
}

// ====================================
// ====================================
// ======= 1/ Day by day ==============
// ====================================
// ====================================

/** The screen time by type of application: its share, then its days or hours. */
function renderTypes(aggData) {
	const totals = Object.create(null);
	Object.entries(aggData.rich.by_category).forEach(([name, type]) => (totals[name] = type.time_ms));
	const parts = gatherParts(totals);
	if (!parts.names.length) {
		emptyCard('types_chart', 'ui_apps.empty_period');
		emptyCard('timeline_stacked_chart', 'ui_apps.empty_period');
		return;
	}
	const shares = partValues(parts, totals);
	drawCard('types_chart', () =>
		AnswerCharts.donut({
			...answer_chart(
				_t('ui_apps.chart_time_by_cat'),
				[_t('ui_apps.col_category'), _t('ui_apps.col_duration')],
				parts.names.map((name, i) => ({ name, value: shares[i] })),
				formatDuration
			),
			share: (share) => percent_text(share * 100, 0)
		})
	);
	const byHour = currentPeriod === 'day';
	const names = Object.keys(aggData.timeline).sort();
	const dayName = answer_day_names(names);
	drawTimeByPart(
		'timeline_stacked_chart',
		_t('ui_apps.chart_cat_evolution'),
		_t(byHour ? 'ui_typing.answer.hour' : 'ui_apps.col_day'),
		names.map((name) => ({
			name: byHour ? hourName(Number(name)) : dayName(name),
			values: partValues(parts, aggData.timeline[name])
		})),
		parts
	);
}

/** One column per day, their values plain numbers. */
function drawDays(id, label, unit, days, value, format, more = {}) {
	const chart = answer_chart(
		label,
		[_t('ui_apps.col_day'), unit],
		days.map((day) => ({ name: day.name, value: value(day) })),
		format,
		{ ordered: true, ...more }
	);
	drawCard(id, (size) => AnswerCharts.columns(chart, size));
}

/**
 * What the selection holds day by day: the text typed, the share of the time
 * spent typing, the hours of the first and last keys. One day alone has none.
 */
function renderDailyTrajectories(aggData) {
	const days = selectedDays(aggData);
	document.querySelectorAll('.by-day').forEach((card) => (card.hidden = days.length < 2));
	if (days.length < 2) return;
	drawDays(
		'daily_trio_chart',
		_t('ui_typing.answer.records_chart'),
		_t('ui_apps.col_chars'),
		days,
		(day) => day.chars,
		answer_count
	);
	drawDays(
		'daily_active_ratio_chart',
		_t('ui_apps.col_typing_pct'),
		_t('ui_apps.col_typing_pct'),
		days,
		(day) => (day.time_ms > 0 ? (day.active_ms / day.time_ms) * 100 : 0),
		(value) => percent_text(value),
		{ axis: (value) => percent_text(value, 0) }
	);
	const typed = days.filter((day) => day.first_min !== null);
	if (!typed.length) {
		emptyCard('daily_bounds_chart', 'ui_apps.kpi_no_keystrokes');
		return;
	}
	drawCard('daily_bounds_chart', (size) =>
		CardCharts.spans(
			{
				id: 'daily_bounds_values',
				label: _t('ui_apps.chart_wake_sleep'),
				valuesLabel: _t('common.chart_values'),
				head: [_t('ui_apps.col_day'), _t('ui_apps.ds_first_key'), _t('ui_apps.ds_last_key')],
				points: typed.map((day) => ({
					name: day.name,
					values: [day.first_min, day.last_min]
				})),
				bounds: [0, DAY_MINUTES],
				ticks: [0, 6, 12, 18, 24].map((hour) => hour * 60),
				format: clockText,
				axis: clockText
			},
			size
		)
	);
}

// ====================================
// ====================================
// ======= 2/ Hour by hour ============
// ====================================
// ====================================

// What the calendar and the week count: the characters, or the time.
const mapModes = { calendar: 'chars', week: 'chars' };

/** Writes what a cell of a map counts. */
function mapCount(mode, value) {
	if (mode === 'time') return value > 0 ? formatDuration(value) : '0';
	return `${number_text(value)} ${_t('ui_apps.col_chars')}`;
}

/** The two things a map can count, as two buttons; the chosen one reads as pressed. */
function mapChoices(map) {
	const choice = (mode, key) =>
		`<button type="button" class="filter-btn${mapModes[map] === mode ? ' active' : ''}" aria-pressed="${mapModes[map] === mode}" onclick="setMapMode('${map}', '${mode}')">${escapeHtml(_t(key))}</button>`;
	return `<p class="mode-group">${choice('time', 'ui_apps.btn_mode_time')}${choice('chars', 'ui_apps.btn_mode_chars')}</p>`;
}

window.setMapMode = function (map, mode) {
	mapModes[map] = mode === 'time' ? 'time' : 'chars';
	if (map === 'calendar') renderActivityCalendar();
	else renderHourWeekdayHeatmap(window._lastAggData);
	const chosen = document.querySelector(
		`#${map === 'calendar' ? 'activity_calendar' : 'hour_weekday_heatmap'}_container [aria-pressed="true"]`
	);
	if (chosen) chosen.focus();
};

/** The hours of the seven weekdays: where the activity gathers in a week. */
function renderHourWeekdayHeatmap(aggData) {
	const container = document.getElementById('hour_weekday_heatmap_container');
	if (!container) return;
	const mode = mapModes.week;
	const matrix = weekday_names().map((_, day) =>
		HOURS_OF_DAY.map((hour) => {
			const cell = aggData.rich.hour_weekday[`${hour}|${day}`];
			return cell ? (mode === 'time' ? cell.time_ms : cell.chars) : 0;
		})
	);
	write_map(
		container,
		{
			id: 'hour_weekday',
			title: _t('ui_apps.chart_hour_weekday'),
			actions: mapChoices('week')
		},
		draw_week_hours(matrix, (value) => mapCount(mode, value))
	);
}

/** The last twelve months, whatever the period: a square per day. */
function renderActivityCalendar() {
	const container = document.getElementById('activity_calendar_container');
	if (!container) return;
	const mode = mapModes.calendar;
	const byDay = {};
	Object.entries(manifestData || {}).forEach(([day, apps]) => {
		Object.entries(apps || {}).forEach(([name, app]) => {
			if (name === '_sys' || name === '_system') return;
			byDay[day] = (byDay[day] || 0) + (mode === 'time' ? screenTimeOf(app) : app.chars || 0);
		});
	});
	write_map(
		container,
		{
			id: 'activity_calendar',
			title: _t('ui_apps.chart_activity_cal'),
			actions: mapChoices('calendar')
		},
		draw_calendar(byDay, (value) => mapCount(mode, value))
	);
	show_latest_weeks(container);
}

/** One day hour by hour, each column made of its applications. */
function renderDayTimeline(aggData) {
	const id = 'day_timeline_container';
	const { date, rows } = aggData.rich.timeline_day;
	if (!date) {
		emptyCard(id, 'ui_apps.empty_day');
		return;
	}
	const totals = Object.create(null);
	const hours = HOURS_OF_DAY.map(() => Object.create(null));
	rows.forEach(({ app, hour, ms }) => {
		const slot = hours[Number(hour)];
		if (!slot) return;
		totals[app] = (totals[app] || 0) + ms;
		slot[app] = (slot[app] || 0) + ms;
	});
	const parts = gatherParts(totals);
	const caption = `${_t('ui_apps.col_day')} : ${formatDisplayDate(date)}`;
	if (!parts.names.length) {
		const card = $id(id);
		if (card) card.innerHTML = `<p class="chart-empty">${escapeHtml(caption)}</p>`;
		return;
	}
	drawTimeByPart(
		id,
		`${_t('ui_apps.chart_annotated_strip')}. ${caption}`,
		_t('ui_typing.answer.hour'),
		hours.map((slot, hour) => ({ name: hourName(hour), values: partValues(parts, slot) })),
		parts
	);
	const card = $id(id);
	if (card) card.innerHTML = `<p class="chart-caption">${escapeHtml(caption)}</p>${card.innerHTML}`;
}

// The number of a type is written in a square only while the squares are few.
const RIBBON_NUMBERED_DAYS = 31;
// A square's tint by the share of its hour used. The fifth step of the maps is
// left out: neither a dark nor a light number reads at 7:1 on it.
const RIBBON_TINTS = ['heat-none', 'heat-1', 'heat-2', 'heat-3', 'heat-4', 'heat-6'];

/** Every day of the selection hour by hour: how long, and in what type mostly. */
function renderRibbon(aggData) {
	const container = document.getElementById('ribbon_container');
	if (!container) return;
	const days = Object.keys(aggData.rich.ribbon).sort();
	if (!days.length) {
		emptyCard('ribbon_container', 'ui_apps.empty_activity');
		return;
	}
	const WIDE = 24;
	const HIGH = 20;
	const GAP = 2;
	const TOP = 18;
	const LEFT = 78;
	const names = weekday_names();
	const leaders = {};
	const cells = [];
	days.forEach((day, row) => {
		const date = new Date(parseDateKey(day));
		const label = `${names[(date.getUTCDay() + 6) % 7]} ${formatDisplayDate(day).slice(0, 5)}`;
		HOURS_OF_DAY.forEach((hour, column) => {
			const types = aggData.rich.ribbon[day][hour] || {};
			const lead = topKey(types);
			if (lead) leaders[lead[0]] = (leaders[lead[0]] || 0) + lead[1];
			cells.push({
				row,
				column,
				label,
				hour,
				total: sumOf(Object.values(types)),
				type: lead ? lead[0] : null
			});
		});
	});
	const types = Object.keys(leaders).sort((a, b) => leaders[b] - leaders[a]);
	const numbered = days.length <= RIBBON_NUMBERED_DAYS;
	const tips = [];
	let marks = '';
	for (let hour = 0; hour < 24; hour += 3)
		marks += map_label(
			LEFT + hour * (WIDE + GAP) + WIDE / 2,
			TOP - 6,
			`${HOURS_OF_DAY[hour]}h`,
			'middle'
		);
	cells.forEach(({ row, column, label, hour, total, type }) => {
		const x = LEFT + column * (WIDE + GAP);
		const y = TOP + row * (HIGH + GAP);
		const words = type
			? `${label} · ${hour}h — ${type} (${formatDuration(total)})`
			: `${label} · ${hour}h — 0`;
		tips.push(words);
		if (column === 0) marks += map_label(0, y + HIGH - 6, label);
		const tint = RIBBON_TINTS[Math.ceil(Math.min(1, total / HOUR_MS) * (RIBBON_TINTS.length - 1))];
		marks += map_cell(x, y, WIDE, HIGH, tint, words);
		if (type && numbered)
			marks += `<text class="on-${tint}" x="${x + WIDE / 2}" y="${y + HIGH - 6}" text-anchor="middle">${types.indexOf(type) + 1}</text>`;
	});
	write_map(
		container,
		{
			id: 'ribbon',
			title: _t('ui_apps.chart_day_strip'),
			note: numbered ? types.map((type, i) => `${i + 1} ${type}`).join(' · ') : ''
		},
		{
			width: LEFT + 24 * (WIDE + GAP),
			height: TOP + days.length * (HIGH + GAP),
			marks,
			tips
		}
	);
}

// ====================================
// ====================================
// ======= 3/ Sessions, records =======
// ====================================
// ====================================

const BOXPLOT_FEWEST = 4;
const BOXPLOT_APPS = 10;

/** The value under which a share of a sorted series falls. */
function quantile(sorted, share) {
	const place = (sorted.length - 1) * share;
	const below = Math.floor(place);
	const above = Math.min(sorted.length - 1, below + 1);
	return sorted[below] + (sorted[above] - sorted[below]) * (place - below);
}

/** How long the sessions last in each application, as boxes: half of them inside. */
function renderSessionBoxplots(aggData) {
	const container = document.getElementById('session_boxplot_container');
	if (!container) return;
	const rows = Object.entries(aggData.apps)
		.map(([name, app]) => ({
			name,
			time: app.time_ms,
			sessions: (app.session_durations || []).filter((ms) => ms > 0).sort((a, b) => a - b)
		}))
		.filter(({ sessions }) => sessions.length >= BOXPLOT_FEWEST)
		.sort((a, b) => b.time - a.time)
		.slice(0, BOXPLOT_APPS);
	if (!rows.length) {
		emptyCard('session_boxplot_container', 'ui_apps.empty_boxplot');
		return;
	}
	const ROW = 36;
	const LEFT = 160;
	const WIDTH = 760;
	const longest = Math.max(...rows.map(({ sessions }) => sessions[sessions.length - 1]));
	const x = (ms) => LEFT + (ms / longest) * (WIDTH - LEFT - 4);
	const tips = [];
	const marks = rows
		.map(({ name, sessions }, row) => {
			const [low, middle, high] = [0.25, 0.5, 0.75].map((share) => quantile(sessions, share));
			const y = row * ROW + ROW / 2;
			const words = `${name} — ${_t('ui_apps.boxplot_tip')
				.replace('{n}', sessions.length)
				.replace('{med}', formatDuration(middle))
				.replace('{q1}', formatDuration(low))
				.replace('{q3}', formatDuration(high))}`;
			tips.push(words);
			const stroke = (from, to, top, bottom, kind = '') =>
				`<line${kind} x1="${x(from)}" x2="${x(to)}" y1="${y + top}" y2="${y + bottom}"/>`;
			const [first, last] = [sessions[0], sessions[sessions.length - 1]];
			return (
				map_label(LEFT - 10, y + 4, name, 'end') +
				stroke(first, last, 0, 0) +
				stroke(first, first, -6, 6) +
				stroke(last, last, -6, 6) +
				`<rect class="tint-3" x="${x(low)}" y="${y - 10}" width="${Math.max(2, x(high) - x(low))}" height="20" rx="3"/>` +
				stroke(middle, middle, -12, 12, ' class="strong"') +
				`<rect class="tip-area" x="${LEFT}" y="${y - ROW / 2}" width="${WIDTH - LEFT}" height="${ROW}"><title>${escapeHtml(words)}</title></rect>`
			);
		})
		.join('');
	const values = window.ErgoptiChartValues.markup('session_boxplot_values', tips);
	container.innerHTML =
		`<svg class="box-plot" role="img" aria-label="${escapeHtml(_t('ui_apps.chart_session_durations'))}"${values.attribute} viewBox="0 0 ${WIDTH} ${rows.length * ROW}">${marks}</svg>${values.html}` +
		`<p class="chart-caption">${escapeHtml(_t('ui_apps.boxplot_scale').replace('{max}', formatDuration(longest)))}</p>`;
}

/**
 * Writes the rows of a table, or one line that says why it has none.
 * @param {string} id - The table's body.
 * @param {string[][]} rows - The cells' markup.
 * @param {number} texts - How many first columns hold text; the others, figures.
 * @param {string} empty - The key of the sentence of an empty table.
 */
function writeRows(id, rows, texts, empty) {
	const body = document.getElementById(id);
	if (!body) return;
	body.innerHTML = rows.length
		? rows
				.map(
					(cells) =>
						`<tr>${cells.map((cell, i) => `<td${i < texts ? '' : ' class="num"'}>${cell}</td>`).join('')}</tr>`
				)
				.join('')
		: `<tr><td colspan="8" class="chart-empty">${escapeHtml(_t(empty))}</td></tr>`;
}

const TABLE_ROWS = 30;
const TOP_DAYS = 20;

/** The days with the most text, with what else they hold. */
function renderTopDaysTable(aggData) {
	const days = Object.entries(aggData.rich.by_date)
		.map(([date, day]) => ({ date, ...day }))
		.sort((a, b) => (b.chars || 0) - (a.chars || 0))
		.slice(0, TOP_DAYS);
	writeRows(
		'top_days_tbody',
		days.map((day) => [
			escapeHtml(formatDisplayDate(day.date)),
			number_text(day.chars || 0),
			formatDuration(day.time_ms),
			escapeHtml(day.switches || 0),
			number_text(day.sessions || 0)
		]),
		1,
		'ui_apps.empty_days'
	);
}

/** The longest session of each application and day, the longest first. */
function renderTopSessionsTable(aggData) {
	// Sort a copy: the cached projection belongs to all dashboard consumers.
	const rows = [...(aggData || getAggregatedData()).rich.sessions.rows]
		.sort((a, b) => b.ms - a.ms)
		.slice(0, TABLE_ROWS);
	writeRows(
		'top_sessions_tbody',
		rows.map((row) => [
			escapeHtml(formatDisplayDate(row.date)),
			escapeHtml(row.app),
			formatDuration(row.ms),
			number_text(row.chars)
		]),
		2,
		'ui_apps.empty_sessions'
	);
}

// ====================================
// ====================================
// ======= 4/ Applications ============
// ====================================
// ====================================

/** The application's icon, when its host gives one. */
function appIcon(name) {
	const icon = Object.prototype.hasOwnProperty.call(appIcons, name) ? appIcons[name] : '';
	return icon ? `<img class="app-icon" src="${escapeHtml(icon)}" alt="" />` : '';
}

/** One row per application; its name opens the drill-down, its type the editor. */
function renderAppsTable(_aggData, apps) {
	const body = $id('apps-tbody');
	if (!body) return;
	body.innerHTML = apps.length
		? ''
		: `<tr><td colspan="11" class="chart-empty">${escapeHtml(_t('ui_apps.empty_period'))}</td></tr>`;
	const shown = (value, write) => (value ? write(value) : NO_FIGURE);
	apps.forEach((app) => {
		const row = document.createElement('tr');
		// A function: a « $ » of the name is no replacement pattern.
		row.title = _t('ui_apps.row_tooltip').replace('{name}', () => app.name);
		const cell = (className, text) => {
			const td = document.createElement('td');
			td.className = className;
			td.textContent = text;
			row.appendChild(td);
			return td;
		};
		// The keyboard reaches the drill-down and the type editor through buttons
		// (WCAG 2.1.1); their clicks reach the row's and the cell's handlers.
		cell('app-name-cell', '').innerHTML =
			`<button type="button" class="app-cell-btn app-name-btn">${appIcon(app.name)}${escapeHtml(app.name)}</button>`;
		const type = cell('app-cat-cell', '');
		type.innerHTML = `<button type="button" class="app-cell-btn app-cat-btn" title="${escapeHtml(_t('ui_apps.cat_edit_tooltip'))}">${escapeHtml(app.category)} ✎</button>`;
		type.addEventListener('click', (event) => {
			event.stopPropagation();
			postBridge({ action: 'edit', app: app.name, cat: app.category, score: app.score });
		});
		cell('app-time-cell num', formatDuration(app.timeMs));
		cell('num', percent_text(app.typingShare));
		cell('num', shown(app.density, number_text));
		cell('num', shown(app.sessions, number_text));
		cell('num', app.latencyMs === null ? NO_FIGURE : duration_text(app.latencyMs));
		cell('num', shown(app.hotstringShare, percent_text));
		cell('num', shown(app.fingerStreak, number_text));
		cell('num', app.holdMs === null ? NO_FIGURE : duration_text(app.holdMs));
		cell(
			'app-dest-cell',
			app.destinations.map(([name, count]) => `${name} (${count})`).join(', ') || NO_FIGURE
		);
		row.addEventListener('click', () => openAppDrilldown(app.name));
		body.appendChild(row);
	});
}

const PAIRED_APPS = 8;

/** The share of the time and the share of the text, application by application. */
function renderTimeAndText(_aggData, apps) {
	const [time, chars] = [sumOf(apps.map((app) => app.timeMs)), sumOf(apps.map((app) => app.chars))];
	if (!time) {
		emptyCard('time_and_text_chart', 'ui_apps.empty_period');
		return;
	}
	drawCard('time_and_text_chart', (size) =>
		CardCharts.pairs(
			{
				label: _t('ui_apps.chart_time_and_text'),
				valuesLabel: _t('common.chart_values'),
				head: [_t('ui_apps.col_app'), _t('ui_apps.share_of_time'), _t('ui_apps.share_of_text')],
				points: apps.slice(0, PAIRED_APPS).map((app) => ({
					name: app.name,
					values: [(app.timeMs / time) * 100, chars ? (app.chars / chars) * 100 : 0]
				})),
				format: (value) => percent_text(value)
			},
			size
		)
	);
}

/** Characters per minute on screen: how fast a type of application is written in. */
const charsPerMinute = ({ chars, time_ms }) => (time_ms > 0 ? chars / (time_ms / MINUTE_MS) : 0);
const speedText = (value) => _t('ui_apps.value_cpm').replace('{n}', number_text(value));

function drawSpeeds(id, label, first, points, ordered) {
	const chart = answer_chart(label, [first, _t('ui_apps.ds_speed')], points, speedText, {
		axis: (value) => number_text(value),
		ordered
	});
	drawCard(id, (size) => AnswerCharts.columns(chart, size));
}

function renderCpmByCategoryChart(aggData) {
	const types = Object.entries(aggData.rich.by_category)
		.map(([name, type]) => ({ name, value: charsPerMinute(type) }))
		.filter(({ value }) => value > 0)
		.sort((a, b) => b.value - a.value);
	if (types.length)
		drawSpeeds(
			'cpm_by_category_chart',
			_t('ui_apps.chart_speed_by_cat'),
			_t('ui_apps.col_category'),
			types
		);
	else emptyCard('cpm_by_category_chart', 'ui_apps.kpi_no_keystrokes');
}

function renderCpmByHourChart(aggData) {
	const hours = HOURS_OF_DAY.map((hour) => {
		const slot = aggData.rich.by_hour[hour];
		return { name: hourName(Number(hour)), value: slot ? charsPerMinute(slot) : 0 };
	});
	if (hours.some(({ value }) => value > 0))
		drawSpeeds(
			'cpm_by_hour_chart',
			_t('ui_apps.chart_speed_by_hour'),
			_t('ui_typing.answer.hour'),
			hours,
			true
		);
	else emptyCard('cpm_by_hour_chart', 'ui_apps.kpi_no_keystrokes');
}

/** The windows typed in, the most text first. */
function rankWindows(aggData) {
	return Object.entries(aggData.apps)
		.flatMap(([app, data]) =>
			Object.entries(data.win_titles || {}).map(([title, held]) => ({
				title,
				app,
				chars: held.c || 0,
				ms: held.ms || 0
			}))
		)
		.filter(({ chars }) => chars > 0)
		.sort((a, b) => b.chars - a.chars);
}

function renderTopWindowsTable(aggData) {
	writeRows(
		'top_windows_tbody',
		rankWindows(aggData)
			.slice(0, TABLE_ROWS)
			.map(({ title, app, chars, ms }) => [
				escapeHtml(title),
				escapeHtml(app),
				number_text(chars),
				formatDuration(ms)
			]),
		2,
		'ui_apps.empty_windows'
	);
}

// ====================================
// ====================================
// ======= 5/ From one to another =====
// ====================================
// ====================================

const FLOW_PAIRS = 18;

/** Every passage from one application to another, the most frequent first. */
function rankPairs(aggData) {
	return Object.entries(aggData.apps)
		.flatMap(([from, app]) =>
			Object.entries(app.switches || {}).map(([to, count]) => ({ from, to, count: Number(count) }))
		)
		.filter(({ from, to, count }) => from !== to && count > 0)
		.sort((a, b) => b.count - a.count);
}

/** The flow between the applications: a band is as thick as its passages are many. */
function renderSankey(aggData) {
	const container = document.getElementById('sankey_container');
	if (!container) return;
	const pairs = rankPairs(aggData).slice(0, FLOW_PAIRS);
	if (!pairs.length) {
		emptyCard('sankey_container', 'ui_apps.empty_switches');
		return;
	}
	const NODE = 12;
	const ROW = 32;
	const THICKEST = 14;
	const WIDTH = 720;
	const LEFT = 200;
	const RIGHT = WIDTH - 200;
	/** The place of each application of one side, the busiest first. */
	const side = (end) => {
		const totals = new Map();
		pairs.forEach((pair) => totals.set(pair[end], (totals.get(pair[end]) || 0) + pair.count));
		return new Map(
			[...totals].sort((a, b) => b[1] - a[1]).map(([name], row) => [name, row * ROW + ROW / 2])
		);
	};
	const [from, to] = [side('from'), side('to')];
	const words = ({ from: a, to: b, count }) => `${a} → ${b} (${count})`;
	const bands = pairs
		.map((pair) => {
			const [y1, y2] = [from.get(pair.from), to.get(pair.to)];
			const thick = Math.max(1.5, (pair.count / pairs[0].count) * THICKEST);
			return `<path class="flow" d="M ${LEFT + NODE} ${y1} C ${LEFT + 80} ${y1}, ${RIGHT - 80} ${y2}, ${RIGHT - NODE} ${y2}" stroke-width="${thick}"><title>${escapeHtml(words(pair))}</title></path>`;
		})
		.join('');
	const nodes = (places, x, labelX, anchor) =>
		[...places]
			.map(
				([name, y]) =>
					`<rect class="tint-1" x="${x}" y="${y - 10}" width="${NODE}" height="20" rx="3"/>` +
					map_label(labelX, y + 4, name, anchor)
			)
			.join('');
	const values = window.ErgoptiChartValues.markup('sankey_values', pairs.map(words));
	container.innerHTML =
		`<svg class="flows" role="img" aria-label="${escapeHtml(_t('ui_apps.chart_app_switches'))}"${values.attribute} viewBox="0 0 ${WIDTH} ${Math.max(from.size, to.size) * ROW}">` +
		bands +
		nodes(from, LEFT, LEFT - 6, 'end') +
		nodes(to, RIGHT - NODE, RIGHT + 6, 'start') +
		`</svg>${values.html}`;
}

function renderAppPairsTable(aggData) {
	const pairs = rankPairs(aggData);
	const total = sumOf(pairs.map(({ count }) => count));
	writeRows(
		'app_pairs_tbody',
		pairs
			.slice(0, TABLE_ROWS)
			.map(({ from, to, count }) => [
				escapeHtml(from),
				escapeHtml(to),
				number_text(count),
				percent_text((count / total) * 100)
			]),
		2,
		'ui_apps.empty_app_switches'
	);
}

// ====================================
// ====================================
// ======= 6/ Two periods =============
// ====================================
// ====================================

/** The six figures two periods are compared on. */
function summarizeAggregate(aggData) {
	const { time, typing, sessions } = aggData.rich;
	const apps = rankApps(aggData);
	const total = sumOf(apps.map((app) => app.timeMs));
	return {
		focus: time.focus_ms,
		active: time.active_ms,
		chars: typing.chars,
		switches: countSwitches(aggData),
		sessions: sessions.count,
		productivity: total ? (sumOf(apps.map((app) => app.score * app.timeMs)) / (total * 2)) * 100 : 0
	};
}

const COMPARED = [
	['focus', 'ui_apps.cmp_focus_time', formatDuration],
	['active', 'ui_apps.cmp_active_time', formatDuration],
	['chars', 'ui_apps.cmp_chars', (value) => number_text(value)],
	['switches', 'ui_apps.cmp_switches', (value) => number_text(value)],
	['sessions', 'ui_apps.cmp_sessions', (value) => number_text(value)],
	['productivity', 'ui_apps.cmp_productivity', (value) => percent_text(value, 0)]
];

/** What changed between two figures, in its unit and in percent. */
function changeText(now, before, write) {
	const change = now - before;
	const sign = change > 0 ? '+' : change < 0 ? '−' : '';
	const share = before > 0 ? ` (${sign}${percent_text((Math.abs(change) / before) * 100, 0)})` : '';
	return `${sign}${write(Math.abs(change))}${share}`;
}

/** The days a period covers: one, or its first and its last. */
function periodText(last, days) {
	const first = formatMetricsDateKey(shiftMetricsDay(parseDateKey(last), 1 - days));
	const shown = [first, last].map(formatDisplayDate);
	return days > 1 ? shown.join(' – ') : shown[1];
}

/**
 * Sets the selection beside the period of the same length before it, when the
 * filter asks for it.
 */
function renderComparator(aggData) {
	const panel = document.getElementById('compare-panel');
	if (!panel) return;
	panel.hidden = !currentCompareEnabled;
	if (!currentCompareEnabled) return;
	const days = METRICS_PERIOD_DAYS[currentPeriod];
	if (!days || !currentSelectedDate) {
		setText('compare-window', _t('ui_apps.empty_comparator'));
		writeRows('compare-rows', [], 1, 'ui_apps.empty_comparator');
		return;
	}
	const chosen = currentSelectedDate;
	const previous = formatMetricsDateKey(shiftMetricsDay(parseDateKey(chosen), -days));
	currentSelectedDate = previous;
	const before = summarizeAggregate(getAggregatedData());
	currentSelectedDate = chosen;
	const now = summarizeAggregate(aggData);
	setText(
		'compare-window',
		_t('ui_apps.cmp_window')
			.replace('{cur}', periodText(chosen, days))
			.replace('{prev}', periodText(previous, days))
	);
	writeRows(
		'compare-rows',
		COMPARED.map(([field, label, write]) => [
			escapeHtml(_t(label)),
			write(now[field]),
			write(before[field]),
			changeText(now[field], before[field], write)
		]),
		1,
		'ui_apps.empty_comparator'
	);
}
