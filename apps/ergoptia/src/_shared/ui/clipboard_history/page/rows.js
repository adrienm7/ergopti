// _shared/ui/clipboard_history/page/rows.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Rows
 * DESCRIPTION:
 * Draws one copy of the list: its first line, its time and application, what
 * marks it (pinned, sensitive, chosen), and the keycap of the first nine.
 * ==============================================================================
 */

/* global CLIPBOARD_HISTORY_PAGE */
(function (page) {
	'use strict';

	var KEYCAPS = 9;

	function span(className, text) {
		var element = document.createElement('span');
		element.className = className;
		element.textContent = text;
		return element;
	}

	/** The digit keys of the user's own layout, the host's labels when it has them. */
	function keycap(index) {
		var keys = page.state.keys;
		var digit = Array.isArray(keys.digits) ? keys.digits[index] : String(index + 1);
		return span('keycap', keys.modifier_label + digit);
	}

	/**
	 * One row of the list.
	 * @param {object} clip
	 * @param {number} index Its place in the list.
	 * @param {boolean} active
	 * @returns {HTMLLIElement}
	 */
	function row(clip, index, active) {
		var item = document.createElement('li');
		var chosen = page.chosen.indexOf(clip.id);
		item.id = 'copy-' + clip.id;
		item.dataset.id = String(clip.id);
		item.setAttribute('role', 'option');
		item.setAttribute('aria-selected', String(chosen >= 0));
		if (active) item.className = 'active';
		item.appendChild(span('brief', page.brief(clip)));
		var marks = [];
		if (chosen >= 0) marks.push(page.fill('clipboard_history.chosen_mark', chosen + 1));
		if (clip.pinned) marks.push(page.t('clipboard_history.pinned'));
		if (clip.sensitive) marks.push(page.t('clipboard_history.sensitive'));
		marks.push(page.moment(clip));
		if (clip.label) marks.push(clip.label);
		item.appendChild(span('facts', marks.join(' · ')));
		if (index < KEYCAPS) item.appendChild(keycap(index));
		return item;
	}

	Object.assign(page, { row: row });
})(CLIPBOARD_HISTORY_PAGE);
