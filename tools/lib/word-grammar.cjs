// tools/lib/word-grammar.cjs

/**
 * ==============================================================================
 * MODULE: Words In Context, Their Grammar
 * DESCRIPTION:
 * Learns what pairs of words cannot show: that a verb after « j’ai » is a
 * participle and that a noun after « les » is a plural, whatever the verb and
 * the noun.
 * 1. The words are put in a few classes by the words that stand around them; the
 *    most frequent ones, which are the tools of the grammar, have one each.
 * 2. Tables say how much a class around a word (three before it, one after it)
 *    speaks for each class of the word itself. They are learned by telling each
 *    word of the texts from those a hand writes in its place: another ending,
 *    other accents, one letter more, less or changed.
 *
 * Everything an engine reads is a whole number, in the zipf10 of the scores.
 * The same texts give the same tables: the only chance is a seeded one.
 * ==============================================================================
 */

'use strict';

const { fold, readCharset } = require('../build/build-dictionaries.cjs');
const { seeded } = require('./seeded-random.cjs');
const { BREAK, START } = require('./word-context-inputs.cjs');

/** What is no word of the vocabulary, as a class: the engines read the same numbers. */
const CLASS = Object.freeze({ unknown: 0, start: 1, break: 2, none: 3 });
const FIRST_CLASS = Object.keys(CLASS).length;
/** Where the words around stand, in the order of the tables. */
const POSITIONS = Object.freeze([-3, -2, -1, 1]);

const SCORE_UNIT = Math.LN10 / 10;
const HIGHEST = 127;
/** A smaller change is not worth its time. */
const LEAST_SLOPE = 1e-3;

// =========================================
// =========================================
// ======= 1/ Numbers ======================
// =========================================
// =========================================

/**
 * Numbers the tokens of the learned sentences, one sentence after the other.
 * @param {{tokens: string[], weight: number}[]} sentences Tokenized sentences; each starts with START.
 * @param {Map<string, number>} places The place of each word.
 * @returns {{ids: Int32Array, weights: Float32Array}} A place plus FIRST_CLASS, or a CLASS; and what each counts for.
 */
function numbered(sentences, places) {
	const length = sentences.reduce((sum, { tokens }) => sum + tokens.length, 0);
	const ids = new Int32Array(length);
	const weights = new Float32Array(length);
	let at = 0;
	for (const { tokens, weight } of sentences) {
		for (const token of tokens) {
			const place = places.get(token.toLowerCase());
			if (token === START) ids[at] = CLASS.start;
			else if (token === BREAK) ids[at] = CLASS.break;
			else ids[at] = place === undefined ? CLASS.unknown : place + FIRST_CLASS;
			weights[at++] = weight;
		}
	}
	return { ids, weights };
}

// =========================================
// =========================================
// ======= 2/ Classes ======================
// =========================================
// =========================================

/**
 * Makes a vector as long as one.
 * @param {Float32Array} vector Changed in place.
 * @returns {boolean} Whether it had a length.
 */
function normalise(vector) {
	let length = 0;
	for (const value of vector) length += value * value;
	length = Math.sqrt(length);
	if (length === 0) return false;
	for (let k = 0; k < vector.length; k++) vector[k] /= length;
	return true;
}

/**
 * Describes each word by the frequent words before and after it, and by its ending, which says more of a rare one.
 * @param {string[]} words The vocabulary.
 * @param {Int32Array} ids The texts.
 * @param {Float32Array} weights What each word of them counts for.
 * @param {Float64Array} counts How often each id comes.
 * @param {number[]} order The places, most frequent first.
 * @param {object} rules The [grammar] table.
 * @returns {Float32Array} One vector of rules.dimensions after the other.
 */
