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
			const shown = Array.from(
				document.querySelectorAll('.tooltip:hover, .tooltip:focus-visible')
			).filter((tip) => !tip.classList.contains('tooltip-dismissed'));
			if (shown.length) {
				shown.forEach((tip) => tip.classList.add('tooltip-dismissed'));
				return;
			}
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
	app_state.shown_view = page.current();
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
			if (box.scrollHeight > box.clientHeight || box.scrollWidth > box.clientWidth) {
				box.tabIndex = 0;
				// A region needs its name: an unnamed box stays a plain focusable box.
				if (name) {
					box.setAttribute('role', 'region');
					box.setAttribute('aria-label', name);
				} else {
					box.removeAttribute('role');
					box.removeAttribute('aria-label');
				}
			} else {
				box.removeAttribute('tabindex');
				box.removeAttribute('role');
				box.removeAttribute('aria-label');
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

	// Smart tooltip positioning: flip to the left when the tooltip would overflow the
	// right edge of the viewport. Uses event delegation so dynamically injected tooltips
	// (KPI cards rebuilt by data.js) are handled without re-binding.
	// The keyboard focus shows a tooltip as the pointer does, so it is placed
	// the same way; a tooltip hidden by Escape shows again once left.
	const place_tooltip = (e) => {
		// e.target may be a text node when mouseenter bubbles in capture-mode
		// from document — text nodes have no .closest(). Guard with Element.
		if (!(e.target instanceof Element)) return;
		const tooltip = e.target.closest('.tooltip');
		if (!tooltip) return;
		const text_box = tooltip.querySelector('.tooltiptext');
		if (!text_box) return;
		// Temporarily make it visible at zero opacity to measure its bounding rect
		text_box.style.visibility = 'hidden';
		text_box.style.opacity = '0';
		text_box.style.display = 'block';
		const rect = text_box.getBoundingClientRect();
		const overflow = rect.right > window.innerWidth - 8;
		text_box.style.display = '';
		text_box.style.visibility = '';
		text_box.style.opacity = '';
		tooltip.classList.toggle('tooltip-left', overflow);
	};
	document.addEventListener('mouseenter', place_tooltip, true);
	document.addEventListener('focusin', place_tooltip);
	const rearm_tooltip = (e) => {
		if (e.target instanceof Element && e.target.matches('.tooltip'))
			e.target.classList.remove('tooltip-dismissed');
	};
	document.addEventListener('mouseleave', rearm_tooltip, true);
	document.addEventListener('focusout', rearm_tooltip);
});
