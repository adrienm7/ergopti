// _shared/ui/metrics_typing/main.js

/**
 * ==============================================================================
 * MODULE: Main Entry Point
 * DESCRIPTION:
 * Binds the keyboard shortcuts and the views of the page. What the HTML calls
 * (onclick, onchange) is a function of one of the page's classic scripts, hence
 * already on window; what a host calls is assigned to window where it is written.
 *
 * FEATURES & RATIONALE:
 * 1. Escape closes one thing at a time: the help on screen, then the find bar,
 *    then the application filter.
 * ==============================================================================
 */

// ==========================
// ==========================
// ======= 1/ DOM Init =====
// ==========================
// ==========================

// Generated media labels are rendered again after the actual locale changes.
document.addEventListener('i18n:applied', render_media_keys);

// The heatmap's key names come from the locale: name them again once it lands.
document.addEventListener('i18n:applied', () => {
	if (window.keycode_layout_source)
		window.keycode_layout = name_keycode_layout(window.keycode_layout_source, window.driver_meta);
});

/** Chart.js's own grey for ticks and labels is nearly invisible on a dark page. */
function set_chart_ink() {
	if (typeof Chart === 'undefined') return;
	Chart.defaults.color = ThemeTokens.color('metrics-text-muted');
	Chart.defaults.font.family = getComputedStyle(document.body).fontFamily;
}

/** Draws every card, chart and table again from the data already accepted. */
function redraw_views() {
	fill_info_marks();
	show_more_rows_button();
	set_chart_ink();
	render_sfb_kpi();
	render_lexical_kpi();
	render_rhythm_kpi();
	render_sessions_kpi();
	render_charmix_kpi();
	render_records_kpi();
	_render_activity_calendar();
	render_apps_kpi();
	// The units, headings and tables of the views read the locale too: data
	// published before a fetched locale landed (Windows) showed their keys
	// (ui_typing.unit_mpm). Draw them again from the data already accepted.
	if (app_state.did_apply_initial_reset) compute_manifest_metrics();
	apply_local_filters();
}

// These labels come from accepted data, not data-i18n: a late locale redraws them.
document.addEventListener('i18n:applied', redraw_views);

document.addEventListener('DOMContentLoaded', () => {
	set_chart_ink();
	ThemeTokens.onAppearanceChange(redraw_views);

	// Global keyboard shortcuts
	document.addEventListener('keydown', (e) => {
		// Cmd+K / Ctrl+K → the search over every measure of the window
		if ((e.metaKey || e.ctrlKey) && e.key === 'k') {
			e.preventDefault();
			document.getElementById('measure_search').focus();
			return;
		}
		// Cmd+F / Ctrl+F → open find bar (prevent default browser behavior)
		if ((e.metaKey || e.ctrlKey) && e.key === 'f') {
			e.preventDefault();
			show_find_bar();
			return;
		}
		// Escape → hide a shown tooltip first, then close the find bar, then the
		// app modal if open
		if (e.key === 'Escape') {
			if (dismiss_info_marks()) return;
			const find_bar = document.getElementById('find_bar');
			if (find_bar && find_bar.style.display !== 'none') {
				close_find_bar();
				return;
			}
			const modal = document.getElementById('app_modal');
			if (modal && modal.style.display !== 'none') close_app_modal();
		}
	});

	register_chart_parts();
	fill_info_marks();
	wire_info_marks();

	// One view on screen, opened by the answer the filtered data gives.
	const page = AnswerPage.wire({
		answer: typing_answer,
		measures: 'h2, h3, .split-label',
		onShow: (view) => {
			draw_waiting(view);
			if (view === 'overview') render_answer_leads();
		},
		found: (count) => _t('ui_typing.page_found').replace('{count}', count)
	});
	draw_waiting(page.current());
	app_state.on_render = () => {
		page.refresh();
		if (page.current() === 'overview') render_answer_leads();
	};
	window.show_typing_view = (view) => {
		page.show(view);
		app_state.on_render();
	};

	// Find input: Enter = next, Shift+Enter = previous, Escape = close
	const find_input = document.getElementById('find_input');
	if (find_input) {
		find_input.addEventListener('keydown', (e) => {
			if (e.key === 'Enter') {
				e.preventDefault();
				find_in_page(!e.shiftKey);
			}
			if (e.key === 'Escape') {
				e.preventDefault();
				close_find_bar();
			}
		});
		// Live search: re-scan on every keystroke so results appear immediately
		find_input.addEventListener('input', () => {
			find_in_page(true);
		});
	}

	// A table box that scrolls takes the keyboard focus, named by its card's
	// heading, so its rows scroll without a pointer (WCAG 2.1.1); a box that fits
	// is no stop. Its rows and its visibility change after every render.
	document.querySelectorAll('.ekpi-table-wrap').forEach((box) => {
		// The card's heading: a box can sit deeper than its card's first level.
		const card = box.closest('.expanded-kpi-block') || box.parentElement;
		const heading = card && card.querySelector('h2, h3');
		const sync = () => {
			// The heading's own words, without its info tooltip; empty until translated.
			let name = '';
			if (heading) {
				const words = heading.cloneNode(true);
				words.querySelectorAll('.tooltip').forEach((tip) => tip.remove());
				name = words.textContent.replace(/\s+/g, ' ').trim();
			}
			const scrolls = box.scrollHeight > box.clientHeight || box.scrollWidth > box.clientWidth;
			// A region needs its name: an unnamed box stays a plain focusable box.
			for (const [attribute, value] of [
				['tabindex', '0'],
				['role', name && 'region'],
				['aria-label', name]
			]) {
				if (scrolls && value) box.setAttribute(attribute, value);
				else box.removeAttribute(attribute);
			}
		};
		new MutationObserver(sync).observe(box, { childList: true, subtree: true });
		// The heading is translated after this runs: name the box again then.
		if (heading)
			new MutationObserver(sync).observe(heading, {
				childList: true,
				subtree: true,
				characterData: true
			});
		new ResizeObserver(sync).observe(box);
		sync();
	});

	// The main table scrolls sideways in its panel once it no longer fits
	// (style.css .table-container-scrolls, WCAG 1.4.10); the panel then takes
	// the keyboard focus so its columns scroll without a pointer (WCAG 2.1.1).
	const table_panel = document.getElementById('metrics_table_panel');
	const metrics_table = document.getElementById('metrics_table');
	if (!table_panel || !metrics_table) throw new Error('metrics table panel missing');
	const sync_table_scroll = () => {
		const scrolls = metrics_table.offsetWidth > table_panel.clientWidth;
		table_panel.classList.toggle('table-container-scrolls', scrolls);
		if (scrolls) table_panel.tabIndex = 0;
		else table_panel.removeAttribute('tabindex');
	};
	new ResizeObserver(sync_table_scroll).observe(table_panel);
	new ResizeObserver(sync_table_scroll).observe(metrics_table);
	sync_table_scroll();

	// Close the app filter modal when clicking outside the modal-content box
	const modal = document.getElementById('app_modal');
	if (modal) {
		modal.addEventListener('click', (e) => {
			if (e.target === modal) close_app_modal();
		});
	}
});