function describe(words, ids, weights, counts, order, rules) {
	const { dimensions: size, landmarks, ending_weight: endingWeight, rare } = rules;
	const column = new Int32Array(words.length + FIRST_CLASS).fill(-1);
	order.slice(0, landmarks).forEach((place, i) => (column[place + FIRST_CLASS] = i));
	column[CLASS.start] = landmarks;
	column[CLASS.break] = landmarks + 1;
	const side = landmarks + 2;
	const near = new Float32Array(words.length * 2 * side);
	for (let i = 1; i < ids.length; i++) {
		const row = (ids[i] - FIRST_CLASS) * 2 * side;
		if (row < 0) continue;
		const before = column[ids[i - 1]];
		if (before >= 0) near[row + before] += weights[i];
		const after = i + 1 < ids.length ? column[ids[i + 1]] : -1;
		if (after >= 0) near[row + side + after] += weights[i];
	}
	const total = counts.reduce((sum, count) => sum + count, 0);
	const usual = new Float64Array(2 * side);
	for (let i = 0; i < near.length; i++) usual[i % usual.length] += near[i];
	// Random directions keep the distances and make the vectors ten times shorter.
	const chance = seeded(1);
	const directions = Float32Array.from({ length: 2 * side * size }, () =>
		chance() < 0.5 ? -1 : 1
	);
	const endings = new Map();
	const directionOf = (ending) => {
		if (!endings.has(ending)) {
			const own = seeded([...ending].reduce((h, c) => Math.imul(h, 33) ^ c.codePointAt(0), 5381));
			endings.set(
				ending,
				Float32Array.from({ length: size }, () => (own() < 0.5 ? -1 : 1) / Math.sqrt(size))
			);
		}
		return endings.get(ending);
	};
	const vectors = new Float32Array(words.length * size);
	words.forEach((word, place) => {
		const vector = vectors.subarray(place * size, (place + 1) * size);
		const count = counts[place + FIRST_CLASS];
		for (let c = 0; c < 2 * side; c++) {
			const seen = near[place * 2 * side + c];
			if (seen === 0) continue;
			const value = Math.sqrt(seen / count) - Math.sqrt(usual[c] / total) / 2;
			for (let k = 0; k < size; k++) vector[k] += value * directions[c * size + k];
		}
		normalise(vector);
		const share = endingWeight / Math.sqrt(1 + count / rare);
		for (let letters = 1; letters <= 3 && word.length >= letters + 2; letters++) {
			const direction = directionOf(word.slice(-letters));
			for (let k = 0; k < size; k++) vector[k] += share * direction[k];
		}
		normalise(vector);
	});
	return vectors;
}

/**
 * Puts the words in classes: the most frequent ones alone, the others with those used like them.
 * @param {string[]} words The vocabulary.
 * @param {Int32Array} ids The texts.
 * @param {Float32Array} weights What each word of them counts for.
 * @param {object} rules The [grammar] table.
 * @returns {Uint8Array} The class of each id.
 */
function classify(words, ids, weights, rules) {
	const { classes, alone, dimensions: size, rounds } = rules;
	const counts = new Float64Array(words.length + FIRST_CLASS);
	for (let i = 0; i < ids.length; i++) counts[ids[i]] += weights[i];
	const order = [...words.keys()].sort(
		(a, b) => counts[b + FIRST_CLASS] - counts[a + FIRST_CLASS] || a - b
	);
	const vectors = describe(words, ids, weights, counts, order, rules);
	const vectorOf = (place) => vectors.subarray(place * size, (place + 1) * size);
	const found = new Uint8Array(words.length + FIRST_CLASS);
	for (const own of Object.values(CLASS)) if (own < FIRST_CLASS) found[own] = own;
	order.slice(0, alone).forEach((place, i) => (found[place + FIRST_CLASS] = FIRST_CLASS + i));
	const shared = order.slice(alone);
	const first = FIRST_CLASS + alone;
	const groups = classes - first;
	let centres = new Float32Array(groups * size);
	for (let g = 0; g < groups; g++) centres.set(vectorOf(shared[g * 3]), g * size);
	for (let round = 0; round < rounds; round++) {
		const moved = new Float32Array(groups * size);
		for (const place of shared) {
			const vector = vectorOf(place);
			let best = 0;
			let highest = -Infinity;
			for (let g = 0; g < groups; g++) {
				let closeness = 0;
				for (let k = 0; k < size; k++) closeness += centres[g * size + k] * vector[k];
				if (closeness > highest) {
					highest = closeness;
					best = g;
				}
			}
			found[place + FIRST_CLASS] = first + best;
			const mass = Math.sqrt(counts[place + FIRST_CLASS] + 1);
			for (let k = 0; k < size; k++) moved[best * size + k] += mass * vector[k];
		}
		for (let g = 0; g < groups; g++) {
			const centre = moved.subarray(g * size, (g + 1) * size);
			// A class nobody joined starts again from a word of its own.
			if (!normalise(centre))
				centre.set(vectorOf(shared[(groups * 3 + g * round) % shared.length]));
		}
		centres = moved;
	}
	return found;
}

