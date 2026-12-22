// _shared/ui/hotstring_editor/entry_row.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Entry Row
 * DESCRIPTION:
 * The markup of one hotstring of the list: its box, its trigger, its replacement,
 * the options it has and its delete button. script.js draws the sections and
 * handles the clicks.
 * ==============================================================================
 */

// The options shown as a tag: the form field that sets it, whether an entry has
// it, and its label.
const ENTRY_TAGS = [
	['cb-word', (e) => e.is_word, 'editor.hotstrings.tag_word'],
	['cb-auto', (e) => e.auto_expand, 'editor.hotstrings.tag_auto'],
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
		([field, , key]) => '<li class="tag on" data-f="' + field + '">' + escapeHtml(_t(key)) + '</li>'
	);
	if (typeof e.priority === 'number')
		tags.push('<li class="tag on tag-prio" data-f="prio">P' + e.priority + '</li>');
	return '<ul class="e-tags">' + tags.join('') + TRIGGER_INSIGHT.badge(e) + '</ul>';
}

/**
 * Draws the row of an entry.
 * @param {Object} e - The entry.
 * @param {number} si - Its section's index.
 * @param {number} ei - Its index in the section.
 * @returns {string} The row, as markup.
 */
function entryRowHtml(e, si, ei) {
	let html =
		'<li class="entry-row' +
		(e.enabled === false ? ' off' : '') +
		'" onmousedown="onRowMouseDown(event)" onclick="handleRowClick(event,' +
		si +
		',' +
		ei +
		')">';
	html +=
		'<label class="entry-cb-wrap"><input type="checkbox" class="entry-cb" data-si="' +
		si +
		'" data-ei="' +
		ei +
		'" aria-label="' +
		escapeHtml(_t('editor.hotstrings.select_entry') + ' ' + e.trigger) +
		'" onclick="event.stopPropagation(); updateBulk()" onmousedown="event.stopPropagation()"></label>';
	html +=
		'<div class="e-trig"><button type="button" class="trig-lbl" data-f="trig" aria-keyshortcuts="' +
		LIST_KEYS.SHORTCUTS +
		'" title="' +
		escapeHtml(_t('editor.hotstrings.click_to_edit')) +
		'">' +
		dispTrig(e.trigger) +
		'</button></div>';
	html += '<span class="e-arrow" aria-hidden="true">→</span>';
	html +=
		'<div class="e-out-cell"><p class="e-out" data-f="out" title="' +
		escapeHtml(_t('editor.hotstrings.click_to_edit')) +
		'">' +
		dispOutput(e.output, e.template === true) +
		'</p></div>';
	html += entryTagsHtml(e);
	html +=
		'<button type="button" class="e-del" aria-label="' +
		escapeHtml(_t('common.delete') + ' ' + e.trigger) +
		'" title="' +
		escapeHtml(_t('common.delete')) +
		'" onclick="delEntryStop(event,' +
		si +
		',' +
		ei +
		')">✕</button>';
	html += '</li>';
	return html;
}
