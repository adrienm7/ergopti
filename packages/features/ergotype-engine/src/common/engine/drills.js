// packages/features/ergotype-engine/src/common/engine/drills.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Drills
 * DESCRIPTION:
 * The exercise generator of the typing trainer: from the drill the
 * visitor picks, the layout's strokes (keys.js) and the frequency
 * tables of the corpus module (the Lab's built-in corpora), it writes the
 * text to type: words of the home row, of one row, hand or finger, the most
 * frequent bigrams, the 100 or 1000 most frequent words, or a passage of a
 * public-domain text.
 *
 * FEATURES & RATIONALE:
 * 1. A drill that restricts keys (a row, a hand, a finger) allows those keys
 *    on the base level and the space bar, and never yields a character typed
 *    elsewhere: words are taken from the language's frequency list when every
 *    character is typable on the allowed keys, and when too few are, letter
 *    groups of the allowed characters, drawn by their frequency, fill in.
 * 2. Languages are a weighted mix ({id, weight} per language, e.g. 10 %
 *    French, 10 % Italian, 80 % English): each word is drawn from a language
 *    chosen by weight. The data of each language comes from the corpus.
 * 3. The rows and fingers are the Lab's own (the analysis data's geometry and
 *    fingering), so a drill agrees with the Comparer's finger colours.
 * 4. Pure and seeded: the page passes a random source; tests pass a seeded
 *    one (seeded) and get the same text every run. Fail fast on an unknown
 *    drill, finger or language weight, and when nothing is typable.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var TYPING_TRAINER_DRILLS = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	// Drills that keep to some keys, by the row of the Lab's ISO geometry or by finger.
	const ROW_DRILLS = Object.freeze({ top_row: 2, home_row: 3, bottom_row: 4 });
	const HAND_DRILLS = Object.freeze({ left_hand: 'l', right_hand: 'r' });
	const FINGER_DRILL = 'finger';
	// Drills over every key of the layout.
	const WORD_DRILLS = Object.freeze({ words_100: 100, words_1000: 1000 });
	const BIGRAM_DRILL = 'bigrams';
	const TEXT_DRILL = 'text';
	const DRILLS = Object.freeze([
		'home_row',
		'top_row',
		'bottom_row',
		'left_hand',
		'right_hand',
		FINGER_DRILL,
		BIGRAM_DRILL,
		'words_100',
		'words_1000',
		TEXT_DRILL
	]);
	// The board the rows are read on: the Lab's geometry gives each key a row per board.
	const ROW_BOARD = 'iso';
	const SPACE_CODE = 'Space';
	// Under this many typable words a restricted drill adds letter groups.
	const MIN_WORDS = 12;
	// A letter group's length, drawn between these bounds.
	const GROUP_LENGTH = Object.freeze({ min: 2, max: 5 });
	// The bigram drill draws among the language's most frequent letter pairs.
	const BIGRAM_POOL = 40;
	// Each bigram is typed this many times alone, then inside a word.
	const BIGRAM_REPEAT = 2;
	const LETTER = /^\p{L}+$/u;

	const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);

	// ============================
	// ======= 2/ Random ==========
	// ============================

	/**
	 * A seeded random source in [0, 1) (mulberry32), for tests and shared exercises.
	 * @param {number} seed - An integer.
	 * @returns {function(): number}
	 */
	function seeded(seed) {
		if (!Number.isInteger(seed)) throw new Error('typing trainer: a seed is an integer');
		let state = seed >>> 0;
		return () => {
			state = (state + 0x6d2b79f5) >>> 0;
			let t = state;
			t = Math.imul(t ^ (t >>> 15), t | 1);
			t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
			return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
		};
	}

	/** One of the entries, drawn by its weight. */
	function weighted(random, entries, weightOf) {
		let total = 0;
		for (const entry of entries) total += weightOf(entry);
		if (!(total > 0)) throw new Error('typing trainer: nothing to draw from');
		let point = random() * total;
		for (const entry of entries) {
			point -= weightOf(entry);
			if (point < 0) return entry;
		}
		return entries[entries.length - 1];
	}

	const uniform = (random, items) => items[Math.floor(random() * items.length)];

	// ============================
	// ======= 3/ Keys ============
	// ============================

	/**
	 * The keys and levels a drill allows, or null when it allows every key.
	 * @param {string} drill - One of DRILLS.
	 * @param {{geometry: object, fingering: Object<string,string>, finger?: string}} lab -
	 *   The Lab's geometry (code → board → {row}) and the layout's fingering
	 *   (code → finger id such as 'li'); finger for the finger drill.
	 * @returns {{codes: Set<string>, levels: Set<string>}|null}
	 */
	function allowedKeys(drill, lab) {
		if (!DRILLS.includes(drill)) throw new Error(`typing trainer: no drill ${drill}`);
		let keep;
		if (own(ROW_DRILLS, drill))
			keep = (code) => {
				const place = lab.geometry[code] && lab.geometry[code][ROW_BOARD];
				return Boolean(place) && place.row === ROW_DRILLS[drill];
			};
		else if (own(HAND_DRILLS, drill))
			keep = (code) => (lab.fingering[code] || '').startsWith(HAND_DRILLS[drill]);
		else if (drill === FINGER_DRILL) {
			if (!Object.values(lab.fingering).includes(lab.finger))
				throw new Error(`typing trainer: the fingering has no finger ${lab.finger}`);
			keep = (code) => lab.fingering[code] === lab.finger;
		} else return null;
		const codes = new Set(Object.keys(lab.fingering).filter(keep));
		codes.add(SPACE_CODE);
		return { codes, levels: new Set(['base']) };
	}

	// ============================
	// ======= 4/ Languages =======
	// ============================

	/**
	 * Checks a language mix and keeps the languages that weigh something.
	 * @param {{id: string, weight: number, words: [string, number][], bigrams?: [string, number][],
	 *   chars?: [string, number][]}[]} languages
	 * @returns {object[]}
	 */
	function checkedMix(languages) {
		if (!Array.isArray(languages) || languages.length === 0)
			throw new Error('typing trainer: a drill needs at least one language');
		for (const language of languages) {
			if (typeof language.id !== 'string')
				throw new Error('typing trainer: a language needs an id');
			if (!(typeof language.weight === 'number' && language.weight >= 0))
				throw new Error(`typing trainer: ${language.id} has no valid weight`);
			if (!Array.isArray(language.words))
				throw new Error(`typing trainer: ${language.id} has no word list`);
		}
		const kept = languages.filter((language) => language.weight > 0);
		if (kept.length === 0) throw new Error('typing trainer: every language weighs nothing');
		return kept;
	}

	// ============================
	// ======= 5/ Exercises =======
	// ============================

	/** Letter groups drawn from the typable characters of a language, by frequency. */
	function groupsOf(language, typable) {
		const chars = (language.chars || []).filter(
			([char]) => char !== ' ' && LETTER.test(char) && typable(char)
		);
		if (chars.length === 0) return null;
		return (random) => {
			const span = GROUP_LENGTH.max - GROUP_LENGTH.min + 1;
			const length = GROUP_LENGTH.min + Math.floor(random() * span);
			let group = '';
			for (let i = 0; i < length; i++) group += weighted(random, chars, (entry) => entry[1])[0];
			return group;
		};
	}

	/** A word source for one language: draws a word the drill allows. */
	function wordSource(drill, language, typable) {
		const words = language.words.map((entry) => entry[0]).filter((word) => typable(word));
		if (own(WORD_DRILLS, drill)) {
			// The N most frequent words of the language, as the list ranks them.
			const top = language.words
				.slice(0, WORD_DRILLS[drill])
				.map((entry) => entry[0])
				.filter(typable);
			if (top.length === 0) return null;
			return (random) => uniform(random, top);
		}
		if (drill === BIGRAM_DRILL) {
			const pairs = (language.bigrams || [])
				.filter(([pair]) => Array.from(pair).length === 2 && LETTER.test(pair) && typable(pair))
				.slice(0, BIGRAM_POOL);
			if (pairs.length === 0) return null;
			let queue = [];
			return (random) => {
				if (queue.length === 0) {
					const pair = weighted(random, pairs, (entry) => entry[1])[0];
					const word = words.find((candidate) => candidate.includes(pair) && candidate !== pair);
					queue = Array(BIGRAM_REPEAT).fill(pair);
					if (word) queue.push(word);
				}
				return queue.shift();
			};
		}
		const groups = groupsOf(language, typable);
		if (words.length >= MIN_WORDS) return (random) => uniform(random, words);
		if (!groups) return words.length ? (random) => uniform(random, words) : null;
		if (words.length === 0) return groups;
		return (random) => (random() < 0.5 ? uniform(random, words) : groups(random));
	}

	/**
	 * The words of a drill, separated by spaces.
	 * @param {object} spec
	 * @param {string} spec.drill - One of DRILLS except 'text'.
	 * @param {object[]} spec.languages - {id, weight, words: [[word, count]] most
	 *   frequent first, bigrams: [[pair, count]], chars: [[char, count]]}.
	 * @param {function(string): boolean} spec.typable - From TYPING_TRAINER_KEYS.typableBy.
	 * @param {function(): number} spec.random - A random source in [0, 1).
	 * @param {number} spec.count - How many words.
	 * @returns {string}
	 * @throws {Error} code no_typable_word when the layout types nothing the drill asks.
	 */
	function words(spec) {
		if (!DRILLS.includes(spec.drill) || spec.drill === TEXT_DRILL)
			throw new Error(`typing trainer: no word drill ${spec.drill}`);
		if (!Number.isInteger(spec.count) || spec.count < 1)
			throw new Error('typing trainer: a drill has at least one word');
		const sources = checkedMix(spec.languages)
			.map((language) => ({
				weight: language.weight,
				draw: wordSource(spec.drill, language, spec.typable)
			}))
			.filter((source) => source.draw);
		if (sources.length === 0) {
			const error = new Error('typing trainer: nothing of this drill is typable');
			error.code = 'no_typable_word';
			throw error;
		}
		const out = [];
		for (let i = 0; i < spec.count; i++)
			out.push(weighted(spec.random, sources, (source) => source.weight).draw(spec.random));
		return out.join(' ');
	}

	/**
	 * A passage of a text, whole sentences whose characters the layout types.
	 * @param {string} text - The source text.
	 * @param {{typable: function(string): boolean, random: function(): number, length: number}} spec -
	 *   length: the passage ends with the sentence that reaches it.
	 * @returns {string}
	 * @throws {Error} code no_typable_passage when no sentence is typable.
	 */
	function passage(text, spec) {
		if (!Number.isInteger(spec.length) || spec.length < 1)
			throw new Error('typing trainer: a passage has a length');
		const sentences = text
			// Line breaks and runs of plain spaces join the text; a no-break space
			// stays, for the equivalence settings to judge.
			.replace(/[ \t\r\n]+/gu, ' ')
			// The space after a sentence becomes the cut. No lookbehind: WebKit before
			// Safari 16.4 cannot read one and refuses the whole file.
			.replace(/([.!?…])\s+/gu, '$1\u0000')
			.split('\u0000')
			.map((sentence) => sentence.trim())
			.filter((sentence) => sentence !== '' && spec.typable(sentence));
		if (sentences.length === 0) {
			const error = new Error('typing trainer: no sentence of the text is typable');
			error.code = 'no_typable_passage';
			throw error;
		}
		const start = Math.floor(spec.random() * sentences.length);
		const out = [];
		let length = 0;
		// From a random sentence on, going back to the first one at the end of the text.
		for (let n = 0; n < sentences.length && length < spec.length; n++) {
			const sentence = sentences[(start + n) % sentences.length];
			out.push(sentence);
			length += sentence.length + 1;
		}
		return out.join(' ');
	}

	return Object.freeze({
		DRILLS,
		TEXT_DRILL,
		FINGER_DRILL,
		WORD_DRILLS,
		seeded,
		allowedKeys,
		checkedMix,
		words,
		passage
	});
})();
