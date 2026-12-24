// _shared/ui/activity_maps.js

/**
 * ==============================================================================
 * MODULE: Activity Maps
 * DESCRIPTION:
 * The two drawings that place an activity in time, for both metrics windows: a
 * year of days, one column per week, and the hours of the seven weekdays.
 *
 * FEATURES & RATIONALE:
 * 1. A cell wears one of six tints of its view's hue (answer_page.css); the
 *    square root keeps one exceptional day from flattening the others.
 * 2. Each cell's words are its tooltip and an entry of the list a keyboard or a
 *    screen reader opens (MET-16).
 * ==============================================================================
 */

const HEAT_STEPS = 6;
const WEEK = 7;

/**
 * The class that tints one cell in the hue of its view.
 * @param {number} value - What the cell counts.
 * @param {number} most - The highest count of the drawing.
 * @returns {string} heat-none, or heat-1 to heat-6.
 */
function heat_step(value, most) {
	if (!(value > 0)) return 'heat-none';
	return `heat-${Math.min(HEAT_STEPS, Math.ceil(Math.sqrt(value / most) * HEAT_STEPS))}`;
}

/** One cell of a map, its words as its tooltip. */
function map_cell(x, y, width, height, tint, words) {
	return `<rect x="${x}" y="${y}" width="${width}" height="${height}" rx="2" class="${tint}"><title>${escapeHtml(words)}</title></rect>`;
}

/** One label of a map. */
function map_label(x, y, words, anchor = 'start') {
	return `<text x="${x}" y="${y}" text-anchor="${anchor}">${escapeHtml(words)}</text>`;
}

/**
 * Writes a map into its card: its title, a line about it, the drawing.
 * @param {HTMLElement} container
 * @param {{id: string, title: string, subtitle?: string, note?: string, actions?: string}} words -
 *     `actions` is the markup of the map's own choices.
 * @param {{width: number, height: number, marks: string, tips: string[]}} drawing
 */
function write_map(container, words, drawing) {
	const values = window.ErgoptiChartValues.markup(`${words.id}_values`, drawing.tips);
	container.innerHTML =
		`<figure class="page-card is-drawing"><figcaption>` +
		`<h3 id="${words.id}_caption">${escapeHtml(words.title)}` +
		(words.subtitle ? ` <small>— ${escapeHtml(words.subtitle)}</small>` : '') +
		`</h3>${words.note ? `<p>${escapeHtml(words.note)}</p>` : ''}${words.actions || ''}</figcaption>` +
		`<svg viewBox="0 0 ${drawing.width} ${drawing.height}" role="img" aria-labelledby="${words.id}_caption"${values.attribute} xmlns="http://www.w3.org/2000/svg">` +
		`${drawing.marks}</svg>${values.html}</figure>`;
}

/**
 * The last twelve months, whatever the period chosen: a calendar shows all the
 * data, not a slice of it.
 * @param {Object<string, number>} by_day - What each YYYY-MM-DD counts.
 * @param {function(number): string} count_text - Writes a day's count.
 * @returns {{width: number, height: number, marks: string, tips: string[]}}
 */
function draw_calendar(by_day, count_text) {
	const CELL = 12;
	const STEP = CELL + 3;
	const TOP = 18;
	const LEFT = 28;
	const today = metricsLocalDayOrdinal(new Date());
	const first = shiftMetricsDay(today, 1 - METRICS_CALENDAR_YEAR_DAYS);
	const days = [];
	// The first column starts on a Monday.
	const monday = shiftMetricsDay(first, -((new Date(first).getUTCDay() + 6) % WEEK));
	for (let day = monday; day <= today; day = shiftMetricsDay(day, 1)) days.push(day);
	const count = (day) => (day < first ? 0 : by_day[formatMetricsDateKey(day)] || 0);
	const most = days.reduce((top, day) => Math.max(top, count(day)), 0);
	const day_format = locale_formatter(Intl.DateTimeFormat, {
		weekday: 'long',
		day: 'numeric',
		month: 'long',
		year: 'numeric',
		timeZone: 'UTC'
	});
	const tips = [];
	let month = -1;
	let marks = ['mon', 'wed', 'fri']
		.map((name, row) =>
			map_label(0, TOP + row * 2 * STEP + CELL - 2, _t(`ui_typing.calendar_day_${name}`))
		)
		.join('');
	days.forEach((day, index) => {
		const date = new Date(day);
		const row = index % WEEK;
		const x = LEFT + Math.floor(index / WEEK) * STEP;
		if (day >= first) {
			const words = `${day_format.format(date)} — ${count_text(count(day))}`;
			tips.push(words);
			marks += map_cell(x, TOP + row * STEP, CELL, CELL, heat_step(count(day), most), words);
		}
		if (row === 0 && date.getUTCMonth() !== month) {
			month = date.getUTCMonth();
			marks += map_label(x, TOP - 6, _t(`ui_typing.calendar_month_${month}`));
		}
	});
	return {
		width: LEFT + Math.ceil(days.length / WEEK) * STEP,
		height: TOP + WEEK * STEP,
		marks,
		tips
	};
}

/** Where a year is wider than its card, its latest weeks come first. */
function show_latest_weeks(container) {
	const drawing = container.firstElementChild;
	if (drawing && document.dir !== 'rtl') drawing.scrollLeft = drawing.scrollWidth;
}

/** The seven weekdays, Monday first, in the interface language. */
function weekday_names() {
	return ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'].map((day) =>
		_t(`ui_typing.heatmap_day_${day}`)
	);
}

/**
 * The hours of the week.
 * @param {number[][]} matrix - Seven weekdays, Monday first, of 24 hours.
 * @param {function(number): string} count_text - Writes an hour's count.
 * @returns {{width: number, height: number, marks: string, tips: string[]}}
 */
function draw_week_hours(matrix, count_text) {
	const WIDE = 22;
	const HIGH = 18;
	const GAP = 2;
	const TOP = 18;
	const LEFT = 36;
	const most = Math.max(...matrix.map((hours) => Math.max(...hours)));
	const hour_name = (hour) => `${String(hour).padStart(2, '0')}h`;
	const tips = [];
	let marks = '';
	for (let hour = 0; hour < 24; hour += 3)
		marks += map_label(LEFT + hour * (WIDE + GAP) + WIDE / 2, TOP - 6, hour_name(hour), 'middle');
	weekday_names().forEach((day, row) => {
		const y = TOP + row * (HIGH + GAP);
		marks += map_label(0, y + HIGH - 4, day);
		matrix[row].forEach((value, hour) => {
			const words = `${day} ${hour_name(hour)} — ${count_text(value)}`;
			tips.push(words);
			marks += map_cell(LEFT + hour * (WIDE + GAP), y, WIDE, HIGH, heat_step(value, most), words);
		});
	});
	return {
		width: LEFT + 24 * (WIDE + GAP) + 4,
		height: TOP + WEEK * (HIGH + GAP) + 4,
		marks,
		tips
	};
}
