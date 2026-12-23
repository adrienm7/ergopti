// packages/layout/keyviz/src/common/geometries/apple.js

/**
 * ==============================================================================
 * MODULE: Apple Geometries
 * DESCRIPTION:
 * The keyboards Apple ships: the compact one, which a MacBook and the Magic
 * Keyboard share, and the main block of the Magic Keyboard with keypad, each in
 * ISO and ANSI.
 *
 * FEATURES & RATIONALE:
 * 1. Measured, not remembered: every width was read on Apple's own product
 *    photographs taken from above (the French MXCL3F and MK2C3F, the American
 *    MXCL3 and MK2C3) and agrees with a quarter of a unit within 0.02.
 *    tests/common/unit/reference_widths.js holds them, row by row.
 * 2. The board is 14.5 units wide, half a unit less than a PC's: Backspace is
 *    1.5 units, the right Shift 2.25 and the ISO Enter 1 over 0.75.
 * 3. The bottom row is where they differ. Compact: Fn, Control and Option of one
 *    unit, Command 1.25, a space bar of 5. With keypad: no Fn, 1.5, 1.25 and
 *    1.5, a space bar of 6.
 * 4. The codes are the browser's: Option is Alt, Command is Meta. Command is
 *    under the thumb, where a PC has Alt, and so is the right Option, which is
 *    a PC's AltGr.
 * ==============================================================================
 */

import { charted, freezeGeometry, row } from './build.js';
import { BOTTOM, DIGITS, FUNCTION_KEYS, HOME, TOP, fn } from './rows.js';

const thumb = (key, hand) => ({ ...key, hand, finger: 'thumb' });
const pinky = (key, hand) => ({ ...key, hand, finger: 'pinky' });

/** Fn, Control, Option, Command, Space, Command, Option, arrows in half height. */
function compactBottom(y) {
	return [
		...row(y, 0, [
			fn('Fn', 'fn'),
			fn('ControlLeft', 'control'),
			pinky(fn('AltLeft', 'option'), 'left'),
			thumb(fn('MetaLeft', 'command', 1.25), 'left'),
			fn('Space', 'space', 5),
			thumb(fn('MetaRight', 'command', 1.25), 'right'),
			thumb(fn('AltRight', 'option'), 'right'),
			fn('ArrowLeft', 'arrow_left')
		]),
		charted({ ...fn('ArrowUp', 'arrow_up'), x: 12.5, y, h: 0.5 }),
		charted({ ...fn('ArrowDown', 'arrow_down'), x: 12.5, y: y + 0.5, h: 0.5 }),
		charted({ ...fn('ArrowRight', 'arrow_right'), x: 13.5, y })
	];
}

/** Control, Option, Command, Space, Command, Option, Control. */
function keypadBottom(y) {
	return row(y, 0, [
		fn('ControlLeft', 'control', 1.5),
		pinky(fn('AltLeft', 'option', 1.25), 'left'),
		thumb(fn('MetaLeft', 'command', 1.5), 'left'),
		fn('Space', 'space', 6),
		thumb(fn('MetaRight', 'command', 1.5), 'right'),
		thumb(fn('AltRight', 'option', 1.25), 'right'),
		fn('ControlRight', 'control', 1.5)
	]);
}

const numberRow = () =>
	row(0, 0, ['Backquote', ...DIGITS, 'Minus', 'Equal', fn('Backspace', 'backspace', 1.5)]);

/** ISO: the L Enter of 1 unit over 0.75, the extra key left of Z. */
function isoRows(bottom) {
	return [
		...numberRow(),
		...row(1, 0, [fn('Tab', 'tab', 1.5), ...TOP, 'BracketLeft', 'BracketRight']),
		charted({ ...fn('Enter', 'enter'), x: 13.5, y: 1, h: 2, bottom: { x: 13.75, w: 0.75 } }),
		...row(2, 0, [fn('CapsLock', 'caps_lock', 1.75), ...HOME, 'Quote', 'Backslash']),
		...row(3, 0, [
			fn('ShiftLeft', 'shift', 1.25),
			'IntlBackslash',
			...BOTTOM,
			fn('ShiftRight', 'shift', 2.25)
		]),
		...bottom(4)
	];
}

/** ANSI: Backslash of one unit above a flat Enter. */
function ansiRows(bottom) {
	return [
		...numberRow(),
		...row(1, 0, [fn('Tab', 'tab', 1.5), ...TOP, 'BracketLeft', 'BracketRight', 'Backslash']),
		...row(2, 0, [fn('CapsLock', 'caps_lock', 1.75), ...HOME, 'Quote', fn('Enter', 'enter', 1.75)]),
		...row(3, 0, [fn('ShiftLeft', 'shift', 2.25), ...BOTTOM, fn('ShiftRight', 'shift', 2.25)]),
		...bottom(4)
	];
}

/** Esc of one unit and a half, F1 to F12 and Touch ID, above the number row. */
export const APPLE_FUNCTION_ROW = Object.freeze(
	row(-1, 0, [
		fn('Escape', 'escape', 1.5),
		...FUNCTION_KEYS,
		{ id: 'TouchId', legend: 'touch_id' }
	]).map(Object.freeze)
);

const apple = (id, name, keys) => freezeGeometry({ id, name, family: 'row_staggered', keys });

export const APPLE_ISO = apple('apple_iso', 'Apple ISO', isoRows(compactBottom));
export const APPLE_ANSI = apple('apple_ansi', 'Apple ANSI', ansiRows(compactBottom));
export const APPLE_ISO_KEYPAD = apple(
	'apple_iso_keypad',
	'Apple ISO (with keypad)',
	isoRows(keypadBottom)
);
export const APPLE_ANSI_KEYPAD = apple(
	'apple_ansi_keypad',
	'Apple ANSI (with keypad)',
	ansiRows(keypadBottom)
);
