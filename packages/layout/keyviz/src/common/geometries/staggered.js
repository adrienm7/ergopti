// packages/layout/keyviz/src/common/geometries/staggered.js

/**
 * ==============================================================================
 * MODULE: Row-Staggered Geometries
 * DESCRIPTION:
 * The usual staggered boards, main block only (number row to space bar):
 * ANSI, ISO, ABNT, JIS and their laptop variants.
 *
 * FEATURES & RATIONALE:
 * 1. Widths follow the common 15-unit 60 % block: Tab 1.5, Caps Lock 1.75,
 *    left Shift 2.25 (ANSI) or 1.25 (ISO, ABNT, JIS with the extra key), the
 *    ISO Enter an L of 1.5 over 1.25 units.
 * 2. Laptop variants keep the letter block and replace the bottom row with a
 *    Fn key and a shorter space bar, the layout of most laptops.
 * ==============================================================================
 */

import { charted, freezeGeometry, row } from './build.js';

const DIGITS = [
	'Digit1',
	'Digit2',
	'Digit3',
	'Digit4',
	'Digit5',
	'Digit6',
	'Digit7',
	'Digit8',
	'Digit9',
	'Digit0'
];
const TOP = ['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyY', 'KeyU', 'KeyI', 'KeyO', 'KeyP'];
const HOME = ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyG', 'KeyH', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon'];
const BOTTOM = ['KeyZ', 'KeyX', 'KeyC', 'KeyV', 'KeyB', 'KeyN', 'KeyM', 'Comma', 'Period', 'Slash'];

const fn = (code, legend, w = 1) => ({ code, legend, w });

/** The desktop bottom row: Ctrl, Win, Alt, Space, AltGr, Win, Menu, Ctrl. */
function desktopBottom(y) {
	return row(y, 0, [
		fn('ControlLeft', 'control', 1.25),
		fn('MetaLeft', 'meta', 1.25),
		fn('AltLeft', 'alt', 1.25),
		fn('Space', 'space', 6.25),
		fn('AltRight', 'alt_graph', 1.25),
		fn('MetaRight', 'meta', 1.25),
		fn('ContextMenu', 'menu', 1.25),
		fn('ControlRight', 'control', 1.25)
	]);
}

/** The laptop bottom row: Fn, Ctrl, Win, Alt, Space, AltGr, Ctrl, arrows. */
function laptopBottom(y) {
	return row(y, 0, [
		fn('Fn', 'fn'),
		fn('ControlLeft', 'control'),
		fn('MetaLeft', 'meta'),
		fn('AltLeft', 'alt', 1.25),
		fn('Space', 'space', 5.5),
		fn('AltRight', 'alt_graph', 1.25),
		fn('ControlRight', 'control'),
		fn('ArrowLeft', 'arrow_left'),
		fn('ArrowDown', 'arrow_down'),
		fn('ArrowRight', 'arrow_right')
	]);
}

/** ANSI: Backslash above a long Enter, a long left Shift. */
function ansiRows(bottom) {
	return [
		...row(0, 0, ['Backquote', ...DIGITS, 'Minus', 'Equal', fn('Backspace', 'backspace', 2)]),
		...row(1, 0, [
			fn('Tab', 'tab', 1.5),
			...TOP,
			'BracketLeft',
			'BracketRight',
			{ code: 'Backslash', w: 1.5 }
		]),
		...row(2, 0, [fn('CapsLock', 'caps_lock', 1.75), ...HOME, 'Quote', fn('Enter', 'enter', 2.25)]),
		...row(3, 0, [fn('ShiftLeft', 'shift', 2.25), ...BOTTOM, fn('ShiftRight', 'shift', 2.75)]),
		...bottom(4)
	];
}

/** The ISO Enter: 1.5 units over the Tab row, 1.25 over the home row. */
const ISO_ENTER = Object.freeze({
	code: 'Enter',
	legend: 'enter',
	x: 13.5,
	y: 1,
	w: 1.5,
	h: 2,
	bottom: { x: 13.75, w: 1.25 }
});

/** ISO: the L Enter, Backslash on the home row, the extra key left of Z. */
function isoRows(bottom, lastRow = [fn('ShiftRight', 'shift', 2.75)]) {
	return [
		...row(0, 0, ['Backquote', ...DIGITS, 'Minus', 'Equal', fn('Backspace', 'backspace', 2)]),
		...row(1, 0, [fn('Tab', 'tab', 1.5), ...TOP, 'BracketLeft', 'BracketRight']),
		charted({ ...ISO_ENTER, bottom: { ...ISO_ENTER.bottom } }),
		...row(2, 0, [fn('CapsLock', 'caps_lock', 1.75), ...HOME, 'Quote', 'Backslash']),
		...row(3, 0, [fn('ShiftLeft', 'shift', 1.25), 'IntlBackslash', ...BOTTOM, ...lastRow]),
		...bottom(4)
	];
}

export const ANSI = freezeGeometry({
	id: 'ansi',
	name: 'ANSI',
	family: 'row_staggered',
	keys: ansiRows(desktopBottom)
});

export const ANSI_LAPTOP = freezeGeometry({
	id: 'ansi_laptop',
	name: 'ANSI (laptop)',
	family: 'row_staggered',
	keys: ansiRows(laptopBottom)
});

export const ISO = freezeGeometry({
	id: 'iso',
	name: 'ISO',
	family: 'row_staggered',
	keys: isoRows(desktopBottom)
});

export const ISO_LAPTOP = freezeGeometry({
	id: 'iso_laptop',
	name: 'ISO (laptop)',
	family: 'row_staggered',
	keys: isoRows(laptopBottom)
});

// ABNT (Brazil): ISO with the Ro key right of the slash and a shorter right Shift.
export const ABNT = freezeGeometry({
	id: 'abnt',
	name: 'ABNT',
	family: 'row_staggered',
	keys: isoRows(desktopBottom, ['IntlRo', fn('ShiftRight', 'shift', 1.75)])
});

// JIS (Japan): Yen beside Backspace, Ro beside the slash, a short space bar
// between the Non-convert and Convert/Kana keys, no extra key left of Z.
export const JIS = freezeGeometry({
	id: 'jis',
	name: 'JIS',
	family: 'row_staggered',
	keys: [
		...row(0, 0, [
			{ code: 'Backquote' },
			...DIGITS,
			'Minus',
			'Equal',
			'IntlYen',
			fn('Backspace', 'backspace')
		]),
		...row(1, 0, [fn('Tab', 'tab', 1.5), ...TOP, 'BracketLeft', 'BracketRight']),
		charted({ ...ISO_ENTER, bottom: { ...ISO_ENTER.bottom } }),
		...row(2, 0, [fn('CapsLock', 'eisu', 1.75), ...HOME, 'Quote', 'Backslash']),
		...row(3, 0, [
			fn('ShiftLeft', 'shift', 2.25),
			...BOTTOM,
			'IntlRo',
			fn('ShiftRight', 'shift', 1.75)
		]),
		...row(4, 0, [
			fn('ControlLeft', 'control', 1.25),
			fn('MetaLeft', 'meta', 1.25),
			fn('AltLeft', 'alt', 1.25),
			fn('NonConvert', 'non_convert', 1.25),
			fn('Space', 'space', 3.25),
			fn('Convert', 'convert', 1.25),
			fn('KanaMode', 'kana', 1.25),
			fn('AltRight', 'alt_graph', 1.25),
			fn('ContextMenu', 'menu', 1.25),
			fn('ControlRight', 'control', 1.75)
		])
	]
});
