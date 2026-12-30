// _shared/ui/emoji_picker/emoji_catalogue.js

/**
 * ==============================================================================
 * MODULE: Emoji Catalogue And Search
 * DESCRIPTION:
 * Every emoji of Unicode with its skin tones, and the search that finds one by
 * its names and keywords, ranked as the phone keyboards rank (Emoji.find of the
 * Android keyboard): an emoji that has every typed word whole before one that
 * has a word only by its beginning, then the most used, then the usual ones in
 * their order, then the shortest name, then the order of Unicode.
 *
 * FEATURES & RATIONALE:
 * 1. A classic script that defines one global, so the emoji picker of the
 *    computers loads it with a <script> tag and the npm package runs the same
 *    file; both replay emoji_search_vectors.json.
 * 2. Pure: the texts, the uses and what the font draws are arguments. A page
 *    asks its font only about the emojis that already match, since measuring
 *    all of them would delay its opening.
 * 3. The syntax stays within the oldest engine of the app's windows.
 * ==============================================================================
 */

/* exported EMOJI_CATALOGUE */
var EMOJI_CATALOGUE = (function () {
	'use strict';

	/** The skin tone modifiers of Unicode, from the first to the last. */
	var FIRST_TONE = 0x1f3fb;
	var TONES = 5;
	var GROUP = /^# (.+)$/;
	/** The first line of a file of names whose language words.txt has. */
	var PLACE = /^# (\d+)\n/;

	/**
	 * @typedef {object} CatalogueEmoji
	 * @property {number} at Its place in the order of Unicode.
	 * @property {string} text The emoji itself.
	 * @property {string} title The French name of the list.
	 * @property {string} group Its group in Unicode, in English.
	 * @property {string[]} tones The same with each skin tone, when it has some.
	 * @property {string} names Its names, « ; » between two, a space around each word.
	 * @property {string} words Its keywords, a space around each.
	 */

	/**
	 * The words of a text without accents nor capitals.
	 * @param {string} text
	 * @returns {string[]}
	 */
	function split(text) {
		return text
			.toLowerCase()
			.replace(/œ/g, 'oe')
			.replace(/æ/g, 'ae')
			.replace(/ß/g, 'ss')
			.normalize('NFD')
			.replace(/\p{M}+/gu, '')
			.split(/[^\p{L}\p{N}]+/u)
			.filter(Boolean);
	}

	/**
	 * The skin tones an emoji carries, 0 for the first.
	 * @param {string} written
	 * @returns {number[]}
	 */
	function tonesOf(written) {
		return Array.from(written)
			.map(function (character) {
				return character.codePointAt(0) - FIRST_TONE;
			})
			.filter(function (tone) {
				return tone >= 0 && tone < TONES;
			});
	}

	/**
	 * The emojis of the list, in its order.
	 * @param {string} list The content of list.txt; its first line names the versions.
	 * @returns {CatalogueEmoji[]}
	 */
	function read(list) {
		var group = '';
		var all = [];
		list
			.split('\n')
			.slice(1)
			.filter(Boolean)
			.forEach(function (line) {
				var heading = GROUP.exec(line);
				if (heading) {
					group = heading[1];
					return;
				}
				var fields = line.split('\t');
				all.push({
					at: all.length,
					text: fields[0],
					title: fields[1],
					group: group,
					tones: fields[2] ? fields[2].split(' ') : [],
					names: '',
					words: ''
				});
			});
		return all;
	}

	/** Refuses a file whose lines are not those of the list: each emoji would get its neighbor's words. */
	function linesFor(text, all, what) {
		var lines = text.replace(/\n$/, '').split('\n');
		if (lines.length !== all.length)
			throw new Error(
				'emoji catalogue: ' + lines.length + ' lines of ' + what + ' for ' + all.length + ' emojis'
			);
		return lines;
	}

	/** Whether an emoji has each of these texts in its names or its keywords. */
	function has(emoji, asked) {
		return asked.every(function (word) {
			return emoji.names.indexOf(word) >= 0 || emoji.words.indexOf(word) >= 0;
		});
	}

	/** How many words the shortest name with all these texts has. */
	function shortest(emoji, asked) {
		return emoji.names.split(';').reduce(function (least, name) {
			var all = asked.every(function (word) {
				return name.indexOf(word) >= 0;
			});
			return all ? Math.min(least, name.trim().split(' ').length) : least;
		}, Infinity);
	}

	/** The order of two answers of a search, the best first. */
	function better(a, b) {
		if (a.whole !== b.whole) return a.whole ? -1 : 1;
		if (a.used !== b.used) return b.used - a.used;
		if (a.usual !== b.usual) return a.usual - b.usual;
		// Two names that hold no typed word are both infinite, and their difference is no number.
		if (a.length !== b.length) return a.length - b.length;
		return a.emoji.at - b.emoji.at;
	}

	/** Gives each emoji the names and the words a search reads, from the lines of words.txt. */
	function addWords(all, words) {
		linesFor(words, all, 'words').forEach(function (line, at) {
			var bar = line.indexOf('|');
			all[at].names = ' ' + line.slice(0, bar).replace(/;/g, ' ; ') + ' ';
			all[at].words = ' ' + line.slice(bar + 1) + ' ';
		});
	}

	/** Every emoji by its text, and by each of its skin tones. */
	function textsOf(all) {
		var byText = new Map();
		all.forEach(function (emoji) {
			[emoji.text].concat(emoji.tones).forEach(function (written) {
				byText.set(written, emoji);
			});
		});
		return byText;
	}

	/**
	 * Builds a catalogue.
	 * @param {{list: string, words: string, usual: string}} data list.txt, words.txt and the
	 *   usual emojis of emoji.json.
	 */
	function create(data) {
		var all = read(data.list);
		addWords(all, data.words);
		var byText = textsOf(all);
		var usual = data.usual + ' ';

		/** The place of an emoji among the usual ones, after all of them when it is not one. */
		function usualRank(text) {
			var at = usual.indexOf(text + ' ');
			return at < 0 ? data.usual.length : at;
		}

		/**
		 * Names the emojis in one more language, which the search then reads too.
		 * @param {string} names A file of names/: one line for each emoji. A language of
		 *   words.txt starts with « # » and the place of its names there, and a line it
		 *   leaves empty is that name; another one adds « | » and its keywords.
		 */
		function addNames(names) {
			var place = PLACE.exec(names);
			linesFor(names.replace(PLACE, ''), all, 'names').forEach(function (line, at) {
				var emoji = all[at];
				if (place) {
					emoji.title = line || emoji.names.split(';')[place[1]].trim();
					return;
				}
				var bar = line.indexOf('|');
				emoji.title = line.slice(0, bar);
				emoji.names += '; ' + split(emoji.title).join(' ') + ' ';
				emoji.words += line.slice(bar + 1) + ' ';
			});
		}

		/**
		 * The emojis that have every word typed, or words that begin so, the best first.
		 * @param {string} typed
		 * @param {(text: string) => number} used How much the user uses an emoji now.
		 * @param {(emoji: CatalogueEmoji) => boolean} [draws] Whether the font can draw it.
		 * @returns {CatalogueEmoji[]}
		 */
		function find(typed, used, draws) {
			var starts = split(typed).map(function (word) {
				return ' ' + word;
			});
			if (!starts.length) return [];
			var wholes = starts.map(function (word) {
				return word + ' ';
			});
			return all
				.filter(function (emoji) {
					return has(emoji, starts) && (!draws || draws(emoji));
				})
				.map(function (emoji) {
					var whole = has(emoji, wholes);
					return {
						emoji: emoji,
						whole: whole,
						used: used(emoji.text),
						usual: usualRank(emoji.text),
						length: shortest(emoji, whole ? wholes : starts)
					};
				})
				.sort(better)
				.map(function (found) {
					return found.emoji;
				});
		}

		return {
			all: all,
			addNames: addNames,
			find: find,
			/** The emoji a text is, its skin tones aside; undefined when it is none. */
			get: function (text) {
				return byText.get(text);
			}
		};
	}

	/**
	 * An emoji with one skin tone for all its people.
	 * @param {CatalogueEmoji} emoji
	 * @param {number} tone 0 for none, then 1 to 5.
	 * @returns {string} The emoji itself when it has no such tone.
	 */
	function toned(emoji, tone) {
		var written = emoji.tones.filter(function (text) {
			return tonesOf(text).every(function (one) {
				return one === tone - 1;
			});
		})[0];
		return written || emoji.text;
	}

	/**
	 * The name of an emoji as written, with its skin tones.
	 * @param {CatalogueEmoji} emoji
	 * @param {string} written
	 * @param {string[]} toneNames The names of the five tones, in the order of Unicode.
	 * @returns {string}
	 */
	function nameOf(emoji, written, toneNames) {
		return [emoji.title]
			.concat(
				tonesOf(written).map(function (tone) {
					return toneNames[tone];
				})
			)
			.join(', ');
	}

	return Object.freeze({
		TONES: TONES,
		create: create,
		split: split,
		toned: toned,
		nameOf: nameOf
	});
})();
