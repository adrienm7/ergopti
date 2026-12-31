// packages/features/emulator/src/web/typing.js

/**
 * ==============================================================================
 * MODULE: Emulator Typing
 * DESCRIPTION:
 * What one key of the emulated layout does to the text: CapsWord capitalises
 * it, the magic key repeats a letter, the hotstring matcher expands, the
 * typography rules correct what stays, and the recorder measures it, in the
 * drivers' order. Each function takes the
 * emulator's state and pushes the operations a page applies.
 *
 * FEATURES & RATIONALE:
 * 1. Own text buffer, as the drivers: hotstrings and the repeat key read what
 *    the emulator typed since the last caret move, never the field.
 * 2. Every part is optional: an absent one leaves the text as the layout
 *    types it.
 * ==============================================================================
 */

import { capsWordKeyName } from '@ergopti/keyboard-web';
import { OPS } from './operations.js';

// ============================
// ======= 1/ Constants =======
// ============================

// Keys whose press moves the caret or the focus: the typed buffer is forgotten,
// as the drivers reset theirs on a caret move.
const BUFFER_RESET_KEYS = new Set([
	'ArrowLeft',
	'ArrowRight',
	'ArrowUp',
	'ArrowDown',
	'Home',
	'End',
	'PageUp',
	'PageDown',
	'Escape'
]);
// An edit with this end opens a word: the matcher reads the space as one of its letters.
const NO_BREAK_SPACE_END = /[\u00a0\u202f]$/;
// What one Backspace takes from the buffer.
const LAST_CHARACTER = /.$/su;
// The keys without text the hotstring matcher reads as end keys, by its names.
const END_KEY_NAMES = Object.freeze({ Enter: 'Enter', Tab: 'Tab' });
const END_KEY_TEXTS = Object.freeze({ Enter: '\n', Tab: '\t' });

// ============================
// ======= 2/ State ===========
// ============================

/**
 * @typedef {object} TypingState
 * @property {string} buffer - The text typed since the last caret move.
 * @property {object} [capsWord] - The CapsWord session.
 * @property {{magicKey: string, delimiterChars: unknown, resolve: Function}} [repeat]
 * @property {{matcher: object, undo?: object, expand?: Function}} [hotstrings]
 * @property {{engine: object, undo: object}} [typography] - The typography rules.
 * @property {boolean} startKnown - Whether the buffer begins at a word start.
 * @property {object} [recorder] - The metrics recorder.
 */

/**
 * Hands an event to the recorder, when there is one.
 * @param {TypingState} state
 * @param {object} event
 */
function record(state, event) {
	if (state.recorder) state.recorder.record(event);
}

/**
 * Drops the expansion or the correction a Backspace would take back.
 * @param {TypingState} state
 */
function clearUndo(state) {
	if (state.hotstrings && state.hotstrings.undo) state.hotstrings.undo.clear();
	if (state.typography) state.typography.undo.clear();
}

/**
 * Forgets the typed buffer: the caret moved, or another field took the focus.
 * @param {TypingState} state
 */
export function forget(state) {
	state.buffer = '';
	state.startKnown = false;
	clearUndo(state);
	if (state.typography) state.typography.engine.forget();
}

/**
 * Starts the buffer again at a known word start, although the caret stays in
 * its text: the typography rules still read what precedes.
 * @param {TypingState} state
 * @param {string} typed - What the key that ends the buffer types.
 */
function startAfter(state, typed) {
	if (state.typography) state.typography.engine.hold(state.buffer + typed);
	state.buffer = '';
	state.startKnown = true;
}

/**
 * Tells the page that CapsWord ended, when it did.
 * @param {{ended: boolean, reason: string|null}} result - A CapsWord session's answer.
 * @param {object[]} ops
 */
export function reportCapsWord(result, ops) {
	if (result.ended) ops.push({ op: OPS.CAPS_WORD, active: false, reason: result.reason });
}

// ============================
// ======= 3/ Characters ======
// ============================

/**
 * The expansion a character or an end key completes, or null.
 * @param {TypingState} state
 * @param {string} typed
 * @returns {object|null}
 */
function matchHotstring(state, typed) {
	return state.hotstrings ? state.hotstrings.matcher.match(state.buffer, typed) : null;
}

/**
 * Types an expansion in place of its trigger.
 * @param {TypingState} state
 * @param {object} expansion - The matcher's answer.
 * @param {string} typed - The character or key that completed the trigger.
 * @param {number} at
 * @param {object[]} ops
 */
function expand(state, expansion, typed, at, ops) {
	const { hotstrings } = state;
	const output = hotstrings.expand ? hotstrings.expand(expansion.insert).text : expansion.insert;
	const tail = expansion.consumedKey || typed.length !== 1 ? '' : typed;
	const text = output + tail;
	replaceEnd(state, expansion.deleteCount, text, at, ops);
	// A longer hotstring takes back what is really written, a date for its placeholder.
	if (hotstrings.matcher.applied) hotstrings.matcher.applied(state.buffer);
	if (state.typography) state.typography.undo.clear();
	if (hotstrings.undo) hotstrings.undo.record({ trigger: expansion.restore, insert: text, at });
}

/**
 * The text the repeat key types for the magic key now, or null.
 * @param {TypingState} state
 * @param {string} char
 * @returns {string|null}
 */
function repeatedText(state, char) {
	const { repeat, buffer } = state;
	if (!repeat || char !== repeat.magicKey) return null;
	const result = repeat.resolve(buffer + char, repeat.magicKey, {
		delimiterChars: repeat.delimiterChars
	});
	return result.fires ? result.replacement : null;
}