// =========================================
// =========================================
// ======= 3/ Words mixed up ===============
// =========================================
// =========================================

/**
 * Adds a value to the list a map holds for a key.
 * @param {Map<string, number[]>} map The lists.
 * @param {string} key The key.
 * @param {number} value The value.
 * @returns {void}
 */
function append(map, key, value) {
	const list = map.get(key);
	if (list) list.push(value);
	else map.set(key, [value]);
}

/** A text, and the same without each of its letters. */
function* shortened(text) {
	yield text;
	for (let i = 0; i < text.length; i++) {
		if (text[i] !== text[i - 1]) yield text.slice(0, i) + text.slice(i + 1);
	}
}

/**
 * The words a hand writes for each word: the same letters with other accents, other endings, one letter more, less or
 * changed; the most frequent ones.
 * @param {{word: string, score: number}[]} vocabulary The words.
 * @param {object} rules The [grammar] table.
 * @returns {Int32Array[]} The places of the others, by place.
 */
function mixedUp(vocabulary, rules) {
	const { rivals, ending_letters: most, longest } = rules;
	const charset = readCharset();
	const folds = vocabulary.map(({ word }) => fold(word.replaceAll('’', ''), charset));
	const byFold = new Map();
	const byStem = new Map();
	const byShortened = new Map();
	const stems = (word) => {
		const found = [];
		for (let cut = 0; cut <= most && word.length - cut >= most; cut++) {
			found.push(word.slice(0, word.length - cut));
		}
		return found;
	};
	vocabulary.forEach(({ word }, place) => {
		append(byFold, folds[place], place);
		for (const stem of stems(word)) append(byStem, stem, place);
		if (folds[place].length <= longest) {
			for (const text of shortened(folds[place])) append(byShortened, text, place);
		}
	});
	const likeliest = (places) =>
		[...places].sort((a, b) => vocabulary[b].score - vocabulary[a].score || a - b).slice(0, rivals);
	return vocabulary.map(({ word }, place) => {
		const endings = new Set(stems(word).flatMap((stem) => byStem.get(stem)));
		const edits = new Set();
		if (folds[place].length <= longest) {
			for (const text of shortened(folds[place])) {
				for (const other of byShortened.get(text)) if (!endings.has(other)) edits.add(other);
			}
		}
		const chosen = new Set([
			...byFold.get(folds[place]),
			...likeliest(endings),
			...likeliest(edits)
		]);
		chosen.delete(place);
		return Int32Array.from(chosen);
	});
}

// =========================================
// =========================================
// ======= 4/ Tables =======================
// =========================================
// =========================================

/** Whether an id is the start of a sentence, a number or a quote. */
const isMark = (id) => id === CLASS.start || id === CLASS.break;

/**
 * The classes around a word.
 * @param {Int32Array} ids The texts.
 * @param {number} at Where the word is.
 * @param {Uint8Array} classOf The class of each id.
 * @param {boolean} isFollowed Whether the word after it is known.
 * @param {Int32Array} around Receives a class for each position, -1 for one that is not known.
 * @returns {void}
 */
