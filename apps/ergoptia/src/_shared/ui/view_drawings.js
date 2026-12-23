// _shared/ui/view_drawings.js

/**
 * ==============================================================================
 * MODULE: Drawings of the Views
 * DESCRIPTION:
 * What both metrics windows do the same way in every view of theirs:
 * 1. A chart, a map or a table is drawn when its view is on screen, and waits
 *    otherwise: a year of data would draw three times the elements at opening.
 * 2. The « i » of a card: its mark, its help, where the help opens, and its
 *    dismissal by Escape (WCAG 1.4.13).
 * ==============================================================================
 */

let shown_view = null; // None yet: everything is drawn at once.
// The drawings asked for while their view was hidden, by name: only the last counts.
const waiting_drawings = new Map();

/** Draws at once in the view on screen, else when that view opens. */
function draw_in_view(view, name, draw) {
	waiting_drawings.delete(name);
	if (shown_view === null || shown_view === view) draw();
	else waiting_drawings.set(name, { view, draw });
}

/** Opens a view: what waited for it is drawn. */
function draw_waiting(view) {
	shown_view = view;
	for (const [name, waiting] of [...waiting_drawings]) {
		if (waiting.view !== view) continue;
		waiting_drawings.delete(name);
		waiting.draw();
	}
}

// The mark of a help.
const INFO_SVG =
	'<svg class="info-icon" aria-hidden="true" xmlns="http://www.w3.org/2000/svg" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"></circle><line x1="12" y1="16" x2="12" y2="12"></line><line x1="12" y1="8" x2="12.01" y2="8"></line></svg>';

const info_help = (words) => `${INFO_SVG}<small class="tooltiptext">${words}</small>`;

/** The mark a script writes beside a figure, with its help. */
const info_mark = (words) =>
	`<button type="button" class="tooltip stat-inline-tooltip">${info_help(words)}</button>`;

/** Draws the mark and the help of every button that names its text in data-tip. */
function fill_info_marks() {
	document.querySelectorAll('button[data-tip]').forEach((mark) => {
		const words = _t(mark.dataset.tip);
		if (mark.textContent === words) return;
		mark.innerHTML = info_help(words);
	});
}

/** Hides the help a pointer or the focus shows; tells whether there was one. */
function dismiss_info_marks() {
	const shown = Array.from(
		document.querySelectorAll('.tooltip:hover, .tooltip:focus-visible')
	).filter((tip) => !tip.classList.contains('tooltip-dismissed'));
	shown.forEach((tip) => tip.classList.add('tooltip-dismissed'));
	return shown.length > 0;
}

/** Opens each help where it fits, and shows a dismissed one again once left. */
function wire_info_marks() {
	// The window's end may be too near for a help to open towards it: it then
	// opens the other way. One listener for every mark, those a script writes too.
	const place_tooltip = (e) => {
		// The target may be a text node, which has no closest().
		const tooltip = e.target instanceof Element && e.target.closest('.tooltip');
		const help = tooltip && tooltip.querySelector('.tooltiptext');
		if (!help) return;
		tooltip.classList.remove('tooltip-left');
		const { right } = help.getBoundingClientRect();
		tooltip.classList.toggle('tooltip-left', right > window.innerWidth - 8);
	};
	document.addEventListener('mouseenter', place_tooltip, true);
	document.addEventListener('focusin', place_tooltip);
	const rearm_tooltip = (e) => {
		if (e.target instanceof Element && e.target.matches('.tooltip'))
			e.target.classList.remove('tooltip-dismissed');
	};
	document.addEventListener('mouseleave', rearm_tooltip, true);
	document.addEventListener('focusout', rearm_tooltip);
}
