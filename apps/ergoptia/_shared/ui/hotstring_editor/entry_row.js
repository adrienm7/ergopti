// _shared/ui/hotstring_editor/entry_row.js

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Entry Row
 * DESCRIPTION:
 * The markup of one entry of the hotstring editor's list. A classic script,
 * loaded before script.js: it reads that page's catalogue (D), its strings (_t)
 * and its trigger and output formats when a row is drawn.
 * ==============================================================================
 */

/**
 * The markup of one entry.
 * @param {number} si - The section's index.
 * @param {number} ei - The entry's index in its section.
 * @returns {string}
 */
// eslint-disable-next-line no-unused-vars -- script.js draws the list with it.
function rowHtml(si, ei) {
	const e = D.sections[si].entries[ei];
	let html = '';
	html +=
		'<li class="entry-row" onmousedown="onRowMouseDown(event)" onclick="handleRowClick(event,' +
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
		'<div class="e-trig"><button type="button" class="trig-lbl" data-f="trig" title="' +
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
	// The options the entry has, as a list of tags.
	const tag = (field, key) =>
		'<li class="tag on" data-f="' + field + '">' + escapeHtml(_t(key)) + '</li>';
	html += '<ul class="e-tags">';
	if (e.is_word) html += tag('cb-word', 'editor.hotstrings.tag_word');
	if (e.auto_expand) html += tag('cb-auto', 'editor.hotstrings.tag_auto');
	if (e.is_case_sensitive) html += tag('cb-case', 'editor.hotstrings.tag_case');
	if (e.final_result) html += tag('cb-final', 'editor.hotstrings.tag_final');
	if (e.template === true) html += tag('cb-template', 'editor.hotstrings.tag_template');
	if (e.action) html += tag('e-action', 'editor.hotstrings.tag_action');
	if (typeof e.priority === 'number')
		html += '<li class="tag on tag-prio" data-f="prio">P' + e.priority + '</li>';
	html += '</ul>';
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
	return html + '</li>';
}
