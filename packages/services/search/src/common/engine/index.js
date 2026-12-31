// packages/services/search/src/common/engine/index.js

/**
 * ==============================================================================
 * MODULE: Search Engine — Index
 * DESCRIPTION:
 * Reads the entries once: each of their texts becomes a phrase of words, and
 * each word gets its root, its sound and its weight, which falls as more entries
 * hold it. Entries of one language are read together.
 * ==============================================================================
 */

/* global SEARCH_ENGINE_PARTS */
(function (parts) {
	'use strict';

	/** The texts of an entry that a search reads; synonyms and keywords are lists. */
	var FIELDS = ['title', 'synonyms', 'keywords', 'description', 'section'];

	/** A set written as an object without prototype. */
	function setOf(list) {
		var all = Object.create(null);
		list.forEach(function (one) {
			all[one] = true;
		});
		return all;
	}

	/** The word of the vocabulary of a language, added when it is new. */
	function wordOf(group, text) {
		var known = group.byText[text];
		if (known) return known;
		var word = {
			at: group.words.length,
			text: text,
			stem: parts.stem(text, group.language),
			sound: parts.sound(text, group.language),
			empty: group.empty[text] === true,
			entries: 0,
			lastEntry: -1,
			weight: 0
		};
		group.byText[text] = word;
		group.words.push(word);
		return word;
	}

	/** Adds one text of an entry to its phrases. */
	function addPhrase(group, entry, at, field, text) {
		var tokens = parts.split(text).map(function (token) {
			var word = wordOf(group, token.text);
			if (word.lastEntry !== at) word.entries += 1;
			word.lastEntry = at;
			return { word: word, start: token.start, end: token.end };
		});
		if (tokens.length > 0)
			entry.phrases.push({ field: field, text: text, tokens: tokens, weight: 0 });
	}

	/** The entries of one language, with their vocabulary. */
	function groupOf(code, languages) {
		var language = languages[code];
		if (!language) throw new Error('search: no data for the language ' + code);
		return {
			code: code,
			language: language,
			empty: setOf(language.empty),
			byText: Object.create(null),
			words: [],
			entries: []
		};
	}

	/** Weighs the words, then the phrases, once every entry is known. */
	function weigh(group, tuning) {
		group.words.forEach(function (word) {
			var common = 1 / Math.sqrt(1 + (word.entries - 1) / tuning.commonFrom);
			word.weight = word.empty ? tuning.emptyWeight : common;
		});
		group.entries.forEach(function (entry) {
			entry.phrases.forEach(function (phrase) {
				phrase.weight = phrase.tokens.reduce(function (sum, token) {
					return sum + token.word.weight;
				}, 0);
			});
		});
	}

	/**
	 * Reads the entries of a search.
	 * @param {object[]} entries { id, title, description?, synonyms?, keywords?, section?, language }
	 * @param {{languages: object, tuning: object}} data
	 * @returns {object[]} The groups, one for each language.
	 */
	function read(entries, data) {
		var groups = [];
		var byCode = Object.create(null);
		entries.forEach(function (given, order) {
			var group = byCode[given.language];
			if (!group) {
				group = groupOf(given.language, data.languages);
				byCode[given.language] = group;
				groups.push(group);
			}
			var entry = { id: given.id, order: order, phrases: [] };
			FIELDS.forEach(function (field) {
				[].concat(given[field] || []).forEach(function (text) {
					addPhrase(group, entry, order, field, text);
				});
			});
			group.entries.push(entry);
		});
		groups.forEach(function (group) {
			weigh(group, data.tuning);
		});
		return groups;
	}

	Object.assign(parts, { read: read });
})(SEARCH_ENGINE_PARTS);