/**
 * Replaces the end of the text, as an expansion does.
 * @param {TypingState} state
 * @param {number} count - The characters taken away.
 * @param {string} text - The text put in their place.
 * @param {number} at
 * @param {object[]} ops
 */
function replaceEnd(state, count, text, at, ops) {
	// After an opening quotation mark the edit may begin before the buffer.
	state.buffer = state.buffer.slice(0, Math.max(0, state.buffer.length - count)) + text;
	if (count > 0) ops.push({ op: OPS.DELETE, count });
	ops.push({ op: OPS.INSERT, text });
	record(state, { kind: 'hotstring', at, code: null, text, deletes: count });
}

/**
 * Types the typographic form of a character, when the rules have one.
 * @param {TypingState} state
 * @param {string} char
 * @param {number} at
 * @param {object[]} ops
 * @returns {boolean} Whether they had one.
 */
function correct(state, char, at, ops) {
	if (!state.typography) return false;
	const { engine, undo } = state.typography;
	const edit = engine.typed(char, state.buffer, state.startKnown);
	if (edit === null) return false;
	// The character itself is not in the field yet.
	replaceEnd(state, edit.erase.length - char.length, edit.insert, at, ops);
	if (edit.undoable) undo.record({ trigger: edit.erase, insert: edit.insert, at });
	if (NO_BREAK_SPACE_END.test(edit.insert)) startAfter(state, '');
	return true;
}

/**
 * Types one character: a hotstring it completes wins over the repeat key,
 * which wins over its typographic form, then over the character itself.
 * @param {TypingState} state
 * @param {string} char
 * @param {string|null} code - The physical key.
 * @param {number} at
 * @param {object[]} ops
 */
function typeChar(state, char, code, at, ops) {
	const repeated = repeatedText(state, char);
	const expansion = matchHotstring(state, char);
	if (expansion) {
		expand(state, expansion, char, at, ops);
		return;
	}
	// A repeat leaves the last expansion for Backspace to take back.
	if (repeated === null) clearUndo(state);
	if (repeated === null && correct(state, char, at, ops)) return;
	const text = repeated ?? char;
	state.buffer += text;
	ops.push({ op: OPS.INSERT, text });
	record(state, { kind: repeated === null ? 'char' : 'repeat', at, code, text });
}

/**
 * Types the text of one press through CapsWord, then character by character.
 * @param {TypingState} state
 * @param {string} text - '' for a pending dead key.
 * @param {string|null} code - The physical key.
 * @param {number} at
 * @param {object[]} ops
 */
export function typeText(state, text, code, at, ops) {
	const { capsWord } = state;
	let out = text;
	if (capsWord && capsWord.active && text !== '') {
		const result = capsWord.typeText(text, at);
		out = result.text;
		reportCapsWord(result, ops);
	}
	if (out === '') {
		record(state, { kind: 'char', at, code, text: '' });
		return;
	}
	for (const char of out) typeChar(state, char, code, at, ops);
}

// ============================
// ======= 4/ Other keys ======
// ============================

/**
 * What Backspace takes back now: the last expansion or correction, or null.
 * @param {TypingState} state
 * @param {number} at
 * @returns {{deleteCount: number, insert: string}|null}
 */
function takenBack(state, at) {
	const { hotstrings, typography } = state;
	const expansion = hotstrings && hotstrings.undo ? hotstrings.undo.backspace(at) : null;
	if (expansion || !typography) return expansion;
	const correction = typography.undo.backspace(at);
	if (correction) typography.engine.undone(correction.insert);
	return correction;
}

/**
 * Backspace: takes the last expansion or correction back, or erases a character.
 * @param {TypingState} state
 * @param {string} code
 * @param {number} at
 * @param {object[]} ops
 */
function backspace(state, code, at, ops) {
	const edit = takenBack(state, at);
	if (edit) {
		replaceEnd(state, edit.deleteCount, edit.insert, at, ops);
		return;
	}
	const erased = LAST_CHARACTER.exec(state.buffer)?.[0] ?? '';
	state.buffer = state.buffer.slice(0, state.buffer.length - erased.length);
	if (state.typography) state.typography.engine.erased(erased || null, state.buffer === '');
	ops.push({ op: OPS.PASS, code });
	record(state, { kind: 'backspace', at, code });
}

/**
 * Presses a key that types no text: one of CapsWord's exit keys, of the
 * matcher's end keys, or a key left to the browser.
 * @param {TypingState} state
 * @param {string} code
 * @param {number} at
 * @param {object[]} ops
 */
export function keyWithoutText(state, code, at, ops) {
	const { capsWord } = state;
	const name = capsWordKeyName(code);
	if (capsWord && capsWord.active && name !== null)
		reportCapsWord(capsWord.pressKey(name, at), ops);
	if (code === 'Backspace') {
		backspace(state, code, at, ops);
		return;
	}
	const isEndKey = Object.hasOwn(END_KEY_NAMES, code);
	const expansion = isEndKey ? matchHotstring(state, END_KEY_NAMES[code]) : null;
	if (expansion) expand(state, expansion, END_KEY_NAMES[code], at, ops);
	if (isEndKey) {
		clearUndo(state);
		startAfter(state, expansion && expansion.consumedKey ? '' : END_KEY_TEXTS[code]);
	} else if (BUFFER_RESET_KEYS.has(code)) forget(state);
	if (!expansion || !expansion.consumedKey) ops.push({ op: OPS.PASS, code });
}