function look(ids, at, classOf, isFollowed, around) {
	POSITIONS.forEach((position, p) => {
		if (position > 0) {
			around[p] = !isFollowed ? -1 : at + 1 < ids.length ? classOf[ids[at + 1]] : CLASS.start;
			return;
		}
		// Nothing is read beyond the start of the sentence, a number or a quote.
		let reached = -1;
		while (reached > position && !isMark(ids[at + reached])) reached--;
		around[p] = reached > position ? CLASS.none : classOf[ids[at + position]];
	});
}

/** The scores being learned, and how one word of the texts moves them. */
class Tables {
	/**
	 * @param {number} classes How many classes there are.
	 * @param {number} rate The size of a step.
	 */
	constructor(classes, rate) {
		this.classes = classes;
		this.rate = rate;
		this.scores = new Float32Array(POSITIONS.length * classes * classes);
		this.steps = new Float32Array(this.scores.length).fill(0.01);
		this.around = new Int32Array(POSITIONS.length);
	}

	/** Where the scores of the class around at a position start. */
	row(position) {
		return (position * this.classes + this.around[position]) * this.classes;
	}

	/** What the classes around say of a class. */
	scoreOf(own) {
		let score = 0;
		for (let p = 0; p < this.around.length; p++) {
			if (this.around[p] >= 0) score += this.scores[this.row(p) + own];
		}
		return score;
	}

	/** Makes a class less likely here when the slope is positive, likelier when it is negative. */
	move(own, slope) {
		for (let p = 0; p < this.around.length; p++) {
			if (this.around[p] < 0) continue;
			const cell = this.row(p) + own;
			this.steps[cell] += slope * slope;
			this.scores[cell] -= (this.rate * slope) / Math.sqrt(this.steps[cell]);
		}
	}

	/**
	 * Learns from one word: it should win over those written in its place.
	 * @param {Float64Array} alone The score of each candidate anywhere, in natural logarithms, the right one first.
	 * @param {Int32Array} owns Their classes.
	 * @param {Float64Array} share Room for their chances.
	 * @param {number} count How many they are.
	 * @returns {void}
	 */
	tell(alone, owns, share, count) {
		let highest = -Infinity;
		for (let j = 0; j < count; j++) {
			share[j] = alone[j] + this.scoreOf(owns[j]);
			highest = Math.max(highest, share[j]);
		}
		let total = 0;
		for (let j = 0; j < count; j++) total += share[j] = Math.exp(share[j] - highest);
		for (let j = 0; j < count; j++) {
			const slope = share[j] / total - (j === 0 ? 1 : 0);
			if (Math.abs(slope) >= LEAST_SLOPE) this.move(owns[j], slope);
		}
	}

	/** The scores as an engine reads them; one under `least` is none. */
	rounded(least) {
		return Int8Array.from(this.scores, (value) => {
			const score = Math.round(value / SCORE_UNIT);
			return Math.abs(score) < least ? 0 : Math.max(-HIGHEST, Math.min(HIGHEST, score));
		});
	}
}

/**
 * Learns the tables: each word of the texts against those written in its place.
 * @param {{word: string, score: number}[]} vocabulary The words.
 * @param {{ids: Int32Array, weights: Float32Array}} texts The texts.
 * @param {Uint8Array} classOf The class of each id.
 * @param {object} rules The [grammar] table.
 * @returns {Int8Array} By position, class there, then class of the word.
 */
