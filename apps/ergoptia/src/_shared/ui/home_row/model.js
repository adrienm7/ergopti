// _shared/ui/home_row/model.js

/**
 * ==============================================================================
 * MODULE: Home Row Window Model
 * DESCRIPTION:
 * What the window of the home row modifiers knows without a DOM: which order the
 * keys follow, the table tap_hold.toml keeps for the settings on screen, and the
 * hand of each key in the fingering the user gave the layout analyser.
 *
 * FEATURES & RATIONALE:
 * 1. Only what differs from the defaults is stored, so a file copied to another
 *    system starts with that system's own order, and a better default reaches
 *    everyone who chose nothing.
 * ==============================================================================
 */

const HomeRowModel = (function () {
	'use strict';

	const VALUES = Object.freeze([
		'enabled',
		'layer_one_shots',
		'one_shot_hand',
		'opposite_hand',
		'hold_ms',
		'prior_idle_ms',
		'quick_tap_ms'
	]);
	const HANDS = Object.freeze(['left', 'right']);

	/** What each home row key holds under an order. */
	function keysOf(board, order) {
		return Object.fromEntries(
			HANDS.flatMap((hand) =>
				board.fingers[hand].map((code, finger) => [code, board.presets[order][finger]])
			)
		);
	}

	const same = (left, right) => {
		const names = Object.keys({ ...left, ...right });
		return names.every((name) => (left[name] || '') === (right[name] || ''));
	};

	/** The order whose keys are these, null for the user's own. */
	const orderOf = (board, keys) =>
		Object.keys(board.presets).find((order) => same(keysOf(board, order), keys)) || null;

	/** The hand each key is under on the shared board. */
	const boardHands = (board) =>
		Object.fromEntries(HANDS.flatMap((hand) => board.hands[hand].map((code) => [code, hand])));

	/**
	 * The `[home_row]` table of the settings on screen.
	 * @param {object} settings
	 * @param {object} board - The shared home_row.toml.
	 * @param {string} platform
	 * @returns {object} Empty when every value is the default.
	 */
	function stored(settings, board, platform) {
		const table = {};
		for (const name of VALUES) {
			if (settings[name] !== board.defaults[name]) table[name] = settings[name];
		}
		const order = orderOf(board, settings.keys);
		if (order === null) {
			// A key that holds nothing says so: the table then reads whole.
			table.keys = Object.fromEntries(
				Object.keys(keysOf(board, board.default_preset[platform])).map((code) => [
					code,
					settings.keys[code] || ''
				])
			);
		}
		if (order !== null && order !== board.default_preset[platform]) table.preset = order;
		const hands = Object.entries(boardHands(board)).filter(
			([code, hand]) => settings.hands[code] !== hand
		);
		if (hands.length > 0)
			table.hands = Object.fromEntries(hands.map(([code]) => [code, settings.hands[code]]));
		return table;
	}

	/**
	 * The hand of each key in the analyser's fingering profile, null when the text
	 * holds none for a keyboard with rows.
	 * @param {string} text - The Studio's stored profiles.
	 * @param {object} board
	 * @returns {Record<string, string>|null}
	 */
	function handsOfProfile(text, board) {
		let profiles;
		try {
			profiles = JSON.parse(text).profiles;
		} catch {
			return null;
		}
		const profile = profiles && Object.values(profiles).find((one) => one && one.fingers);
		if (!profile) return null;
		const hands = boardHands(board);
		for (const [code, finger] of Object.entries(profile.fingers)) {
			if (hands[code] && /^[lr]/.test(finger)) hands[code] = finger[0] === 'l' ? 'left' : 'right';
		}
		return hands;
	}

	return { boardHands, handsOfProfile, keysOf, orderOf, same, stored };
})();
