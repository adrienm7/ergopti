// _shared/ui/metrics_apps/main.js

/**
 * ==============================================================================
 * MODULE: Main Entry Point of the Screen-Time Window
 * DESCRIPTION:
 * Wires the filters and the views, receives the data of each host, and draws the
 * window from one projection of it (getAggregatedData, state.js).
 *
 * FEATURES & RATIONALE:
 * 1. A card, a chart or a table is drawn when its view is on screen, and waits
 *    otherwise (view_drawings.js): opening the window draws one view of nine.
 * 2. A drawing that fails says so on screen: a WebView shows no console.
 * ==============================================================================
 */

let page = null; // The views (answer_page.js), once the document is parsed.

// ==================================
// ==================================
// ======= 1/ Filters, wiring =======
// ==================================
// ==================================

/** A filter that is on or off, and says it to a screen reader too. */
function wireToggle(id, isOn, flip) {
	const button = $id(id);
	if (!button) return;
	const mark = () => {
		button.classList.toggle('active', isOn());
		button.setAttribute('aria-pressed', String(isOn()));
	};
	mark();
	button.addEventListener('click', () => {
		flip();
		mark();
		renderDashboard();
	});
}

/** Binds the filters once. */
function wireFilters(dateSelect, periodSelect) {
	dateSelect.addEventListener('change', (e) => {
		currentSelectedDate = e.target.value;
		renderDashboard();
	});
	periodSelect.value = currentPeriod;
	periodSelect.addEventListener('change', (e) => {
		currentPeriod = e.target.value;
		$id('date-select-container').hidden = currentPeriod === 'all';
		renderDashboard();
	});
	$id('btn-refresh').addEventListener('click', renderDashboard);
	$id('btn-add-app').addEventListener('click', () => {
		postBridge({ action: 'pick' });
	});
	wireToggle(
		'btn-compare-prev',
		() => currentCompareEnabled,
		() => (currentCompareEnabled = !currentCompareEnabled)
	);
	wireToggle(
		'btn-count-awake',
		() => currentCountAwake,
		() => (currentCountAwake = !currentCountAwake)
	);
}

function initDashboard() {
	const dateSelect = $id('date-select');
	const periodSelect = $id('period-select');
	if (!dateSelect || !periodSelect) return;

	if (!initDashboard._listenersBound) {
		wireFilters(dateSelect, periodSelect);
		initDashboard._listenersBound = true;
	}

	dateSelect.innerHTML = '';
	const dates = Object.keys(manifestData)
		.map((k) => ({ key: k, ts: parseDateKey(k) }))
		.filter((d) => !isNaN(d.ts))
		.sort((a, b) => b.ts - a.ts);

	if (dates.length === 0) {
		currentSelectedDate = null;
		renderDashboard();
		return;
	}

	dates.forEach((d) => {
		const option = document.createElement('option');
		option.value = d.key;
		option.textContent = formatDisplayDate(d.key);
		dateSelect.appendChild(option);
	});

	if (!dates.some((date) => date.key === currentSelectedDate)) currentSelectedDate = dates[0].key;
	dateSelect.value = currentSelectedDate;

	rebuildFilterButtons();
	renderDashboard();
}

/** One row of filter pills: each turns one value of the row on or off. */
function renderPills(box, attribute, pills, toggle) {
	box.innerHTML = pills
		.map(
			({ value, label, active }) =>
				`<li><button type="button" class="filter-btn${active ? ' active' : ''}" aria-pressed="${active}" ${attribute}="${escapeHtml(value)}">${escapeHtml(label)}</button></li>`
		)
		.join('');
	[...box.querySelectorAll(`button[${attribute}]`)].forEach((button) => {
		button.addEventListener('click', () => {
			toggle(button.getAttribute(attribute));
			renderDashboard();
		});
	});
}

/** Every value kept, less or plus one: null once all are kept again. */
function togglePill(filter, all, value) {
	const kept = new Set(filter || all);
	if (kept.has(value)) kept.delete(value);
	else kept.add(value);
	return all.every((each) => kept.has(each)) ? null : kept;
}

/**
 * Builds the category and weekday filter pill rows. Categories are derived from
 * the manifest (set of all resolved category names). Weekdays are fixed.
 */
function rebuildFilterButtons() {
	const catBox = document.getElementById('category-filter-buttons');
	const wkBox = document.getElementById('weekday-filter-buttons');
	if (!catBox || !wkBox) return;

	const allCats = new Set();
	Object.values(manifestData || {}).forEach((day) => {
		Object.entries(day || {}).forEach(([key, app]) => {
			if (key === '_sys' || key === '_system') return;
			allCats.add(getAppCategory(metricsManifestLabel(key), app.category).type || 'Général');
		});
	});
	const catList = [...allCats].sort();
	const renderCats = () =>
		renderPills(
			catBox,
			'data-cat',
			catList.map((name) => ({
				value: name,
				label: name,
				active: !currentCategoryFilter || currentCategoryFilter.has(name)
			})),
			(name) => {
				currentCategoryFilter = togglePill(currentCategoryFilter, catList, name);
				renderCats();
			}
		);
	renderCats();

	const weekdays = [0, 1, 2, 3, 4, 5, 6];
	const names = weekday_names();
	const renderWk = () =>
		renderPills(
			wkBox,
			'data-dow',
			weekdays.map((day) => ({
				value: String(day),
				label: names[day],
				active: !currentWeekdayFilter || currentWeekdayFilter.has(day)
			})),
			(day) => {
				currentWeekdayFilter = togglePill(currentWeekdayFilter, weekdays, Number(day));
				renderWk();
			}
		);
	renderWk();
}

window.bootstrapMetricsAppsData = function (newManifest, newCategories, newIcons) {
	manifestData = newManifest || {};
	userCategories = newCategories || {};
	appIcons = newIcons || {};
	invalidateAggregationCache();
	initDashboard();
};

