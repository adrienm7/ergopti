// packages/layout/keyviz/src/common/geometries/rows.js

/**
 * ==============================================================================
 * MODULE: Letter Rows
 * DESCRIPTION:
 * The one-unit keys every row-staggered board shares, row by row, by code. What
 * differs between boards, the modifiers, Enter and the bottom row, is written
 * in each board's own file.
 * ==============================================================================
 */

export const DIGITS = [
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
export const TOP = ['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyY', 'KeyU', 'KeyI', 'KeyO', 'KeyP'];
export const HOME = [
	'KeyA',
	'KeyS',
	'KeyD',
	'KeyF',
	'KeyG',
	'KeyH',
	'KeyJ',
	'KeyK',
	'KeyL',
	'Semicolon'
];
export const BOTTOM = [
	'KeyZ',
	'KeyX',
	'KeyC',
	'KeyV',
	'KeyB',
	'KeyN',
	'KeyM',
	'Comma',
	'Period',
	'Slash'
];

/** A key named by its function, of a width in key units. */
export const fn = (code, legend, w = 1) => ({ code, legend, w });

/** F1 to F12. */
export const FUNCTION_KEYS = Array.from({ length: 12 }, (_, index) =>
	fn(`F${index + 1}`, `f${index + 1}`)
);
