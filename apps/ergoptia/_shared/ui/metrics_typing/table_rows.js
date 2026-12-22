// _shared/ui/metrics_typing/table_rows.js

/**
 * ==============================================================================
 * MODULE: Typing Metrics Table Rows
 * DESCRIPTION:
 * Draws the rows of the dashboard's table a batch at a time. A year of typing
 * holds tens of thousands of distinct sequences in a tab, and laying all of
 * them out took seconds at each tab, sort or search.
 *
 * FEATURES & RATIONALE:
 * 1. Rows are added, never removed: what was read stays, the page's own search
 *    finds it, and a screen reader meets a plain table.
 * 2. Coming near the last row draws the next ones, so a reader who scrolls
 *    never waits for the « Show more » button; the keyboard presses it.
 * 3. Fresh counts of the same view (tab, sort, search) keep as many rows as
 *    the reader had reached.
 * ==============================================================================
 */

// Rows drawn at once: several screens of them, laid out within a frame or two.
const TABLE_ROW_BATCH = 200;
// How far under the window the next rows are drawn: a screen ahead.
const MORE_ROWS_MARGIN = '0px 0px 100% 0px';

// The rows of the last drawing: the view they are of (tab, sort, search), how
// many there are, how many are drawn, and the markup of a run of them.
let table_rows = { view: '', count: 0, drawn: 0, rows_html: () => '' };
let more_rows_observer = null;

/**
 * Takes the rows of a new drawing.
 * @param {Array} view - What the rows are of: the tab, the sort, the search.
 * @param {number} count - How many rows there are in all.
 * @param {function(number, number): string} rows_html - The markup of rows from a to b.
 * @returns {number} How many of them to draw first.
 */
function start_table_rows(view, count, rows_html) {
	const key = JSON.stringify(view);
	const reached = key === table_rows.view ? table_rows.drawn : 0;
	const drawn = Math.max(reached, TABLE_ROW_BATCH);
	table_rows = { view: key, count, drawn: Math.min(count, drawn), rows_html };
	return table_rows.drawn;
}

/** Draws the next rows after those drawn. */
function draw_more_rows() {
	const { count, drawn, rows_html } = table_rows;
	if (drawn >= count) return;
	document
		.getElementById('metrics_table_body')
		.insertAdjacentHTML('beforeend', rows_html(drawn, drawn + TABLE_ROW_BATCH));
	table_rows.drawn = Math.min(count, drawn + TABLE_ROW_BATCH);
	show_more_rows_button();
}

/**
 * The button under the table: how many rows are left to draw, hidden when none
 * is. Coming near it draws them, so a reader who scrolls never waits for it;
 * the keyboard and a screen reader press it.
 */
function show_more_rows_button() {
	const button = document.getElementById('metrics_table_more');
	if (!button) return;
	const left = table_rows.count - table_rows.drawn;
	button.hidden = left === 0;
	button.textContent = _t('layout_analysis.worst.more').replace(
		'{count}',
		format_number_plain(left)
	);
	// Watched anew after each batch: a tall window may hold more than one.
	if (more_rows_observer) more_rows_observer.disconnect();
	if (left === 0 || typeof IntersectionObserver !== 'function') return;
	more_rows_observer = new IntersectionObserver(
		(entries) => {
			if (entries.some((entry) => entry.isIntersecting)) draw_more_rows();
		},
		{ root: rows_scroller(button), rootMargin: MORE_ROWS_MARGIN }
	);
	more_rows_observer.observe(button);
}
/** What scrolls the table: the page's main column, or the window (null) once it is narrow. */
function rows_scroller(node) {
	const main = node.closest('main');
	return main && main.scrollHeight > main.clientHeight ? main : null;
}
