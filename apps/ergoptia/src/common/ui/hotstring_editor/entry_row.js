// common/ui/hotstring_editor/entry_row.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Entry Row
 * DESCRIPTION:
 * The markup of one hotstring of the list: its box, its trigger, its replacement,
 * what it does otherwise than usual and its « … » button. script.js draws the sections and
 * handles the clicks.
 * ==============================================================================
 */

/** Whether the magic key ends an entry's trigger. */
const endsWithStar = (e) => e.trigger.endsWith(STAR);

// What an entry does otherwise than usual, shown as a sign: the form field that
// sets it, whether it is so, and its label. A whole word that expands at once
// after ★, and at its end otherwise, is the usual hotstring and shows nothing.
const ENTRY_TAGS = [
	['cb-word', (e) => !e.is_word, 'editor.hotstrings.tag_inside'],
	['cb-auto', (e) => e.auto_expand && !endsWithStar(e), 'editor.hotstrings.tag_auto'],
	['cb-auto', (e) => !e.auto_expand && endsWithStar(e), 'editor.hotstrings.tag_waits'],
	['cb-case', (e) => e.is_case_sensitive, 'editor.hotstrings.tag_case'],
	['cb-final', (e) => e.final_result, 'editor.hotstrings.tag_final'],
	['cb-template', (e) => e.template === true, 'editor.hotstrings.tag_template'],
	['e-action', (e) => e.action, 'editor.hotstrings.tag_action'],
	['cb-enabled', (e) => e.enabled === false, 'editor.hotstrings.tag_off']
];

/**
 * Lists the options an entry has.
 * @param {Object} e - The entry.
 * @returns {string} The list, as markup.
 */
function entryTagsHtml(e) {
	const tags = ENTRY_TAGS.filter(([, has]) => has(e)).map(
		([field, , key]) => `<li class="tag on" data-f="${field}">${escapeHtml(_t(key))}</li>`
	);
	if (typeof e.priority === 'number')
		tags.push(`<li class="tag on tag-prio" data-f="prio">P${e.priority}</li>`);
	return `<ul class="e-tags">${tags.join('')}${TRIGGER_INSIGHT.badge(e)}</ul>`;
}

/**
 * Draws the row of an entry.
 * @param {Object} e - The entry.
 * @param {number} si - Its section's index.
 * @param {number} ei - Its index in the section.
 * @returns {string} The row, as markup.
 */
function entryRowHtml(e, si, ei) {
	const edit = escapeHtml(_t('editor.hotstrings.click_to_edit'));
	const select = escapeHtml(_t('editor.hotstrings.select_entry') + ' ' + e.trigger);
	const more = escapeHtml(_t('editor.hotstrings.more_actions'));
	return (
		`<li class="entry-row${e.enabled === false ? ' off' : ''}" onmousedown="onRowMouseDown(event)" onclick="handleRowClick(event,${si},${ei})">` +
		`<label class="entry-cb-wrap"><input type="checkbox" class="entry-cb" data-si="${si}" data-ei="${ei}" aria-label="${select}" onclick="event.stopPropagation(); updateBulk()" onmousedown="event.stopPropagation()"></label>` +
		`<div class="e-trig"><button type="button" class="trig-lbl" data-f="trig" aria-keyshortcuts="${LIST_KEYS.SHORTCUTS}" title="${edit}">${dispTrig(e.trigger)}</button></div>` +
		`<div class="e-out-cell"><p class="e-out" data-f="out" title="${edit}">${dispOutput(e.output, e.template === true)}</p></div>` +
		entryTagsHtml(e) +
		`<button type="button" class="e-more icon-btn icon icon-more" aria-haspopup="dialog" aria-expanded="false" aria-label="${more} : ${escapeHtml(toShown(e.trigger))}" title="${more}" onclick="MENUS.entry(event,${si},${ei})"></button>` +
		'</li>'
	);
}