function learn(vocabulary, { ids, weights }, classOf, rules) {
	const others = mixedUp(vocabulary, rules);
	const tables = new Tables(rules.classes, rules.rate);
	const chance = seeded(2);
	const heaviest = weights.reduce((a, b) => Math.max(a, b), 0);
	// The candidates of each word, itself first: how likely they are anywhere, and their classes.
	const candidates = others.map((places, right) => {
		const all = [right, ...places];
		return {
			alone: Float64Array.from(all, (place) => vocabulary[place].score * SCORE_UNIT),
			owns: Int32Array.from(all, (place) => classOf[place + FIRST_CLASS])
		};
	});
	const share = new Float64Array(Math.max(0, ...others.map((places) => places.length)) + 1);
	for (let pass = 0; pass < rules.passes; pass++) {
		for (let i = 1; i < ids.length; i++) {
			const right = ids[i] - FIRST_CLASS;
			if (right < 0 || others[right].length === 0) continue;
			// A text that counts less is read less often.
			if (chance() * heaviest > weights[i] * rules.reading) continue;
			look(ids, i, classOf, chance() >= rules.alone_share, tables.around);
			const { alone, owns } = candidates[right];
			tables.tell(alone, owns, share, owns.length);
		}
	}
	return tables.rounded(rules.least);
}

// =========================================
// =========================================
// ======= 5/ Entry ========================
// =========================================
// =========================================

const BYTE = 0x100;
const hex = (value) => ((value + BYTE) % BYTE).toString(16).padStart(2, '0');
const PER_LINE = 100;

/**
 * The words as the engines number them: those of context.txt, then those of the dictionary it lacks.
 * @param {{word: string, score: number}[]} predicted The words of context.txt, in order.
 * @param {Map<string, number>} frequent The words of the dictionary an engine corrects to, with their score, in order.
 * @returns {{vocabulary: {word: string, score: number}[], places: Map<string, number>}} The words and their places.
 */
function numberedWords(predicted, frequent) {
	const vocabulary = predicted.map(({ word, score }) => ({ word, score }));
	const places = new Map(vocabulary.map(({ word }, place) => [word, place]));
	for (const [word, score] of frequent) {
		if (places.has(word)) continue;
		places.set(word, vocabulary.length);
		vocabulary.push({ word, score });
	}
	return { vocabulary, places };
}

/**
 * The place of each word, as the engines number them.
 * @param {{word: string, score: number}[]} predicted The words of context.txt, in order.
 * @param {Map<string, number>} frequent The words of the dictionary, in order.
 * @returns {Map<string, number>} The places.
 */
const placesOf = (predicted, frequent) => numberedWords(predicted, frequent).places;

/**
 * Learns the grammar of a language and writes it as the sections of context.txt.
 * @param {{tokens: string[], weight: number}[]} sentences The learned sentences.
 * @param {{word: string, score: number}[]} predicted The words of context.txt, in order.
 * @param {Map<string, number>} frequent The words of the dictionary an engine corrects to, with their score, in order.
 * @param {object} rules The [grammar] table of context.toml.
 * @returns {string[]} The lines.
 */
function grammarSections(sentences, predicted, frequent, rules) {
	const { vocabulary, places } = numberedWords(predicted, frequent);
	const texts = numbered(sentences, places);
	const words = vocabulary.map(({ word }) => word);
	const classOf = classify(words, texts.ids, texts.weights, rules);
	// The texts write « cœur » and the dictionary « coeur »: one word, one class.
	words.forEach((word, place) => {
		const joined = places.get(word.replace(/oe/g, 'œ'));
		if (joined !== undefined) classOf[place + FIRST_CLASS] = classOf[joined + FIRST_CLASS];
	});
	const table = learn(vocabulary, texts, classOf, rules);
	const lines = ['@classes'];
	for (let from = FIRST_CLASS; from < classOf.length; from += PER_LINE) {
		lines.push([...classOf.subarray(from, from + PER_LINE)].map(hex).join(''));
	}
	lines.push('@grammar');
	for (let from = 0; from < table.length; from += rules.classes) {
		lines.push([...table.subarray(from, from + rules.classes)].map(hex).join(''));
	}
	return lines;
}

module.exports = { grammarSections, placesOf };
