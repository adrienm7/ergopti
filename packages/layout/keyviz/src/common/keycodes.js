// packages/layout/keyviz/src/common/keycodes.js

/**
 * ==============================================================================
 * MODULE: macOS Key Codes
 * DESCRIPTION:
 * The macOS virtual key code a .keylayout uses for each character key, named
 * by its W3C KeyboardEvent.code (the position id every geometry uses).
 *
 * FEATURES & RATIONALE:
 * 1. Apple ISO and ANSI boards number the key left of 1 and the ISO key left
 *    of Z the other way round, so those two depend on the file's convention:
 *    `ansi` follows Apple's kVK names (50 is left of 1), `iso` the reverse.
 * 2. JIS and ABNT keys (Yen, Ro, the keypad comma) keep Apple's kVK_JIS_*
 *    codes; the Space bar is listed since layouts type on it.
 * ==============================================================================
 */

// [W3C code, macOS code] of every key whose code does not depend on the convention.
const FIXED = Object.freeze([
	['Space', 49],
	['Digit1', 18],
	['Digit2', 19],
	['Digit3', 20],
	['Digit4', 21],
	['Digit5', 23],
	['Digit6', 22],
	['Digit7', 26],
	['Digit8', 28],
	['Digit9', 25],
	['Digit0', 29],
	['Minus', 27],
	['Equal', 24],
	['KeyQ', 12],
	['KeyW', 13],
	['KeyE', 14],
	['KeyR', 15],
	['KeyT', 17],
	['KeyY', 16],
	['KeyU', 32],
	['KeyI', 34],
	['KeyO', 31],
	['KeyP', 35],
	['BracketLeft', 33],
	['BracketRight', 30],
	['KeyA', 0],
	['KeyS', 1],
	['KeyD', 2],
	['KeyF', 3],
	['KeyG', 5],
	['KeyH', 4],
	['KeyJ', 38],
	['KeyK', 40],
	['KeyL', 37],
	['Semicolon', 41],
	['Quote', 39],
	['Backslash', 42],
	['KeyZ', 6],
	['KeyX', 7],
	['KeyC', 8],
	['KeyV', 9],
	['KeyB', 11],
	['KeyN', 45],
	['KeyM', 46],
	['Comma', 43],
	['Period', 47],
	['Slash', 44],
	['IntlYen', 93],
	['IntlRo', 94],
	['NumpadComma', 95]
]);

// The two keys whose code depends on the convention.
const SWAPPED = Object.freeze({
	ansi: Object.freeze([
		['Backquote', 50],
		['IntlBackslash', 10]
	]),
	iso: Object.freeze([
		['Backquote', 10],
		['IntlBackslash', 50]
	])
});

/** The conventions a .keylayout may number its keys with. */
export const CONVENTIONS = Object.freeze(Object.keys(SWAPPED));

/** Every W3C code a .keylayout can type on. */
export const LAYOUT_CODES = Object.freeze(
	FIXED.map(([code]) => code).concat(SWAPPED.ansi.map(([code]) => code))
);

/**
 * The macOS code → W3C code table of one convention.
 * @param {string} convention - `ansi` or `iso`.
 * @returns {Map<number,string>}
 * @throws {Error} On an unknown convention.
 */
export function macCodeTable(convention) {
	if (!Object.prototype.hasOwnProperty.call(SWAPPED, convention))
		throw new Error(`keyviz: unknown key code convention « ${convention} »`);
	return new Map(FIXED.concat(SWAPPED[convention]).map(([code, mac]) => [mac, code]));
}
