// packages/services/search/src/common/engine/words.js

/**
 * ==============================================================================
 * MODULE: Search Engine — Words
 * DESCRIPTION:
 * How well a word that was typed answers a word that was written: the same, its
 * beginning, the same root, the same sound, or the same but for a slip.
 *
 * FEATURES & RATIONALE:
 * 1. A slip onto a key next to the right one costs less than another, when the
 *    caller gives the neighbors of the keys of the layout in use.
 * 2. The values are data (tuning.json); only sums, products and quotients are
 *    computed, so every port finds the same number.
 * ==============================================================================
 */

/* global SEARCH_ENGINE_PARTS */
(function (parts) {
	'use strict';

	/** What one letter typed for another costs. */
	function swapCost(typed, meant, near, tuning) {
		if (typed === meant) return 0;
		return near && (near[typed] || '').indexOf(meant) >= 0 ? tuning.neighborCost : 1;
	}

	/**
	 * What separates two words: letters changed, missing, added, or two that
	 * changed places. Stops once it passes `most`.
	 * @param {string} typed
	 * @param {string} meant
	 * @param {number} most
	 * @param {object|null} near The letters around each letter.
	 * @param {object} tuning
	 * @returns {number} More than `most` when they are too far.
	 */
	function distance(typed, meant, most, near, tuning) {
		var before = [];
		var last = [];
		for (var column = 0; column <= meant.length; column += 1) last.push(column);
		for (var row = 1; row <= typed.length; row += 1) {
			var line = [row];
			var least = row;
			for (var at = 1; at <= meant.length; at += 1) {
				var a = typed.charAt(row - 1);
				var b = meant.charAt(at - 1);
				var cost = Math.min(
					last[at] + 1,
					line[at - 1] + 1,
					last[at - 1] + swapCost(a, b, near, tuning)
				);
				if (row > 1 && at > 1 && a === meant.charAt(at - 2) && typed.charAt(row - 2) === b)
					cost = Math.min(cost, before[at - 2] + 1);
				line.push(cost);
				least = Math.min(least, cost);
			}
			if (least > most) return most + 1;
			before = last;
			last = line;
		}
		return last[meant.length];
	}

	/** How many slips a word of this length may hold. */
	function slipsOf(length, tuning) {
		return length >= tuning.twoSlipsFrom ? 2 : length >= tuning.oneSlipFrom ? 1 : 0;
	}

	/** The value of a beginning: the more of the word is typed, the better. */
	function startValue(typed, written, isLast, tuning) {
		if (typed.length < tuning.startFrom && !isLast) return 0;
		var share = typed.length / written.length;
		return (
			(isLast ? tuning.startLast : tuning.start) *
			(tuning.startLeast + (1 - tuning.startLeast) * share)
		);
	}

	/**
	 * What a typed word has in common with a written one, slips aside.
	 * @param {{text: string, stem: string, sound: string, isLast: boolean}} typed
	 * @param {{text: string, stem: string, sound: string}} written
	 * @param {object} tuning
	 * @returns {{value: number, kind: string}|null}
	 */
	function match(typed, written, tuning) {
		if (typed.text === written.text) return { value: 1, kind: 'word' };
		if (typed.stem === written.stem) return { value: tuning.stem, kind: 'stem' };
		if (written.text.indexOf(typed.text) === 0) {
			var value = startValue(typed.text, written.text, typed.isLast, tuning);
			if (value > 0) return { value: value, kind: 'start' };
		}
		if (typed.sound.length >= tuning.soundFrom && typed.sound === written.sound)
			return { value: tuning.sound, kind: 'slip' };
		if (typed.text.length >= tuning.insideFrom && written.text.indexOf(typed.text) > 0)
			return { value: tuning.inside, kind: 'start' };
		return null;
	}

	/**
	 * The same but for a slip, for a word nothing answers as it is.
	 * @returns {{value: number, kind: string}|null}
	 */
	function matchSlip(typed, written, near, tuning) {
		var most = slipsOf(typed.text.length, tuning);
		if (most === 0 || Math.abs(typed.text.length - written.text.length) > most) return null;
		var cost = distance(typed.text, written.text, most, near, tuning);
		if (cost > most) return null;
		return { value: tuning.slip - tuning.slipCost * cost, kind: 'slip' };
	}

	Object.assign(parts, { distance: distance, match: match, matchSlip: matchSlip });
})(SEARCH_ENGINE_PARTS);
