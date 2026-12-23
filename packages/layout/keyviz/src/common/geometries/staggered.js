// packages/layout/keyviz/src/common/geometries/staggered.js

/**
 * ==============================================================================
 * MODULE: Row-Staggered Geometries
 * DESCRIPTION:
 * The usual staggered PC boards: the main block of the desktop ANSI, ISO, ABNT
 * and JIS boards, the compact 75 % ones and a laptop's. Apple's are in apple.js.
 *
 * FEATURES & RATIONALE:
 * 1. No width is written from memory: each follows a layout its maker or QMK
 *    publishes, named in tests/common/unit/reference_widths.js, which pins it.
 * 2. The desktop block is 15 units wide: Tab 1.5, Caps Lock 1.75, left Shift
 *    2.25 (ANSI, JIS) or 1.25 (ISO, ABNT, with the extra key), a space bar of
 *    6.25, the ISO Enter an L of 1.5 over 1.25 units.
 * 3. A laptop squeezes the edges: Framework's is 14.8 units wide, with a space
 *    bar of 5, half-height arrows and a shorter F row.
 * ==============================================================================
 */

import { charted, freezeGeometry, row } from './build.js';
import { BOTTOM, DIGITS, FUNCTION_KEYS, HOME, TOP, fn } from './rows.js';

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

/** The compact bottom row: Ctrl, Win, Alt, Space, AltGr, Fn, Ctrl, arrows of one unit. */
function compactBottom(y) {
	return row(y, 0, [
		fn('ControlLeft', 'control', 1.25),
		fn('MetaLeft', 'meta', 1.25),
		fn('AltLeft', 'alt', 1.25),
		fn('Space', 'space', 6.25),
		fn('AltRight', 'alt_graph'),
		fn('Fn', 'fn'),
		fn('ControlRight', 'control'),
		fn('ArrowLeft', 'arrow_left'),
		fn('ArrowDown', 'arrow_down'),
		fn('ArrowRight', 'arrow_right')
	]);
}

/** The laptop bottom row: Ctrl, Fn, Win, Alt, Space, AltGr, Ctrl, half-height arrows. */
function laptopBottom(y) {
	const arrows = 11.2;
	const w = 1.2;
	return [
		...row(y, 0, [
			fn('ControlLeft', 'control', w),
			fn('Fn', 'fn'),
			fn('MetaLeft', 'meta'),
			fn('AltLeft', 'alt'),
			fn('Space', 'space', 5),
			fn('AltRight', 'alt_graph'),
			fn('ControlRight', 'control'),
			fn('ArrowLeft', 'arrow_left', w)
		]),
		charted({ ...fn('ArrowUp', 'arrow_up', w), x: arrows + w, y, h: 0.5 }),
		charted({ ...fn('ArrowDown', 'arrow_down', w), x: arrows + w, y: y + 0.5, h: 0.5 }),
		charted({ ...fn('ArrowRight', 'arrow_right', w), x: arrows + 2 * w, y })
	];
}

