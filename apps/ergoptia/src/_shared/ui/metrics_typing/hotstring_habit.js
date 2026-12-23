// _shared/ui/metrics_typing/hotstring_habit.js

/**
 * ==============================================================================
 * MODULE: Hotstring Habit Card
 * DESCRIPTION:
 * Draws the hotstring card of the typing dashboard: how often hotstrings are
 * used, whether that grows, the time they save, and the ranking of the
 * hotstrings and families used most.
 *
 * FEATURES & RATIONALE:
 * 1. The habit reads the daily totals the page already holds: no request, no
 *    new stored value. The rules are the shared ones (metrics_hotstrings.js).
 * 2. The ranking names triggers, which are user text: they come from a request
 *    of their own (hotstring_usage.js), and the card says when some could not be
 *    read instead of showing a ranking that looks whole.
 * ==============================================================================
 */

// How many hotstrings the ranking shows.
const HOTSTRING_RANKING_LIMIT = 20;

// The measure both rankings are sorted by, one of METRICS_HOTSTRINGS.ORDER.
let _hotstring_order = METRICS_HOTSTRINGS.ORDER.USES;
// Milliseconds per character over the range, which values a saved character.
let _hotstring_ms_per_char = 0;

/**
 * Sums the manifest by day for the selected applications. A key that is no date
 * has no place in a period, as in the annual calendar.
 * @returns {Array<object>} { ordinal, uses, chars, typed_chars, typed_ms, saved_chars }.
 */
function hotstring_days() {
	const dated = app_state.manifest_dates_sorted
		.map((date_str) => ({ date_str, ordinal: parseDateKey(date_str) / METRICS_DAY_MILLISECONDS }))
		.filter(({ ordinal }) => Number.isInteger(ordinal));
	return dated.map(({ date_str, ordinal }) => {
		const day = {
			ordinal,
			uses: 0,
			chars: 0,
			typed_chars: 0,
			typed_ms: 0,
			saved_chars: 0
		};
		for (const [app_key, app] of Object.entries(window.metrics_manifest[date_str] || {})) {
			if (app_key === '_sys' || app_key === '_system') continue;
			if (!matches_typing_app_selection(metricsManifestLabel(app_key))) continue;
			const saved = Math.max(0, (app.hs_chars || 0) - (app.hs_input_chars || 0));
			const written_by_ai = Math.max(0, (app.llm_chars || 0) - (app.llm_input_chars || 0));
			day.uses += app.hs_triggers || 0;
			day.typed_chars += app.chars || 0;
			day.typed_ms += app.time || 0;
			day.saved_chars += saved;
			day.chars += (app.chars || 0) + saved + written_by_ai;
		}
		return day;
	});
}

/**
 * The selected range as day numbers, cut to the days that hold data: before the
 * first day there is no habit to compare with.
 * @param {Array<object>} days - The days of hotstring_days, oldest first.
 * @returns {{first: number, last: number}|null} null without any day in range.
 */
function hotstring_range(days) {
	if (days.length === 0) return null;
	const bound = (id, fallback) => {
		const value = document.getElementById(id).value;
		return value ? parseDateKey(value) / METRICS_DAY_MILLISECONDS : fallback;
	};
	const first = Math.max(bound('date_start', days[0].ordinal), days[0].ordinal);
	const today = metricsLocalDayOrdinal(new Date()) / METRICS_DAY_MILLISECONDS;
	const last = Math.min(bound('date_end', today), Math.max(today, days[days.length - 1].ordinal));
	return last < first ? null : { first, last };
}

/** Formats a fraction as a percentage in the interface language. */
function hotstring_percent(fraction, signed) {
	return new Intl.NumberFormat(number_locale(), {
		style: 'percent',
		maximumFractionDigits: 0,
		signDisplay: signed ? 'exceptZero' : 'auto'
	}).format(fraction);
}

/** Computes and draws the habit figures, then the ranking. */
function render_hotstring_habit_kpi() {
	const days = hotstring_days();
	const range = hotstring_range(days);
	const selected = range
		? days.filter((day) => day.ordinal >= range.first && day.ordinal <= range.last)
		: [];
	const sum = (field) => selected.reduce((total, day) => total + day[field], 0);
	const uses = sum('uses');
	const per_char = METRICS_HOTSTRINGS.msPerChar(sum('typed_chars'), sum('typed_ms'));
	const habit = range ? METRICS_HOTSTRINGS.habitProgress(days, range.first, range.last) : null;

	const rate = new Intl.NumberFormat(number_locale(), { maximumFractionDigits: 1 }).format(
		habit ? habit.current.rate : 0
	);
	document.getElementById('hs_habit_val').innerHTML =
		`${rate}<span class="stat-unit">${_t('ui_typing.unit_per_1000_chars')}</span>`;
	document.getElementById('hs_habit_uses').innerHTML = format_number(uses);
	document.getElementById('hs_habit_time').textContent =
		per_char > 0 ? format_saved_duration(sum('saved_chars') * per_char) : '—';
	document.getElementById('hs_habit_change').textContent =
		habit && habit.change !== null ? hotstring_percent(habit.change, true) : '—';
	document.getElementById('hs_habit_info').innerHTML =
		`${INFO_SVG}<small class="tooltiptext">${_t('ui_typing.tooltip_hs_habit')}</small>`;
	show_card_state('hs_habit', uses > 0);
	_hotstring_ms_per_char = per_char;
	update_hotstring_usage(uses);
	render_hotstring_rankings();
}

