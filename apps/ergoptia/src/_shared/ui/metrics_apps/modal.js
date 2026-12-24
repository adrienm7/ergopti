// _shared/ui/metrics_apps/modal.js

/**
 * ==============================================================================
 * MODULE: Drill-Down of an Application
 * DESCRIPTION:
 * Opens the figures of one application over the window, from the projection on
 * screen: the same dates, types and weekdays. Last script of the page: it also
 * starts it and declares what the hosts call.
 * ==============================================================================
 */

const MODAL_DESTINATIONS = 8;

// The control that opened the drill-down, which gets the focus back on close.
let _appModalOpener = null;

/**
 * Makes everything but the drill-down inert, or live again: while the modal
 * is open the keyboard and assistive technology stay in it (WCAG 2.4.3).
 * @param {boolean} inert
 */
function setAppModalBackgroundInert(inert) {
	Array.from(document.body.children).forEach((node) => {
		if (node.id !== 'app_drilldown_modal' && node.tagName !== 'SCRIPT') node.inert = inert;
	});
}

/** The six figures of an application: its name, its value, what it means. */
function modalFigures(app) {
	const minutes = (app.time_ms || 0) / MINUTE_MS;
	const share = (part, whole) => percent_text((part / whole) * 100);
	const measured = (app.focus_latency_count || 0) > 0;
	return [
		[_t('ui_apps.tile_focus'), formatDuration(app.time_ms)],
		[
			_t('ui_apps.tile_typing'),
			formatDuration(app.typing_time),
			minutes > 0
				? answer_fill(_t('ui_apps.kpi_share_of_screen'), {
						share: share(app.typing_time, app.time_ms)
					})
				: ''
		],
		[
			_t('ui_apps.tile_chars'),
			format_int(app.chars),
			minutes > 0 && app.chars > 0
				? _t('ui_apps.modal_density').replace('{n}', number_text(app.chars / minutes))
				: ''
		],
		[
			_t('ui_apps.tile_sessions'),
			format_int(app.session_count),
			app.session_longest_ms > 0
				? _t('ui_apps.modal_longest_session').replace(
						'{dur}',
						formatDuration(app.session_longest_ms)
					)
				: ''
		],
		[
			_t('ui_apps.tile_focus_lat'),
			measured ? duration_text(app.focus_latency_sum_ms / app.focus_latency_count) : NO_FIGURE,
			measured
				? _t('ui_apps.kpi_focus_taken').replace('{n}', number_text(app.focus_latency_count))
				: ''
		],
		[
			_t('ui_apps.tile_backspaces'),
			format_int(app.bs_total),
			app.chars > 0
				? answer_fill(_t('ui_apps.kpi_backspace_share'), { share: share(app.bs_total, app.chars) })
				: ''
		]
	];
}

/** A list of names and counts, or the sentence of an empty one. */
function modalPairs(totals, empty) {
	const pairs = Object.entries(totals || {}).sort((a, b) => b[1] - a[1]);
	return pairs.length
		? pairs
				.slice(0, MODAL_DESTINATIONS)
				.map(
					([name, count]) =>
						`<li class="pair"><bdi>${escapeHtml(name)}</bdi><data value="${escapeHtml(count)}">${escapeHtml(count)}</data></li>`
				)
				.join('')
		: `<li>${escapeHtml(_t(empty))}</li>`;
}

/** The best of an application over the selection. */
function modalRecords(app) {
	const records = [];
	if (app.session_longest_ms > 0)
		records.push(
			_t('ui_apps.modal_record_session')
				.replace('{dur}', formatDuration(app.session_longest_ms))
				.replace('{chars}', '')
		);
	if (app.session_longest_chars > 0)
		records.push(`${_t('ui_typing.lbl_longest_chars')}: ${format_int(app.session_longest_chars)}`);
	if (app.burst_max_cpm > 0)
		records.push(_t('ui_apps.modal_record_burst').replace('{n}', number_text(app.burst_max_cpm)));
	if (app.cascade_count > 0)
		records.push(_t('ui_apps.modal_record_cascade').replace('{n}', number_text(app.cascade_count)));
	return records.length ? records : [_t('ui_apps.kpi_no_record')];
}

