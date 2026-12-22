// packages/features/emulator/src/web/typing.js

/**
 * ==============================================================================
 * MODULE: Emulator Typing
 * DESCRIPTION:
 * What one key of the emulated layout does to the text: CapsWord capitalises
 * it, the magic key repeats a letter, the hotstring matcher expands, and the
 * recorder measures it, in the drivers' order. Each function takes the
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
// The keys without text the hotstring matcher reads as end keys, by its names.
const END_KEY_NAMES = Object.freeze({ Enter: 'Enter', Tab: 'Tab' });

// ============================
// ======= 2/ State ===========
// ============================

/**
 * @typedef {object} TypingState
 * @property {string} buffer - The text typed since the last caret move.
 * @property {object} [capsWord] - The CapsWord session.
 * @property {{magicKey: string, delimiterChars: unknown, resolve: Function}} [repeat]
 * @property {{matcher: object, undo?: object, expand?: Function}} [hotstrings]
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
 * Drops the expansion a Backspace would take back.
 * @param {TypingState} state
 */
function clearUndo(state) {
	if (state.hotstrings && state.hotstrings.undo) state.hotstrings.undo.clear();
}

/**
 * Forgets the typed buffer: the caret moved, or another field took the focus.
 * @param {TypingState} state
 */
export function forget(state) {
	state.buffer = '';
	clearUndo(state);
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
	state.buffer = state.buffer.slice(0, state.buffer.length - expansion.deleteCount) + text;
	if (expansion.deleteCount > 0) ops.push({ op: OPS.DELETE, count: expansion.deleteCount });
	ops.push({ op: OPS.INSERT, text });
	if (hotstrings.undo) hotstrings.undo.record({ trigger: expansion.restore, insert: text, at });
	record(state, { kind: 'hotstring', at, code: null, text, deletes: expansion.deleteCount });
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
 * Types one character: a hotstring it completes wins over the repeat key,
 * which wins over the character itself.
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
 * Backspace: takes the last expansion back, or erases a character.
 * @param {TypingState} state
 * @param {string} code
 * @param {number} at
 * @param {object[]} ops
 */
function backspace(state, code, at, ops) {
	const { hotstrings, buffer } = state;
	const edit = hotstrings && hotstrings.undo ? hotstrings.undo.backspace(at) : null;
	if (edit) {
		ops.push({ op: OPS.DELETE, count: edit.deleteCount }, { op: OPS.INSERT, text: edit.insert });
		state.buffer = buffer.slice(0, buffer.length - edit.deleteCount) + edit.insert;
		record(state, {
			kind: 'hotstring',
			at,
			code: null,
			text: edit.insert,
			deletes: edit.deleteCount
		});
		return;
	}
	state.buffer = buffer.slice(0, -1);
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
	if (isEndKey || BUFFER_RESET_KEYS.has(code)) forget(state);
	if (!expansion || !expansion.consumedKey) ops.push({ op: OPS.PASS, code });
}