/**
 * The name of a hotstring family in the interface language, with the language of
 * a pack's family.
 * @param {string} family - A family of _generated/metrics_hotstring_families.js.
 * @returns {string} The name.
 */
function hotstring_family_name(family) {
	const known = METRICS_HOTSTRING_FAMILIES[family];
	if (!known) return _t('ui_typing.hs_unclassified');
	if (!known.language) return _t(known.label);
	const language = new Intl.DisplayNames([number_locale()], { type: 'language' }).of(
		known.language
	);
	return `${_t(known.label)} (${language})`;
}

/**
 * One ranking table.
 * @param {string} name_key - The i18n key of the first column.
 * @param {Array<object>} rows - Ranked rows.
 * @returns {string} HTML.
 */
function hotstring_ranking_table(name_key, rows) {
	const { USES, SAVED } = METRICS_HOTSTRINGS.ORDER;
	const sortable = (order, label_key) => {
		const active = _hotstring_order === order;
		return (
			`<th scope="col" class="num"${active ? ' aria-sort="descending"' : ''}>` +
			`<button type="button" class="th-sort" onclick="sort_hotstring_rankings('${order}')">` +
			`${_t(label_key)}${active ? ' ▼' : ''}</button></th>`
		);
	};
	const body = rows
		.map(
			(row) =>
				`<tr><td role="rowheader">${escape_html(row.name)}</td>` +
				`<td class="num">${format_number(row.uses)}</td>` +
				`<td class="num">${escape_html(format_saved_duration(row.saved_ms))}</td>` +
				`<td class="num">${hotstring_percent(row.share, false)}</td></tr>`
		)
		.join('');
	return (
		`<div class="ekpi-table-wrap"><table class="hs-ranking"><thead><tr>` +
		`<th scope="col">${_t(name_key)}</th>` +
		sortable(USES, 'ui_typing.lbl_hs_uses') +
		sortable(SAVED, 'ui_typing.lbl_time_saved') +
		`<th scope="col" class="num">${_t('ui_typing.th_hs_share')}</th>` +
		`</tr></thead><tbody>${body}</tbody></table></div>`
	);
}

/**
 * What the ranking does not show: the uses the host could not read, and why.
 * @param {object} usage - The host's answer.
 * @returns {string} HTML, empty when the ranking is whole.
 */
function hotstring_usage_notes(usage) {
	const notes = [];
	if (usage.unreadable > 0)
		notes.push(_t('ui_typing.hs_unreadable').replace('{1}', format_number(usage.unreadable)));
	if (usage.locked) notes.push(_t('dialog.metrics.vault_needs_code'));
	if (usage.incomplete) notes.push(_t('ui_metrics_freshness.incomplete'));
	return notes.map(escape_html).join('<br />');
}

/** Draws the rankings, or what stands in their place while there are none. */
function render_hotstring_rankings() {
	const container = document.getElementById('hs_ranking_container');
	const { state, answer } = _hotstring_usage;
	const { LOADING, FAILED } = HOTSTRING_USAGE_STATE;
	let html = '';
	let note = '';
	if (answer) {
		const options = {
			order: _hotstring_order,
			limit: HOTSTRING_RANKING_LIMIT,
			msPerChar: _hotstring_ms_per_char
		};
		if (answer.rows.length > 0) {
			const families = METRICS_HOTSTRINGS.rankFamilies(answer.rows, options).map((row) => ({
				...row,
				name: hotstring_family_name(row.name)
			}));
			html =
				hotstring_ranking_table(
					'ui_typing.h2_hs',
					METRICS_HOTSTRINGS.rankHotstrings(answer.rows, options)
				) + hotstring_ranking_table('ui_typing.th_hs_family', families);
		}
		note = hotstring_usage_notes(answer);
	} else if (state === LOADING) {
		note = _t('ui_typing.hs_usage_loading');
	} else if (state === FAILED) {
		note =
			`${_t('ui_typing.hs_usage_failed')} ` +
			`<button type="button" class="th-sort" onclick="retry_hotstring_usage()">` +
			`${_t('button.retry')}</button>`;
	}
	container.hidden = html === '';
	container.innerHTML = html;
	const status = document.getElementById('hs_ranking_note');
	status.hidden = note === '';
	status.innerHTML = note;
}

/**
 * Sorts both rankings by uses or by time saved.
 * @param {string} order - One of METRICS_HOTSTRINGS.ORDER.
 */
function sort_hotstring_rankings(order) {
	_hotstring_order = order;
	render_hotstring_rankings();
}
