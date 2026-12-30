// tools/test/lib/mutation-keyboard-map-snapshot.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Snapshot
 * DESCRIPTION:
 * A host snapshot of « My keyboard » holding one setting of every family, a
 * conflict, settings switched off or refused and one kept to a program.
 * ==============================================================================
 */

'use strict';

const LEVELS = {
	base: { KeyA: 'q', KeyS: 's', KeyE: 'e', KeyK: 'k', Quote: { dead: '^' }, Space: ' ' },
	shift: { KeyA: 'Q' },
	altgr: { KeyA: ' @ ' }
};

const LABELS = {
	copy: 'Copy',
	paste: 'Paste',
	find: 'Énorme Search',
	undo: 'Undo',
	open: 'Open'
};

const row = (family, keys, more) => ({ family, keys, on: true, ...more });
const step = (key, ...modifiers) => ({ key, modifiers });

/** One setting of every family, in an order the list does not keep. */
const ROWS = [
	row('tap_hold', ['left_alt'], { hold: true, opens: 'nav', ref: 'alt' }),
	row('tap_hold', ['caps_lock'], { action: 'copy', ref: 'caps' }),
	row('taps', undefined, { steps: [step(undefined, 'shift')], taps: 2, action: 'undo' }),
	row('pair', ['left_alt', 'caps_lock'], { action: 'paste', ref: 'pair' }),
	row('chord', ['KeyS', 'KeyE'], { action: 'copy' }),
	row('release', ['KeyS', 'KeyK'], { action: 'copy' }),
	row('sequence', undefined, { steps: [step('KeyK', 'ctrl'), step('KeyS')], action: 'open' }),
	row('shortcut', ['char:s'], { modifiers: ['ctrl'], action: 'find', ref: 'find' }),
	row('script', ['alt_gr', 'backspace'], { action: 'undo' }),
	row('layer', ['caps_lock'], { layer: 'nav', binding: 'arrow_up' }),
	row('gesture', [], { where: 'Swipe up', action: 'undo' }),
	row('tap_hold', ['tab'], { action: 'copy', on: false }),
	row('key', ['Backquote'], {
		action: 'copy',
		scope: 'only',
		apps: ['Code.exe', 'vim'],
		ref: 'quote'
	}),
	row('sequence', undefined, { where: 'x then y', action: 'copy', on: false, refused: true })
];

/** @param {object} [more] Fields given over the snapshot. */
const snapshot = (more = {}) => ({
	schema: 1,
	os: 'windows',
	paused: false,
	layout: 'Ergo',
	levels: LEVELS,
	labels: LABELS,
	rows: ROWS,
	...more
});

module.exports = { LABELS, LEVELS, ROWS, row, snapshot, step };
