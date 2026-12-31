// common/ui/hotstring_editor/clipboard_prefill.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Clipboard Prefill
 * DESCRIPTION:
 * A new hotstring starts with the text of the clipboard: copy a sentence, open
 * the form, name it. When the user opens the form of a new hotstring, the page
 * asks the host for the clipboard text and puts it in the replacement field,
 * says so in a line under it, and gives a button that empties the field again.
 *
 * FEATURES & RATIONALE:
 * 1. Asked only on the user's own action (the « + » of a section, the add
 *    shortcut), never on opening the window or on a duplicate.
 * 2. The host refuses content its owner marked as concealed (a password
 *    manager) before reading it; the page then opens empty, as before.
 * 3. An answer that comes late never replaces what was typed: it applies to the
 *    form that asked for it, while its replacement is still empty.
 * 4. The text is literal: a brace of the clipboard stays a brace.
 * 5. The selected text (selected_text.js) fills the form through the same
 *    writer and the same line, and may replace what the clipboard put there.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var CLIPBOARD_PREFILL = (function () {
	'use strict';

	// Beyond this a clipboard holds a document, not a replacement.
	const MAX_CHARS = 5000;

	// The form (its edEntry object) that waits for the clipboard.
	let waiting = null;
	// What this module put in the field last, or null once the form is reset.
	let filled = null;

	/** Hides the line that says where the text came from. */
	function reset() {
		waiting = null;
		filled = null;
		document.getElementById('clip-source').textContent = '';
		document.getElementById('clip-note').hidden = true;
	}

	/** Asks the host for the clipboard text of the form that has just opened. */
	function request() {
		waiting = edEntry;
		toLua('new_clipboard', { max_chars: MAX_CHARS });
	}

	/**
	 * Spells a text as a plain replacement: its braces as text, its line breaks as
	 * Enter and its tabs as Tab.
	 * @param {string} text - The text.
	 * @returns {string} The replacement.
	 */
	function spell(text) {
		return text
			.replace(/\r\n?/g, '\n')
			.replace(/[{}]/g, (brace) => '{' + brace + '}')
			.replace(/\n/g, '{Enter}')
			.replace(/\t/g, '{Tab}');
	}

	/**
	 * Says under the field where its text came from.
	 * @param {string} message - The line, in words.
	 * @param {boolean} clearable - Whether the button that empties the field shows.
	 */
	function note(message, clearable) {
		document.getElementById('clip-source').textContent = message;
		document.getElementById('clip-clear').hidden = !clearable;
		document.getElementById('clip-note').hidden = false;
		sayInForm(message);
	}

	/**
	 * Fills the replacement with a text and says where it came from.
	 * @param {string} text - The text.
	 * @param {string} message - The line under the field, in words.
	 */
	function fill(text, message) {
		waiting = null;
		filled = spell(text);
		SIDE_FORM.fill(() => setEditorContent(document.getElementById('e-out'), filled, false));
		TRIGGER_INSIGHT.showVerdict();
		note(message, true);
	}

	/** @returns {boolean} Whether the replacement holds nothing the user wrote. */
	function untouched() {
		const text = serializeEditor(document.getElementById('e-out'), isTemplateMode());
		return text === '' || text === filled;
	}

	/**
	 * Receives the host's answer.
	 * @param {{ok: boolean, text: ?string, reason: ?string}} result - The clipboard text, or why none.
	 * @returns {boolean} Whether the form took the text.
	 */
	function receive(result) {
		const asked = waiting;
		waiting = null;
		if (!asked || asked !== edEntry || !result || result.ok !== true) return false;
		if (!document.getElementById('entry-modal').classList.contains('on')) return false;
		const field = document.getElementById('e-out');
		// A copied line ends with a line break nobody meant to type.
		const text = String(result.text).replace(/[\r\n]+$/, '');
		if (!text.trim() || isTemplateMode() || serializeEditor(field, false) !== '') return false;
		fill(text, _t('editor.hotstrings.clipboard_filled'));
		return true;
	}

	/** Empties the field the clipboard filled and gives it the focus. */
	function clear() {
		const field = document.getElementById('e-out');
		SIDE_FORM.fill(() => setEditorContent(field, '', isTemplateMode()));
		reset();
		TRIGGER_INSIGHT.showVerdict();
		field.focus();
	}

	/** Wires the form once the page is ready. */
	function wire() {
		document.getElementById('clip-clear').addEventListener('click', clear);
		window.newEntryClipboard = receive;
	}

	return Object.freeze({ wire, request, reset, note, fill, spell, untouched, MAX_CHARS });
})();
