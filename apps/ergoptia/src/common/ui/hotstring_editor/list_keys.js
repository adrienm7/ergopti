// common/ui/hotstring_editor/list_keys.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — List Keyboard
 * DESCRIPTION:
 * Moves through the hotstring list with the keyboard alone: Up and Down go to
 * the previous or next hotstring, Home and End (or Ctrl/Cmd with Up and Down)
 * to the first or the last one shown, Enter edits it (the trigger is a
 * button), Delete deletes it after the usual confirmation and gives the focus
 * to the next one, and Ctrl+D (Cmd+D on macOS) duplicates it: the entry form
 * opens with its text and options and an empty trigger, which the trigger
 * suggestions then fill.
 *
 * FEATURES & RATIONALE:
 * 1. The keys act on the trigger button that has the focus, so typing in the
 *    search field or a form is never taken.
 * 2. Ctrl and Cmd both work on every system, as in the Studio history.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var LIST_KEYS = (function () {
	'use strict';

	// For assistive technologies: every chord a trigger button answers to.
	const SHORTCUTS = 'ArrowUp ArrowDown Home End Delete Control+D Meta+D';

	/** @returns {HTMLElement[]} The trigger buttons shown, in order. */
	function buttons() {
		return Array.from(document.querySelectorAll('#secs-container .trig-lbl'));
	}

	/**
	 * Reads the entry a trigger button stands for.
	 * @param {HTMLElement} button - A trigger button.
	 * @returns {{si: number, ei: number}} Its section and entry indices.
	 */
	function indicesOf(button) {
		const box = button.closest('.entry-row').querySelector('.entry-cb');
		return { si: Number(box.dataset.si), ei: Number(box.dataset.ei) };
	}

	/** Focuses the button at a position, kept in bounds. */
	function focusAt(index) {
		const list = buttons();
		if (!list.length) return;
		list[Math.max(0, Math.min(index, list.length - 1))].focus();
	}

	/**
	 * Opens the entry form as a copy of an entry, trigger left empty.
	 * @param {number} si - Section index.
	 * @param {number} ei - Entry index.
	 */
	function duplicate(si, ei) {
		const source = D.sections[si].entries[ei];
		showAddEntry(si, false);
		const template = source.template === true;
		document.getElementById('cb-template').checked = template;
		setEditorContent(document.getElementById('e-out'), source.output || '', template);
		document.getElementById('cb-word').checked = !!source.is_word;
		document.getElementById('cb-auto').checked = !!source.auto_expand;
		document.getElementById('cb-case').checked = !!source.is_case_sensitive;
		document.getElementById('cb-final').checked = !!source.final_result;
		updateCbDescs();
		refreshTemplateState();
		TRIGGER_INSIGHT.showVerdict();
	}

	/**
	 * Where a navigation key moves the focus.
	 * @param {string} key - The key.
	 * @param {boolean} mod - Whether Ctrl or Command is held.
	 * @param {number} at - The row the focus is on.
	 * @param {number} last - The last row.
	 * @returns {?number} The row, or null for another key.
	 */
	function focusTarget(key, mod, at, last) {
		if (key === 'Home' || (mod && key === 'ArrowUp')) return 0;
		if (key === 'End' || (mod && key === 'ArrowDown')) return last;
		if (key === 'ArrowUp') return at - 1;
		if (key === 'ArrowDown') return at + 1;
		return null;
	}

	/** Handles a key on a trigger button of the list. */
	function onKey(event) {
		const button = event.target;
		if (!button.classList || !button.classList.contains('trig-lbl')) return;
		const list = buttons();
		const at = list.indexOf(button);
		const mod = event.ctrlKey || event.metaKey;
		const target = focusTarget(event.key, mod, at, list.length - 1);
		const { si, ei } = indicesOf(button);
		if (target !== null) focusAt(target);
		else if (event.key === 'Delete' || (event.metaKey && event.key === 'Backspace'))
			delEntry(si, ei, () => focusAt(at));
		else if (mod && event.key.toLowerCase() === 'd') SIDE_FORM.leave(() => duplicate(si, ei));
		else return;
		event.preventDefault();
	}

	/** Wires the list once the page is ready. */
	function wire() {
		document.getElementById('secs-container').addEventListener('keydown', onKey);
	}

	return Object.freeze({ wire, SHORTCUTS, duplicate });
})();
