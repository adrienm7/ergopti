// tools/test/screen-reader/control-phrases.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Control Phrases
 * DESCRIPTION:
 * Judges what a real screen reader said when a control took the focus (its name,
 * role, state and value), and when an arrow moved through the list a field drives.
 * Pure, on the words of phrases.cjs: test-screen-reader-phrases.cjs proves it
 * without a reader.
 * ==============================================================================
 */

'use strict';

const { ROLE_WORDS, holdsName, normalize } = require('./phrases.cjs');

// The states said with one word: the state, its value, the readers' words, the fault.
const STATES = Object.freeze([
	['expanded', true, /\bexpanded\b/, 'not said expanded'],
	['expanded', false, /\bcollapsed\b/, 'not said collapsed'],
	['disabled', true, /\b(unavailable|dimmed|disabled|grayed|greyed)\b/, 'not said unavailable']
]);

/**
 * Why a phrase does not say whether a control is checked or pressed, or null.
 * @param {string} phrase - Normalized.
 * @param {{checked?: boolean|'mixed', pressed?: boolean}} control
 * @returns {string|null}
 */
function markMismatch(phrase, control) {
	if (control.checked === true) {
		const saidUnchecked = /\b(not checked|unchecked)\b/.test(phrase);
		const saidChecked = /\bchecked\b/.test(phrase.replace(/\b(not checked|unchecked)\b/g, ''));
		if (saidUnchecked || !(saidChecked || /\b(on|selected)\b/.test(phrase)))
			return 'not said checked';
	}
	if (control.checked === false && !/\b(not checked|unchecked|off|not selected)\b/.test(phrase))
		return 'not said unchecked';
	if (control.pressed === true && !/\b(pressed|selected|on)\b/.test(phrase))
		return 'not said pressed';
	return null;
}

/**
 * Why a phrase of Orca does not say of a combo box that a list opens and what is
 * chosen in it, or null.
 * @param {string} phrase - Normalized.
 * @param {{value?: string}} control
 * @returns {string|null}
 */
function orcaComboMismatch(phrase, control) {
	if (!/\bopens (popup|listbox|menu|tree|grid|dialog)\b/.test(phrase))
		return 'not said to open a list';
	if (control.value && !holdsName(phrase, control.value))
		return 'not its value « ' + control.value + ' »';
	return null;
}

/**
 * Why the phrases said when a control took the focus do not announce it, or
 * null when they do: its name, a word for its role, and its checked, pressed,
 * expanded or disabled state when it has one. Orca says « expanded » of a combo
 * box only from inside it (51.1, _generate_combo_box): on the box itself it says
 * that a list opens and what is chosen, as for the native ones of GTK, so that is
 * what it is held to.
 * @param {string} spoken - Every phrase said after the key, joined.
 * @param {{role: string, name: string, checked?: boolean|'mixed', pressed?: boolean,
 *   expanded?: boolean, disabled?: boolean, value?: string}} control
 * @param {string} [reader] - The reader's name.
 * @returns {string|null}
 */
function controlMismatch(spoken, control, reader = '') {
	const phrase = normalize(spoken);
	// A focusable element with no widget role (a scrolling text, a heading the
	// page moves the focus to) is read by its content, which its snapshot
	// does not name: nothing to compare.
	if (!ROLE_WORDS[control.role] && !normalize(control.name)) return null;
	if (!control.name || !normalize(control.name)) return 'the control has no accessible name';
	// A name of symbols alone (« ↺ ») is said as the symbol's own name
	// (« anticlockwise open circle arrow »), not as what the control does.
	if (!/[\p{L}\p{N}]/u.test(control.name)) return 'its name « ' + control.name + ' » has no word';
	if (!holdsName(phrase, control.name)) return 'not its name « ' + control.name + ' »';
	const words = ROLE_WORDS[control.role];
	if (words && !words.test(phrase)) return 'no role word for ' + control.role;
	const combo = reader === 'orca' && control.role === 'combobox';
	return (
		markMismatch(phrase, control) ??
		(combo ? orcaComboMismatch(phrase, control) : null) ??
		STATES.find(
			([state, value, words]) =>
				control[state] === value && !words.test(phrase) && !(combo && value && state === 'expanded')
		)?.[3] ??
		null
	);
}

/**
 * Why the phrases said as an arrow moved through the list a field drives do not
 * tell which choice is active, or null when they do. The focus stays in the field,
 * so nothing else tells a blind user where they are.
 *
 * A search field is refused as such. WebKit, the engine of the windows on Linux and
 * macOS, follows the active choice of a combo box and of a text box, never of a search
 * field: with Orca 51.1, WebKitGTK 2.52.6 said nothing of it, and its page crashed when
 * the field also named its list (aria-controls). Chromium and Firefox say it.
 * @param {string} spoken - Every phrase said after the key, joined.
 * @param {string} role - The field's role.
 * @param {string|null} choice - The active choice's name; null when the field points at none.
 * @returns {string|null}
 */
function choiceMismatch(spoken, role, choice) {
	if (role === 'searchbox') return 'a search field tells no active choice in WebKit';
	if (choice === null) return 'the arrow points at no choice';
	if (!normalize(choice)) return 'the active choice has no accessible name';
	return holdsName(normalize(spoken), choice)
		? null
		: 'active choice not said: « ' + choice.slice(0, 80) + ' »';
}

/**
 * Why the phrases said at a list reached straight from the combo box that drives it do not
 * announce it, or null when they do. Orca takes that list for the field's own: it leaves
 * out the list and says the active choice alone (scripts/web/speech_generator.py,
 * isItemForEditableComboBox), as it does for an arrow pressed in the field. It is then held
 * to that choice. From any other control it says the list, as the other readers always do.
 * @param {string} spoken - Every phrase said after the key, joined.
 * @param {{role: string, name: string}} control - The list.
 * @param {string} choice - Its active choice (choiceAfterField in dry-reader.cjs).
 * @param {string} reader - The reader's name.
 * @returns {string|null}
 */
function listAfterFieldMismatch(spoken, control, choice, reader) {
	const mismatch = controlMismatch(spoken, control, reader);
	return mismatch && reader === 'orca' ? choiceMismatch(spoken, 'combobox', choice) : mismatch;
}

module.exports = { choiceMismatch, controlMismatch, listAfterFieldMismatch };