window.receive_live_update = function (newManifest) {
	if (!newManifest) return;
	Object.keys(newManifest).forEach((k) => (manifestData[k] = newManifest[k]));
	invalidateAggregationCache();
	initDashboard();
};

// =================================
// =================================
// ======= 2/ Data Rendering =======
// =================================
// =================================

/**
 * The applications of the selection with the figures their row shows, the
 * longest on screen first.
 * @param {object} aggData - Result of getAggregatedData().
 * @returns {object[]}
 */
function rankApps(aggData) {
	return Object.entries(aggData.apps)
		.map(([name, data]) => {
			const { type, score } = getAppCategory(name, data.category);
			const timeMs = data.time_ms;
			const chars = data.chars || 0;
			return {
				name,
				category: type,
				score,
				timeMs,
				chars,
				typingShare: timeMs > 0 ? (data.typing_time / timeMs) * 100 : 0,
				density: timeMs > 0 ? chars / (timeMs / MINUTE_MS) : 0,
				sessions: data.session_count || 0,
				latencyMs: data.focus_latency_count
					? data.focus_latency_sum_ms / data.focus_latency_count
					: null,
				hotstringShare: chars > 0 ? ((data.hs_chars || 0) / chars) * 100 : 0,
				fingerStreak: data.same_finger_streak_max || 0,
				holdMs: data.kc_hold_count ? data.kc_hold_sum_ms / data.kc_hold_count : null,
				destinations: Object.entries(data.switches || {})
					.sort((a, b) => b[1] - a[1])
					.slice(0, 3)
			};
		})
		.sort((a, b) => b.timeMs - a.timeMs);
}

/** What each view draws: its name, then its drawings. */
const VIEW_DRAWINGS = {
	days: () => [renderDaysFacts, renderTypes, renderDailyTrajectories],
	hours: () => [renderHourWeekdayHeatmap, renderDayTimeline, renderRibbon, renderActivityCalendar],
	focus: () => [renderFocusFacts, renderSessionBoxplots],
	records: () => [renderRecordsFacts, renderTopDaysTable, renderTopSessionsTable],
	apps: () => [renderAppsFacts, renderAppsTable],
	typing: () => [
		renderTypingFacts,
		renderTimeAndText,
		renderCpmByCategoryChart,
		renderCpmByHourChart
	],
	windows: () => [renderTopWindowsTable],
	switches: () => [renderSwitchesFacts, renderSankey, renderAppPairsTable],
	computer: () => [renderComputerFacts]
};

/** Draws the window from the current filters. */
function renderDashboard() {
	attemptRender(() => {
		const aggData = getAggregatedData();
		const apps = rankApps(aggData);
		// The drill-down and the answers read the projection on screen.
		window._lastAggData = aggData;
		renderComparator(aggData);
		Object.entries(VIEW_DRAWINGS).forEach(([view, drawings]) => {
			draw_in_view(view, view, () => drawings().forEach((draw) => draw(aggData, apps)));
		});
		if (page) page.refresh();
	});
}

/** Runs a drawing; its failure shows an alert, its success retires an earlier one. */
function attemptRender(draw) {
	try {
		draw();
	} catch (err) {
		safeLog('error', 'Error rendering dashboard', err);
		let banner = document.getElementById('render-error-banner');
		if (!banner) {
			banner = document.createElement('p');
			banner.id = 'render-error-banner';
			banner.className = 'render-error';
			// Announced at once: the dashboard stopped drawing.
			banner.setAttribute('role', 'alert');
			document.body.appendChild(banner);
		}
		// The cause is English detail: the log above keeps it, the reader gets a
		// sentence in their language.
		banner.textContent = _t('ui_apps.render_error').replace(
			'{detail}',
			_t('common.reason.unexpected')
		);
		return;
	}
	// A good render, the empty period's included, retires the alert an
	// earlier failure left on screen (MET-14).
	const stale = document.getElementById('render-error-banner');
	if (stale) stale.remove();
}

// ============================
// ============================
// ======= 3/ The views =======
// ============================
// ============================

/** Takes over the tabs, the search and the answer block. */
function wireViews() {
	fill_info_marks();
	wire_info_marks();
	page = AnswerPage.wire({
		answer: screenAnswer,
		measures: 'h3, dt > span',
		onShow: (view) => attemptRender(() => draw_waiting(view)),
		found: (count) => _t('ui_typing.page_found').replace('{count}', count)
	});
	draw_waiting(page.current());
	// A drawing is made for the width it is given.
	let width = window.innerWidth;
	window.addEventListener('resize', () => {
		if (window.innerWidth === width) return;
		width = window.innerWidth;
		window.requestAnimationFrame(renderDashboard);
	});
	document.addEventListener('keydown', (event) => {
		if ((event.metaKey || event.ctrlKey) && event.key === 'k') {
			event.preventDefault();
			document.getElementById('measure_search').focus();
		} else if (event.key === 'Escape' && !dismiss_info_marks()) {
			window.closeAppDrilldown();
		}
	});
	// An open list of filters closes with a press elsewhere.
	document.addEventListener('click', (event) => {
		document.querySelectorAll('.filter-list[open]').forEach((list) => {
			if (!list.contains(event.target)) list.open = false;
		});
	});
}

// Native locale deliveries can arrive after the page data. Preserve the
// selected category identities while rebuilding labels and derived charts.
document.addEventListener('i18n:applied', () => {
	if (currentCategoryFilter) {
		currentCategoryFilter = new Set([...currentCategoryFilter].map(translateCategory));
	}
	invalidateAggregationCache();
	fill_info_marks();
	rebuildFilterButtons();
	renderDashboard();
});
