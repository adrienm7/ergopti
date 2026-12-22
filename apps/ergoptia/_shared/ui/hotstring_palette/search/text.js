// _shared/ui/hotstring_palette/search/text.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Search — Text
 * DESCRIPTION:
 * Folds a text to what it reads like: « e » finds « é », « oe » finds « œ »,
 * and a trigger is remembered by its letters and digits, not by its
 * punctuation or magic key.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
var HOTSTRING_PALETTE_SEARCH_PARTS = {};
(function (parts) {
	'use strict';

	var COMBINING_MARKS = /[\u0300-\u036f]/g;
	var LIGATURES = { œ: 'oe', æ: 'ae', ß: 'ss', ø: 'o', ł: 'l', đ: 'd', ı: 'i' };
	// Letters and digits of every script: what remains of a trigger once its
	// punctuation and magic key are dropped.
	var NOT_WORD = /[^\p{L}\p{N}]+/gu;

	/** The letters and digits of a folded text. */
	function wordOf(text) {
		return text.replace(NOT_WORD, '');
	}

	/**
	 * Folds case, accents and ligatures, so a search matches what it reads like.
	 * @param {*} text
	 * @return {string}
	 */
	function fold(text) {
		var lower = String(text === null || text === undefined ? '' : text)
			.normalize('NFD')
			.replace(COMBINING_MARKS, '')
			.toLowerCase();
		var out = '';
		for (var index = 0; index < lower.length; index += 1) {
			var char = lower.charAt(index);
			out += Object.prototype.hasOwnProperty.call(LIGATURES, char) ? LIGATURES[char] : char;
		}
		return out;
	}

	/**
	 * The word a trigger is remembered by: its letters and digits, folded.
	 * @param {string} trigger
	 * @return {string}
	 */
	function triggerWord(trigger) {
		return wordOf(fold(trigger));
	}

	Object.assign(parts, { wordOf, fold, triggerWord });
})(HOTSTRING_PALETTE_SEARCH_PARTS);
