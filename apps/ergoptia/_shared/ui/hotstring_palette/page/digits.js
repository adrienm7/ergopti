// _shared/ui/hotstring_palette/page/digits.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Digit Keys
 * DESCRIPTION:
 * The keys that insert one of the first nine results: the modifier the host
 * binds, the physical digit or its character, and the labels of the user's own
 * layout, the host's when it knows the emulated layout, else the browser's
 * layout map, else digits.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE */
(function (page) {
	'use strict';

	var DEFAULT_DIGITS = ['1', '2', '3', '4', '5', '6', '7', '8', '9'];
	page.digits = DEFAULT_DIGITS;

	/** Whether the held modifier is the one the host binds to 1 to 9. */
	function modifierHeld(event) {
		if (!page.state) return false;
		return page.state.keys.modifier === 'meta' ? event.metaKey : event.ctrlKey;
	}

	/** The result index a digit key names, from its physical key or its character. */
	function digitIndex(event) {
		var code = /^(?:Digit|Numpad)([1-9])$/.exec(event.code || '');
		if (code) return Number(code[1]) - 1;
		var key = DEFAULT_DIGITS.indexOf(event.key);
		return key >= 0 ? key : -1;
	}

	/**
	 * Reads the digit labels of the layout: the host's, else the browser's map.
	 * @param {object} keys The keys of the host's state.
	 * @param {function(): void} redraw Called when labels arrive later.
	 */
	function loadDigits(keys, redraw) {
		if (Array.isArray(keys.digits) && keys.digits.length === DEFAULT_DIGITS.length) {
			page.digits = keys.digits.map(String);
			return;
		}
		var keyboard = navigator.keyboard;
		if (!keyboard || typeof keyboard.getLayoutMap !== 'function') return;
		keyboard.getLayoutMap().then(
			function (map) {
				page.digits = DEFAULT_DIGITS.map(function (digit) {
					var label = map.get('Digit' + digit);
					return typeof label === 'string' && label !== '' ? label.toUpperCase() : digit;
				});
				redraw();
			},
			function () {
				// No layout map (a policy or an older engine): the digits stay.
			}
		);
	}

	Object.assign(page, {
		modifierHeld: modifierHeld,
		digitIndex: digitIndex,
		loadDigits: loadDigits
	});
})(HOTSTRING_PALETTE_PAGE);