/** What the shortcuts and the AI wrote in an application. */
function modalAssistance(app) {
	const line = (key, chars) =>
		_t(key)
			.replace('{n}', format_int(chars))
			.replace('{pct}', number_text(app.chars > 0 ? (chars / app.chars) * 100 : 0, 1));
	return [
		line('ui_apps.modal_hs_line', app.hs_chars || 0),
		line('ui_apps.modal_llm_line', app.llm_chars || 0),
		_t('ui_apps.modal_total_chars').replace('{n}', format_int(app.chars))
	];
}

/** Opens the drill-down of an application of the table. */
function openAppDrilldown(appName) {
	const modal = document.getElementById('app_drilldown_modal');
	const app = window._lastAggData && window._lastAggData.apps[appName];
	if (!modal || !app) return;
	const write = (id, html) => (document.getElementById(id).innerHTML = html);
	const lines = (texts) => texts.map((text) => `<li>${escapeHtml(text)}</li>`).join('');

	document.getElementById('app_modal_title').textContent = appName;
	write(
		'app_modal_tiles',
		modalFigures(app)
			.map(
				([name, value, detail]) =>
					`<div><dt>${escapeHtml(name)}</dt><dd><strong>${escapeHtml(value)}</strong> <small>${escapeHtml(detail || '')}</small></dd></div>`
			)
			.join('')
	);
	write('app_modal_dests', modalPairs(app.switches, 'ui_apps.kpi_no_backslash_out'));
	write('app_modal_layouts', modalPairs(app.modal_layouts, 'ui_apps.kpi_no_layout'));
	write('app_modal_records', lines(modalRecords(app)));
	write('app_modal_assist', lines(modalAssistance(app)));

	// A click on the backdrop, outside the card, closes it too (bound once).
	if (!modal._backdropBound) {
		modal.addEventListener('click', (event) => {
			if (event.target === modal) window.closeAppDrilldown();
		});
		modal._backdropBound = true;
	}

	// A redraw of an open drill-down keeps the control that first opened it.
	if (modal.hidden !== false) _appModalOpener = document.activeElement;
	setAppModalBackgroundInert(true);
	modal.hidden = false;
	renderModalHours(app);
	document.getElementById('app_modal_close').focus();
}

/** The characters typed at each hour. Drawn once the drill-down has its width. */
function renderModalHours(app) {
	const hours = app.modal_hourly || {};
	const chart = answer_chart(
		_t('ui_apps.modal_activity_hour'),
		[_t('ui_typing.answer.hour'), _t('ui_apps.col_chars')],
		HOURS_OF_DAY.map((hour) => ({
			name: hourName(Number(hour)),
			value: (hours[hour] || { chars: 0 }).chars
		})),
		answer_count,
		{ ordered: true }
	);
	drawCard('app_modal_hourly', (size) => AnswerCharts.columns(chart, size));
}

window.openAppDrilldown = openAppDrilldown;
window.closeAppDrilldown = function () {
	const modal = document.getElementById('app_drilldown_modal');
	if (!modal || modal.hidden !== false) return;
	modal.hidden = true;
	setAppModalBackgroundInert(false);
	const opener = _appModalOpener;
	_appModalOpener = null;
	if (opener && opener.isConnected && typeof opener.focus === 'function') opener.focus();
};

// Integers in the interface language the host seeded, as the dates are; it
// was French for every locale (MET-07).
function format_int(n) {
	return new Intl.NumberFormat(window._i18n_locale || undefined).format(Math.round(n || 0));
}

document.addEventListener('DOMContentLoaded', () => {
	wireViews();
	initDashboard();
});

// Native readiness becomes visible after every external page dependency has run.
window.publishMetricsAppsCategories = metricsAppsPublications.categories;
window.publishMetricsAppsData = metricsAppsPublications.data;
