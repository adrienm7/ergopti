// packages/features/emulator/src/web/operations.js

/**
 * ==============================================================================
 * MODULE: Emulator Operations
 * DESCRIPTION:
 * The vocabulary of what the emulator tells a page to do: each operation is
 * `{ op, ...fields }`, applied in order (applyOps for the ones a text field
 * can take).
 * ==============================================================================
 */

/** The operations the emulator emits. */
export const OPS = Object.freeze({
	INSERT: 'insert', // { text }: insert at the caret
	DELETE: 'delete', // { count }: delete count UTF-16 units before the caret
	PASS: 'pass', // { code }: let the browser handle the physical key
	KEY: 'key', // { key, mods }: a keystroke the page applies (arrows, Home, selection)
	SHORTCUT: 'shortcut', // { mods, char }: a chord the OS would receive
	ACTION: 'action', // { action, labelKey? }: a system action, to show not run
	LAYER: 'layer', // { layer, active }
	CAPS_WORD: 'caps_word' // { active, reason }
});
