// packages/services/search/src/common/text.js

/**
 * ==============================================================================
 * MODULE: Search Engine — Text
 * DESCRIPTION:
 * Cuts a text into the words a search compares: without case, accents nor
 * ligatures, each with its place in the text, so that what matched can be
 * highlighted there. Knows the endings, the empty words and the sounds of a
 * language from its data, never by itself.
 *
 * FEATURES & RATIONALE:
 * 1. A classic script that adds to one global, for the web views; the npm
 *    package runs the same file.
 * 2. Places are counted in UTF-16 units, as JavaScript, Java and NSString do.
 * 3. A script written without spaces is cut into pairs of characters, so a word
 *    is found without a dictionary.
 * 4. The marks removed are named by their ranges: a mark that is a vowel (Hindi)
 *    stays, and the ports do not depend on their version of Unicode.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
var SEARCH_ENGINE_PARTS = {};
(function (parts) {
	'use strict';

	/** Accents of Latin, Greek and Cyrillic, points of Hebrew, vowels of Arabic, and the emoji selector. */
	var MARKS = /[\u0300-\u036f\u0591-\u05c7\u064b-\u065f\u0670\ufe0f]/g;
	/** Letters that no accent explains. The generator gives them, and the signs, to the other ports. */
	var LETTERS = { œ: 'oe', æ: 'ae', ß: 'ss', ø: 'o', ł: 'l', đ: 'd', ı: 'i', ς: 'σ' };
	/** The signs of punctuation that people search for. */
	var SIGNS = '@#%&*/';
	/** A run of letters, digits and marks, or one sign. */
	var WORD = new RegExp('[\\p{L}\\p{N}\\p{M}]+|[\\p{S}' + SIGNS + ']', 'gu');
	/** Kana and Han: no space stands between two words. */
	var UNSPACED = /[\u3040-\u30ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff]+/g;

	/**
	 * A text without case, accents nor ligatures.
	 * @param {string} text
	 * @returns {string}
	 */
	function fold(text) {
		var bare = text.toLowerCase().normalize('NFD').replace(MARKS, '').normalize('NFC');
		var out = '';
		for (var at = 0; at < bare.length; at += 1) {
			var letter = bare.charAt(at);
			out += Object.prototype.hasOwnProperty.call(LETTERS, letter) ? LETTERS[letter] : letter;
		}
		return out;
	}

	/** Adds the pairs of characters of a run without spaces. */
	function addPairs(words, run, start) {
		if (run.length === 1) words.push({ text: run, start: start, end: start + 1 });
		for (var at = 0; at + 1 < run.length; at += 1)
			words.push({ text: run.slice(at, at + 2), start: start + at, end: start + at + 2 });
	}

	/**
	 * The words of a text, folded, with their places in it.
	 * @param {string} text
	 * @returns {{text: string, start: number, end: number}[]}
	 */
	function split(text) {
		var words = [];
		var found;
		function add(word, start) {
			var folded = fold(word);
			if (folded !== '') words.push({ text: folded, start: start, end: start + word.length });
		}
		WORD.lastIndex = 0;
		while ((found = WORD.exec(text)) !== null) {
			var from = 0;
			var run;
			UNSPACED.lastIndex = 0;
			while ((run = UNSPACED.exec(found[0])) !== null) {
				if (run.index > from) add(found[0].slice(from, run.index), found.index + from);
				addPairs(words, run[0], found.index + run.index);
				from = run.index + run[0].length;
			}
			if (from < found[0].length) add(found[0].slice(from), found.index + from);
		}
		return words;
	}

	/**
	 * A word without its ending: the first ending of the language that leaves
	 * enough letters goes. A double letter it leaves at the end becomes one.
	 * @param {string} word
	 * @param {{endings: string[], root: number}} language
	 * @returns {string}
	 */
	function stem(word, language) {
		for (var at = 0; at < language.endings.length; at += 1) {
			var ending = language.endings[at];
			var left = word.length - ending.length;
			if (left < language.root || word.slice(left) !== ending) continue;
			var last = word.charAt(left - 1);
			return word.slice(0, last === word.charAt(left - 2) ? left - 1 : left);
		}
		return word;
	}

	/**
	 * What a word sounds like, by the replacements of the language, in their
	 * order, then each double letter made one.
	 * @param {string} word
	 * @param {{sounds: string[][]}} language
	 * @returns {string}
	 */
	function sound(word, language) {
		var heard = word;
		language.sounds.forEach(function (pair) {
			heard = heard.split(pair[0]).join(pair[1]);
		});
		var out = '';
		for (var at = 0; at < heard.length; at += 1)
			if (heard.charAt(at) !== heard.charAt(at - 1)) out += heard.charAt(at);
		return out;
	}

	Object.assign(parts, {
		letters: LETTERS,
		signs: SIGNS,
		fold: fold,
		split: split,
		stem: stem,
		sound: sound
	});
})(SEARCH_ENGINE_PARTS);
