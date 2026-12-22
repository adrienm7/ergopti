// _shared/ui/hotstring_editor/clipboard_prefill.js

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

	/** Hides the line that says where the text came from. */
	function reset() {
		waiting = null;
		document.getElementById('clip-note').hidden = true;
	}

	/** Asks the host for the clipboard text of the form that has just opened. */
	function request() {
		waiting = edEntry;
		toLua('new_clipboard', { max_chars: MAX_CHARS });
	}

	/**
	 * Spells a copied text as a plain replacement: its braces as text, its line
	 * breaks as Enter, without the line break a copied line ends with.
	 * @param {string} text - The clipboard text.
	 * @returns {string} The replacement.
	 */
	function spell(text) {
		return text
			.replace(/\r\n?/g, '\n')
			.replace(/\n+$/, '')
			.replace(/[{}]/g, (brace) => '{' + brace + '}')
			.replace(/\n/g, '{Enter}')
			.replace(/\t/g, '{Tab}');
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
		const text = spell(String(result.text));
		if (!text.trim() || isTemplateMode() || serializeEditor(field, false) !== '') return false;
		setEditorContent(field, text, false);
		document.getElementById('clip-note').hidden = false;
		TRIGGER_INSIGHT.showVerdict();
		return true;
	}

	/** Empties the field the clipboard filled and gives it the focus. */
	function clear() {
		const field = document.getElementById('e-out');
		setEditorContent(field, '', isTemplateMode());
		reset();
		TRIGGER_INSIGHT.showVerdict();
		field.focus();
	}

	/** Wires the form once the page is ready. */
	function wire() {
		document.getElementById('clip-clear').addEventListener('click', clear);
		window.newEntryClipboard = receive;
	}

	return Object.freeze({ wire, request, reset, MAX_CHARS });
})();
