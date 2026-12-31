// packages/analysis/analyzer/src/common/readers/layout_us_keys.js

/**
 * ==============================================================================
 * MODULE: The Keys Of A US Keyboard
 * DESCRIPTION:
 * What a US keyboard types on each physical key. Many formats name a key by
 * what it types there (« K_Q », « KC_Q », « q »), whatever the layout says.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var LAYOUT_US_KEYS = (function () {
	'use strict';

	const ROWS = [
		[
			'Backquote Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal',
			'`1234567890-=',
			'~!@#$%^&*()_+'
		],
		[
			'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight Backslash',
			'qwertyuiop[]\\',
			'QWERTYUIOP{}|'
		],
		['KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote', "asdfghjkl;'", 'ASDFGHJKL:"'],
		['KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash Space', 'zxcvbnm,./ ', 'ZXCVBNM<>? ']
	];
	/** Physical key → what it types, alone and with Shift. */
	const TYPED = {};
	/** Character → the key that types it and its level. */
	const PLACES = new Map();
	for (const [codes, base, shift] of ROWS)
		codes.split(' ').forEach((code, i) => {
			TYPED[code] = [base[i], shift[i]];
			TYPED[code].forEach((char, level) => PLACES.has(char) || PLACES.set(char, { code, level }));
		});

	/**
	 * Gives these characters to the keys a layout says nothing about.
	 * @param {Object<string, Array>} rows - The layout's keys, completed in place.
	 * @param {boolean} byLevel - Whether a key said on one level keeps the US one on the other.
	 */
	function complete(rows, byLevel) {
		for (const [code, typed] of Object.entries(TYPED)) {
			if (!rows[code]) rows[code] = [...typed, null, null];
			else if (byLevel) typed.forEach((char, level) => (rows[code][level] ??= char));
		}
	}

	return Object.freeze({ TYPED: Object.freeze(TYPED), PLACES, complete });
})();
