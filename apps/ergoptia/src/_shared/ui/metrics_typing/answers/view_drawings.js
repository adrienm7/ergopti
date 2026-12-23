// _shared/ui/metrics_typing/answers/view_drawings.js

/**
 * ==============================================================================
 * MODULE: Drawings of the Views
 * DESCRIPTION:
 * 1. A chart, a map or a table is drawn when its view is on screen, and waits
 *    otherwise: a year of data would draw three times the elements at opening.
 * 2. The marks and the names every view writes the same way: the « i » of a
 *    card, a finger with its hand.
 * ==============================================================================
 */

// The drawings asked for while their view was hidden, by name: only the last counts.
const waiting_drawings = new Map();

/** Draws at once in the view on screen, else when that view opens. */
function draw_in_view(view, name, draw) {
	waiting_drawings.delete(name);
	if (app_state.shown_view === null || app_state.shown_view === view) draw();
	else waiting_drawings.set(name, { view, draw });
}

/** Opens a view: what waited for it is drawn. */
function draw_waiting(view) {
	app_state.shown_view = view;
	for (const [name, waiting] of [...waiting_drawings]) {
		if (waiting.view !== view) continue;
		waiting_drawings.delete(name);
		waiting.draw();
	}
}

/** Draws the mark and the help of every button that names its text in data-tip. */
function fill_info_marks() {
	document.querySelectorAll('button[data-tip]').forEach((mark) => {
		const words = _t(mark.dataset.tip);
		if (mark.textContent === words) return;
		mark.innerHTML = `${INFO_SVG}<small class="tooltiptext">${words}</small>`;
	});
}

// The analyser's id of each finger, whose names say the hand in full.
const FINGER_IDS = {
	r_pinky: 'lp',
	r_ring: 'lr',
	r_mid: 'lm',
	r_idx: 'li',
	r_thumb: 'lt',
	l_thumb: 'rt',
	l_idx: 'ri',
	l_mid: 'rm',
	l_ring: 'rr',
	l_pinky: 'rp'
};

/** The finger and its hand in words: « Index gauche ». */
function finger_full_name(finger) {
	return _t(`layout_analysis.finger.${FINGER_IDS[finger]}`);
}
