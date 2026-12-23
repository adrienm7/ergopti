// _shared/ui/hotstring_editor/test_zone.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Test Zone
 * DESCRIPTION:
 * A text area inside the entry form where the user types the trigger as in any
 * application and sees it expand with the hotstring as it stands in the form,
 * before saving: the same flags (« expand at once », word start, case), the
 * same end characters, the same output, a template rendered with the sample
 * values of its preview.
 *
 * FEATURES & RATIONALE:
 * 1. One matcher: an « at once » entry fires when the typed text ends with its
 *    trigger, any other one when an end character follows it; a word entry
 *    only at a word start (hotstring_trigger_conflicts.js judges with the
 *    same rules).
 * 2. A template is rendered by the editor's own preview (sample values, never
 *    the user's clipboard); a key token of a plain output is shown by name in
 *    brackets, since a text area cannot press it.
 * 3. Said politely (role="status") after each expansion.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var TEST_ZONE = (function () {
	'use strict';

	const WORD_CHAR = /[\p{L}\p{N}]/u;
	const LITERAL_BRACES = Object.freeze({ '{{}': '{', '{}}': '}' });

	/**
	 * Spells a plain output as a text area shows it.
	 * @param {string} output - The stored output ({Enter}, {Tab}, {{}, key tokens).
	 * @returns {string} The text.
	 */
	function plainText(output) {
		return output.replace(/\{\{\}|\{\}\}|\{([^{}]+)\}/g, (token, name) => {
			if (LITERAL_BRACES[token]) return LITERAL_BRACES[token];
			const key = normToken(name);
			if (key === 'Enter') return '\n';
			if (key === 'Tab') return '\t';
			return '[' + key + ']';
		});
	}

	/**
	 * Renders the form's output.
	 * @returns {string|null} The text, or null when the template cannot be previewed.
	 */
	function rendered() {
		const template = isTemplateMode();
		const output = serializeEditor(document.getElementById('e-out'), template);
		if (!template) return toDisplay(plainText(output));
		if (templatePendingReason() !== null) return null;
		const shown = templateModel().previewOf(output, hostOs());
		return shown.ok ? shown.text : null;
	}

	/**
	 * Finds where the trigger ends the typed text.
	 * @param {string} typed - The text area's text before the caret.
	 * @returns {{start: number, end: string}|null} The trigger's start and the end character kept.
	 */
	function match(typed) {
		const trigger = toDisplay(serializeTrigEditor(document.getElementById('e-trig')));
		if (!trigger) return null;
		const auto = document.getElementById('cb-auto').checked;
		const caseSensitive = document.getElementById('cb-case').checked;
		let body = typed;
		let end = '';
		if (!auto) {
			const last = Array.from(typed).pop();
			if (!last || !DEFAULT_TERMINATOR_CHARS.includes(last)) return null;
			end = last;
			body = typed.slice(0, typed.length - last.length);
		}
		const fold = (s) => (caseSensitive ? s : s.toLowerCase());
		if (!fold(body).endsWith(fold(trigger))) return null;
		const start = body.length - trigger.length;
		if (document.getElementById('cb-word').checked && start > 0) {
			const before = Array.from(body.slice(0, start)).pop();
			if (WORD_CHAR.test(before)) return null;
		}
		return { start, end };
	}

	/** Expands the trigger the user just typed. */
	function onInput(event) {
		if (event.isComposing) return;
		const area = event.target;
		const caret = area.selectionStart;
		const typed = area.value.slice(0, caret);
		const hit = match(typed);
		if (!hit) return;
		const text = rendered();
		if (text === null) return;
		const replaced = typed.slice(0, hit.start) + text + hit.end;
		area.value = replaced + area.value.slice(caret);
		area.setSelectionRange(replaced.length, replaced.length);
		document.getElementById('test-status').textContent = _t('editor.hotstrings.test_zone_fired');
	}

	/** Empties the area when the form opens. */
	function reset() {
		document.getElementById('test-input').value = '';
		document.getElementById('test-status').textContent = '';
	}

	/** Wires the area once the page is ready. */
	function wire() {
		document.getElementById('test-input').addEventListener('input', onInput);
	}

	return Object.freeze({ wire, reset, plainText, match });
})();
