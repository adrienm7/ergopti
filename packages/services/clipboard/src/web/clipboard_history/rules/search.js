// _shared/ui/clipboard_history/rules/search.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Search
 * DESCRIPTION:
 * Which copies the user looks for, and in which order. A copy is found by its
 * name, its group, its text, its kind, its application, and the day of the week
 * and the month it was copied: every word asked, by its beginning, accents and
 * capitals aside.
 *
 * FEATURES & RATIONALE:
 * 1. A sensitive copy is found by the word « sensitive » and never by its text:
 *    a search must not tell what the page hides.
 * 2. The pinned copies come first, in the rank the user gave them, then the
 *    others from the last.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
var ClipboardSearch = {};
(function (rules) {
	'use strict';

	var MARKS = /[\u0300-\u036f]/g;
	var LIGATURES = { œ: 'oe', æ: 'ae', ß: 'ss' };
	var JOINED = /[œæß]/g;
	var NOT_WORD = /[^\p{L}\p{N}]+/u;

	/** The words of a text, as a search compares them. */
	function wordsOf(text) {
		return text
			.toLowerCase()
			.replace(JOINED, function (letter) {
				return LIGATURES[letter];
			})
			.normalize('NFD')
			.replace(MARKS, '')
			.split(NOT_WORD)
			.filter(Boolean);
	}

	/**
	 * What a search finds a copy by.
	 * @param {object} clip
	 * @param {object} labels { kindOf(clip) -> its kind in the user's language,
	 *   sensitive = that word, locale, timeZone? }
	 * @returns {string[]}
	 */
	function indexOf(clip, labels) {
		var day = new Date(clip.at).toLocaleDateString(labels.locale, {
			weekday: 'long',
			month: 'long',
			timeZone: labels.timeZone
		});
		return wordsOf(
			[
				clip.name,
				clip.group,
				clip.sensitive ? labels.sensitive : clip.text,
				labels.kindOf(clip),
				clip.label,
				day
			].join(' ')
		);
	}

	/** Whether a copy has every word asked, by its beginning. */
	function has(words, asked) {
		return asked.every(function (start) {
			return words.some(function (word) {
				return word.indexOf(start) === 0;
			});
		});
	}

	/**
	 * The copies asked, in the order the page shows them.
	 * @param {object[]} clips The last copied first.
	 * @param {object} filter { words, app?, group?, from?, to? }
	 * @param {function(object): string[]} index The words of a copy.
	 * @returns {object[]}
	 */
	function search(clips, filter, index) {
		var asked = wordsOf(filter.words);
		var found = clips.filter(function (clip) {
			if (filter.app && clip.app !== filter.app) return false;
			if (filter.group && clip.group !== filter.group) return false;
			if (filter.to && (clip.at < filter.from || clip.at >= filter.to)) return false;
			return asked.length === 0 || has(index(clip), asked);
		});
		var place = new Map();
		found.forEach(function (clip, at) {
			place.set(clip, at);
		});
		var pinned = found.filter(function (clip) {
			return clip.pinned;
		});
		// Two of one rank keep their order, whatever the engine's sort does.
		pinned.sort(function (a, b) {
			return a.rank - b.rank || place.get(a) - place.get(b);
		});
		return pinned.concat(
			found.filter(function (clip) {
				return !clip.pinned;
			})
		);
	}

	/** The applications something was copied in, the most used first. */
	function apps(clips) {
		var known = [];
		clips.forEach(function (clip) {
			if (!clip.app) return;
			var app = known.filter(function (one) {
				return one.app === clip.app;
			})[0];
			if (app) app.count += 1;
			else known.push({ app: clip.app, label: clip.label || clip.app, count: 1, at: known.length });
		});
		return known.sort(function (a, b) {
			return b.count - a.count || a.at - b.at;
		});
	}

	/** The names of the groups, in the order of the alphabet. */
	function groups(clips, locale) {
		return Array.from(
			new Set(
				clips
					.map(function (clip) {
						return clip.group;
					})
					.filter(Boolean)
			)
		).sort(function (a, b) {
			return a.localeCompare(b, locale);
		});
	}

	Object.assign(rules, {
		wordsOf: wordsOf,
		indexOf: indexOf,
		search: search,
		apps: apps,
		groups: groups
	});
})(ClipboardSearch);
