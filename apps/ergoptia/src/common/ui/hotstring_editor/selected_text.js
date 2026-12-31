// common/ui/hotstring_editor/selected_text.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Selected Text
 * DESCRIPTION:
 * The shortcut that opens the editor, pressed while a text is selected in any
 * application, starts a new hotstring with all of that text: it is in the
 * replacement field, and the caret is in the trigger field. With nothing
 * selected, the word at the caret takes its place, else the last word typed.
 *
 * The host reads the selection before this window takes the focus and hands it
 * over as an intent (openIntent in script.js) whose source is "selection", "word"
 * (at the caret), "typed" (the last one typed) or "none" (an empty form).
 *
 * FEATURES & RATIONALE:
 * 1. The whole text, its line breaks and its last one included, spelled as
 *    literal text like the clipboard's.
 * 2. Nothing the user wrote is lost: a form in progress stays as it is and the
 *    selected text becomes a draft, as it does while there is no section.
 * 3. A text over the limit is refused in words, never cut. The host refuses it
 *    before it crosses to the page, so the limit is also in the shared timing
 *    constants (hotstrings.editor_selection_max_chars); one check holds the two.
 * 4. A word is only a proposal: it fills a free form, and never disturbs a form
 *    in progress, keeps a draft or shows a message. Escape or one click removes it.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var SELECTED_TEXT = (function () {
	'use strict';

	// Beyond this a selection is a document, not a replacement.
	const MAX_CHARS = 20000;
	// The line under the field, by what filled it.
	const FILLED = {
		selection: 'editor.hotstrings.selection_filled',
		word: 'editor.hotstrings.word_filled',
		typed: 'editor.hotstrings.typed_word_filled',
		// Nothing to propose: the form opens empty, without the clipboard either.
		none: null
	};

	/**
	 * @param {string|undefined} source - An intent's source.
	 * @returns {boolean} Whether this module receives it.
	 */
	function handles(source) {
		return Object.prototype.hasOwnProperty.call(FILLED, source);
	}

	/** @returns {string} A number of characters as the page's language writes it. */
	function count(characters) {
		return characters.toLocaleString(document.documentElement.lang);
	}

	/** @returns {string} Why a text over the limit is not in the form. */
	function tooLong() {
		return _t('editor.hotstrings.selection_too_long').replace('{max}', count(MAX_CHARS));
	}

	/**
	 * A ticked Template box, which other results need, would read the braces of the
	 * selection as variables: such a form is one the user has begun.
	 * @returns {boolean} Whether the open form is a new one the user has not begun.
	 */
	function formIsFree() {
		return (
			(openModals.length ? openModals.length === 1 && openModals[0].id : SIDE_FORM.ID) ===
				SIDE_FORM.ID &&
			SIDE_FORM.isOpen() &&
			edEntry.ei === null &&
			serializeTrigEditor(document.getElementById('e-trig')) === '' &&
			!isTemplateMode() &&
			CLIPBOARD_PREFILL.untouched()
		);
	}

	/** Puts the text, or the reason it is refused, in the open form. */
	function fillForm(intent) {
		if (intent.too_long) CLIPBOARD_PREFILL.note(tooLong(), false);
		else if (FILLED[intent.source])
			CLIPBOARD_PREFILL.fill(intent.output, _t(FILLED[intent.source]));
		document.getElementById('e-trig').focus();
	}

	/** Keeps the text beside a form in progress, or until there is a section. */
	function keepAside(intent) {
		if (intent.too_long) return showAlert(tooLong());
		const section = D.sections.length ? D.sections[newEntrySection()].name : '';
		EDITOR_STORE.addDraft(section, CLIPBOARD_PREFILL.spell(intent.output), (kept) =>
			showAlert(
				_t(kept ? 'editor.hotstrings.selection_kept' : 'editor.hotstrings.selection_not_kept')
			)
		);
	}

	/**
	 * Starts a new hotstring with the selected text, the word at the caret or the last one typed.
	 * @param {{source: string, output: string, too_long: (boolean|undefined)}} intent - The selection
	 *   the host read; a text over the limit comes empty, with `too_long` set.
	 * @returns {boolean} Whether the opening is settled: false for a word no form took.
	 */
	function receive(intent) {
		if (D.sections.length && formIsFree()) fillForm(intent);
		else if (D.sections.length && !openModals.length && !SIDE_FORM.isChanged())
			setTimeout(() => {
				showAddEntry(newEntrySection(), false);
				fillForm(intent);
			}, ADD_ENTRY_DELAY_MS);
		else if (intent.source !== 'selection') return false;
		else keepAside(intent);
		return true;
	}

	/** Writes the help line that names the shortcut's use and the two limits. */
	function describe() {
		document.getElementById('new-entry-text').textContent = _t(
			'editor.hotstrings.new_from_text_hint'
		)
			.replace('{selected}', count(MAX_CHARS))
			.replace('{copied}', count(CLIPBOARD_PREFILL.MAX_CHARS));
		document.getElementById('new-entry-word').textContent = _t(
			'editor.hotstrings.new_from_word_hint'
		);
	}

	return Object.freeze({ handles, receive, describe, MAX_CHARS });
})();
