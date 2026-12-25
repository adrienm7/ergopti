// packages/features/emulator/src/web/text_field.js

/**
 * ==============================================================================
 * MODULE: Emulator Text Field Model
 * DESCRIPTION:
 * Applies the emulator's operations to a plain text state ({value, start,
 * end}), as a textarea would: inserts and deletions at the caret, the
 * navigation layer's keystrokes (arrows, Home, End, with Shift selecting and
 * Ctrl moving by word) and the keys left to the browser that edit text
 * (Backspace, Delete, Enter). A synthetic KeyboardEvent moves no caret, so a
 * page that shows the emulation applies the keystrokes itself, through this.
 *
 * FEATURES & RATIONALE:
 * 1. Pure: the page reads the field into a state, applies, writes it back.
 * 2. Operations it cannot apply (a shortcut, a system action) are returned
 *    untouched, for the page to show.
 * ==============================================================================
 */

// ============================
// ======= 1/ Helpers =========
// ============================

const WORD = /[\p{L}\p{N}_]/u;

// charAt gives '' beyond the text, which is no letter of a word.
function wordLeft(value, at) {
	let i = at;
	while (i > 0 && !WORD.test(value.charAt(i - 1))) i -= 1;
	while (WORD.test(value.charAt(i - 1))) i -= 1;
	return i;
}

function wordRight(value, at) {
	let i = at;
	while (i < value.length && !WORD.test(value.charAt(i))) i += 1;
	while (WORD.test(value.charAt(i))) i += 1;
	return i;
}

function lineStart(value, at) {
	// A search from before the text would still read its first character.
	return at === 0 ? 0 : value.lastIndexOf('\n', at - 1) + 1;
}

function lineEnd(value, at) {
	const next = value.indexOf('\n', at);
	return next < 0 ? value.length : next;
}

function replace(state, from, to, text) {
	const value = state.value.slice(0, from) + text + state.value.slice(to);
	const caret = from + text.length;
	return { value, start: caret, end: caret, anchor: caret };
}

// Where a navigation key moves the caret's moving end.
function target(value, head, key, ctrl) {
	switch (key) {
		case 'ArrowLeft':
			return ctrl ? wordLeft(value, head) : Math.max(0, head - 1);
		case 'ArrowRight':
			return ctrl ? wordRight(value, head) : Math.min(value.length, head + 1);
		case 'Home':
			return ctrl ? 0 : lineStart(value, head);
		case 'End':
			return ctrl ? value.length : lineEnd(value, head);
		case 'ArrowUp':
			return ctrl
				? head
				: lineStart(value, head) > 0
					? lineStart(value, lineStart(value, head) - 1)
					: 0;
		case 'ArrowDown':
			return ctrl ? head : Math.min(value.length, lineEnd(value, head) + 1);
		default:
			return null;
	}
}

// The state once Backspace has erased the selection, or what precedes the caret.
function backspace(state, ctrl) {
	const { value, start, end } = state;
	if (start !== end) return replace(state, start, end, '');
	if (start === 0) return state;
	return replace(state, ctrl ? wordLeft(value, start) : start - 1, start, '');
}

// The state once Delete has erased the selection, or what follows the caret.
function deleteForward(state, ctrl) {
	const { value, start, end } = state;
	if (start !== end) return replace(state, start, end, '');
	return replace(state, start, ctrl ? wordRight(value, end) : end + 1, '');
}

// The state once a navigation key has moved the caret, or null for another key.
function move(state, name, ctrl, shift) {
	const { value, start, end } = state;
	const anchor = state.anchor ?? start;
	const head = anchor === start ? end : start;
	// A bare arrow leaves a selection at the edge it points to.
	if (start !== end && !shift && !ctrl && (name === 'ArrowLeft' || name === 'ArrowRight')) {
		const edge = name === 'ArrowLeft' ? start : end;
		return { value, start: edge, end: edge, anchor: edge };
	}
	const moved = target(value, head, name, ctrl);
	if (moved === null) return null;
	if (!shift) return { value, start: moved, end: moved, anchor: moved };
	return { value, start: Math.min(anchor, moved), end: Math.max(anchor, moved), anchor };
}

function key(state, name, mods) {
	const ctrl = mods?.includes('ctrl');
	if (name === 'Backspace') return backspace(state, ctrl);
	if (name === 'Delete') return deleteForward(state, ctrl);
	if (name === 'Enter') return replace(state, state.start, state.end, '\n');
	return move(state, name, ctrl, mods?.includes('shift'));
}

// ============================
// ======= 2/ Apply ===========
// ============================

/**
 * Applies operations to a text state.
 * @param {{value: string, start: number, end: number, anchor?: number}} state
 * @param {object[]} ops - The emulator's operations.
 * @returns {{state: {value: string, start: number, end: number, anchor: number}, rest: object[]}}
 *   The new state, and the operations a text field cannot apply (to show).
 */
export function applyOps(state, ops) {
	if (!state || typeof state.value !== 'string')
		throw new TypeError('applyOps: a text state is required');
	let current = { anchor: state.start, ...state };
	const rest = [];
	for (const op of ops) {
		if (op.op === 'insert') current = replace(current, current.start, current.end, op.text);
		else if (op.op === 'delete') {
			const from = Math.max(0, current.start - op.count);
			current = replace(current, from, current.end, '');
		} else if (op.op === 'key' || op.op === 'pass') {
			const next = key(current, op.op === 'key' ? op.key : op.code, op.mods);
			if (next === null) rest.push(op);
			else current = next;
		} else rest.push(op);
	}
	return { state: current, rest };
}