/** ANSI: Backslash above a long Enter, a long left Shift. */
function ansiRows(bottom, lastRow = [fn('ShiftRight', 'shift', 2.75)]) {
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
		...row(3, 0, [fn('ShiftLeft', 'shift', 2.25), ...BOTTOM, ...lastRow]),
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

/** A laptop's letter block: narrower edges than a desktop's, by row. */
function laptopRows(iso) {
	const numbers = ['Backquote', ...DIGITS, 'Minus', 'Equal', fn('Backspace', 'backspace', 1.8)];
	const top = [fn('Tab', 'tab', 1.4), ...TOP, 'BracketLeft', 'BracketRight'];
	const home = [fn('CapsLock', 'caps_lock', 1.6), ...HOME, 'Quote'];
	const right = fn('ShiftRight', 'shift', 2.6);
	if (!iso)
		return [
			...row(0, 0, numbers),
			...row(1, 0, [...top, { code: 'Backslash', w: 1.4 }]),
			...row(2, 0, [...home, fn('Enter', 'enter', 2.2)]),
			...row(3, 0, [fn('ShiftLeft', 'shift', 2.2), ...BOTTOM, right]),
			...laptopBottom(4)
		];
	return [
		...row(0, 0, numbers),
		...row(1, 0, top),
		charted({ ...fn('Enter', 'enter', 1.4), x: 13.4, y: 1, h: 2, bottom: { x: 13.6, w: 1.2 } }),
		...row(2, 0, [...home, 'Backslash']),
		...row(3, 0, [fn('ShiftLeft', 'shift', 1.2), 'IntlBackslash', ...BOTTOM, right]),
		...laptopBottom(4)
	];
}

export const ANSI_LAPTOP = freezeGeometry({
	id: 'ansi_laptop',
	name: 'ANSI (laptop)',
	family: 'row_staggered',
	keys: laptopRows(false)
});

/** The right column of a 75 % board and its shorter right Shift, with the up arrow. */
const COMPACT_SHIFT = [fn('ShiftRight', 'shift', 1.75), fn('ArrowUp', 'arrow_up')];
const compactColumn = () => [
	charted({ ...fn('Home', 'home'), x: 15, y: 0 }),
	charted({ ...fn('PageUp', 'page_up'), x: 15, y: 1 }),
	charted({ ...fn('PageDown', 'page_down'), x: 15, y: 2 }),
	charted({ ...fn('End', 'end'), x: 15, y: 3 })
];

export const ANSI_75 = freezeGeometry({
	id: 'ansi_75',
	name: 'ANSI 75 %',
	family: 'row_staggered',
	keys: [...ansiRows(compactBottom, COMPACT_SHIFT), ...compactColumn()]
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
	keys: laptopRows(true)
});

export const ISO_75 = freezeGeometry({
	id: 'iso_75',
	name: 'ISO 75 %',
	family: 'row_staggered',
	keys: [...isoRows(compactBottom, COMPACT_SHIFT), ...compactColumn()]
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
			fn('MetaLeft', 'meta'),
			fn('AltLeft', 'alt', 1.25),
			fn('NonConvert', 'non_convert'),
			fn('Space', 'space', 4.5),
			fn('Convert', 'convert', 1.25),
			fn('KanaMode', 'kana', 1.25),
			fn('AltRight', 'alt_graph', 1.25),
			fn('ContextMenu', 'menu'),
			fn('ControlRight', 'control', 1.25)
		])
	]
});

/** Esc, a gap, then F1 to F12 in three groups, over a desktop block. */
export const DESKTOP_FUNCTION_ROW = Object.freeze(
	row(-1.25, 0, [
		fn('Escape', 'escape'),
		{ ...FUNCTION_KEYS[0], gap: 1 },
		...FUNCTION_KEYS.slice(1, 4),
		{ ...FUNCTION_KEYS[4], gap: 0.5 },
		...FUNCTION_KEYS.slice(5, 8),
		{ ...FUNCTION_KEYS[8], gap: 0.5 },
		...FUNCTION_KEYS.slice(9)
	]).map(Object.freeze)
);

/** Sixteen keys of one unit over a 75 % board. */
export const COMPACT_FUNCTION_ROW = Object.freeze(
	row(-1, 0, [
		fn('Escape', 'escape'),
		...FUNCTION_KEYS,
		fn('PrintScreen', 'print_screen'),
		fn('Insert', 'insert'),
		fn('Delete', 'delete')
	]).map(Object.freeze)
);

/** A laptop's shorter F row, Delete at its end. */
export const LAPTOP_FUNCTION_ROW = Object.freeze(
	row(
		-0.6,
		0,
		[fn('Escape', 'escape', 1.2), ...FUNCTION_KEYS, fn('Delete', 'delete', 1.6)].map((key) => ({
			...key,
			h: 0.6
		}))
	).map(Object.freeze)
);
