// tools/codegen/touch-keyboard/braille-words.cjs

/**
 * ==============================================================================
 * MODULE: Contracted Braille
 * DESCRIPTION:
 * Reads a word of contracted braille (BrailleWords.java does the same), for the tests
 * and for the measures (measure-braille.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. A cell means a letter, a group of letters or a whole word, depending on what
 *    stands around it: a word is only read once all its cells are there.
 * 2. What the cells may mean is data, one file for each code (catalog/common). Nothing
 *    here belongs to one language.
 * 3. The groups are read from the end of the word: what a cell means depends on the
 *    letter that follows, never on the one before.
 * 4. The rules leave a few words with two readings. The words of the phone then decide,
 *    and only then: without them the first reading stands.
 * ==============================================================================
 */

'use strict';

const CASES = require('./braille-cases.cjs');

/** The codes, and the file of the catalog that holds each; a contracted one completes that of its language. */
const FILES = Object.freeze({
	fr: 'braille',
	fr_contracted: 'braille_fr_contracted',
	en: 'braille_en',
	en_contracted: 'braille_en_contracted'
});
const VOWELS = new Set('aeiouyàâäéèêëîïôöùûüœæ');
const withSign = (sign, text) => (text === null ? null : sign + text);
const raised = (text, how) => (text === null ? null : how(text));
/** Fewer cells than this are a sign of their own, which takes no ending and joins no other word. */
const JOINED = 2;

const byDots = (list) => new Map(list.map(({ text, dots }) => [dots, text]));
const isLetters = (text) => /^\p{L}+$/u.test(text);
const upper = (text) => text.toUpperCase();
const title = (text) => text.replace(/\p{L}/u, upper);

class BrailleWords {
	/**
	 * @param {object} base The code letter by letter: braille.json or braille_en.json.
	 * @param {object} code The contractions: braille_fr_contracted.json or braille_en_contracted.json.
	 * @param {?function(string): number} weigh How likely a word in small letters is, 0 when it does not exist; null
	 *     while no word is read.
	 */
	constructor(base, code, weigh = null) {
		this.base = base;
		this.code = code;
		this.weigh = weigh;
		this.letters = byDots(base.letters);
		this.digits = byDots(base.digits);
		this.pairs = byDots(base.pairs);
		this.words = byDots(code.words);
		this.opens = byDots(code.opens);
		this.closes = byDots(code.closes);
		this.shorts = byDots(code.apostrophe.short);
		this.groups = new Map();
		// « é » of the English code is a letter of several cells.
		const accents = base.pairs.filter(({ text }) => isLetters(text));
		for (const group of [
			...code.groups,
			...accents.map((one) => ({ ...one, left: 'any', right: 'any' }))
		]) {
			const first = group.dots.split(' ')[0];
			if (!this.groups.has(first)) this.groups.set(first, []);
			this.groups.get(first).push({ ...group, cells: group.dots.split(' ') });
		}
		// Of two groups that begin alike, the longer one is meant.
		for (const list of this.groups.values()) list.sort((a, b) => b.cells.length - a.cells.length);
	}

	/** How likely a text is: 0 for none. */
	likely(text) {
		return this.weigh === null || text === null ? 0 : this.weigh(text.toLowerCase());
	}

	/** The likeliest of these texts, the first of them when none is a word. */
	likeliest(texts) {
		return texts.reduce((best, text) => (this.likely(text) > this.likely(best) ? text : best));
	}

	/**
	 * The text of the cells between two spaces.
	 * @param {string[]} cells The dots of each one.
	 * @returns {?string} Null when no reading exists.
	 */
	read(cells) {
		// Signs on both sides are taken off in any order: without this, each one doubles the work.
		this.parts = new Map();
		return this.part(cells);
	}

	part(cells) {
		const dots = cells.join(' ');
		if (!this.parts.has(dots))
			this.parts.set(dots, this.whole(dots) ?? this.closed(cells) ?? this.opened(cells));
		return this.parts.get(dots);
	}

	/** A word, a sign or a locution that stands for itself. */
	whole(dots) {
		return this.words.get(dots) ?? this.pairs.get(dots) ?? null;
	}

	/** The sign that ends the text of these cells, unless the word needs its cell. */
	closed(cells) {
		if (cells.length < 2) return null;
		for (const [dots, text] of this.closes) {
			const own = dots.split(' ');
			const rest = cells.slice(0, -own.length);
			if (rest.length === 0 || cells.slice(-own.length).join(' ') !== dots) continue;
			const before = this.part(rest);
			if (before === null) continue;
			if (this.groups.has(dots) && this.isInWord(cells, before)) continue;
			return before + text;
		}
		return null;
	}

	/** Whether the last cell belongs to the word: « musicien », not « musici? ». */
	isInWord(cells, before) {
		const word = this.likely(this.plain(cells));
		return before.length < JOINED ? word > 0 : word > this.likely(before);
	}

	/** What stands before the first letter: a sign, capitals, the sign of the letters or of the numbers. */
	opened(cells) {
		const [first, ...rest] = cells;
		if (rest.length === 0) return this.inside(cells);
		const signed = this.signed(cells);
		if (signed !== null) return signed;
		if (this.opens.has(first)) return withSign(this.opens.get(first), this.part(rest));
		if (first === this.base.number && this.digits.has(rest[0])) return this.numbered(rest);
		if (first === this.base.letter) return this.lettered(rest);
		if (first === this.code.emphasis) return this.part(rest);
		return first === this.base.capital ? this.capitals(rest) : this.inside(cells);
	}

	/** What follows a sign of two cells: « €50 ». */
	signed(cells) {
		const sign = cells.length > 2 ? this.pairs.get(cells.slice(0, 2).join(' ')) : undefined;
		if (sign === undefined || isLetters(sign)) return null;
		// « bleu » begins with the cells of « € ».
		const word = this.groups.has(cells[0]) ? this.plain(cells) : null;
		if (word !== null && (this.weigh === null || this.likely(word) > 0)) return null;
		return withSign(sign, this.part(cells.slice(2)));
	}

	/** After the sign of the letters, once or twice: nothing is abbreviated. */
	lettered(cells) {
		if (cells[0] === this.base.letter) return this.opened(cells);
		return this.spelled(cells) ?? this.grouped(cells);
	}

	/** After the sign of the capitals: once for a letter, twice for a word. */
	capitals(cells) {
		if (cells[0] !== this.base.capital) return raised(this.named(cells), title);
		return cells.length > 1 ? raised(this.named(cells.slice(1)), upper) : null;
	}

	/** After a capital: a name, which nothing abbreviates, unless the contracted word is known. */
	named(cells) {
		const text = this.part(cells);
		if (this.weigh === null || this.likely(text) > 0) return text;
		return this.code.spelledNames ? (this.spelled(cells) ?? text) : text;
	}

	/** Letter by letter. */
	spelled(cells) {
		if (cells[0] === this.base.capital && cells.length > 1 && !this.letters.has(cells[0])) {
			const isAll = cells[1] === cells[0];
			const text = this.spelled(cells.slice(isAll ? 2 : 1));
			return text && (isAll ? upper(text) : title(text));
		}
		const text = cells.map((cell) => this.letters.get(cell) ?? null);
		return text.includes(null) ? null : text.join('');
	}

	/** Digits, up to the cell that is none. */
	numbered(cells) {
		let text = '';
		let at = 0;
		for (; at < cells.length; at++) {
			const mark = this.letters.get(cells[at]);
			const goesOn = (mark === ',' || mark === '.') && this.digits.has(cells[at + 1]);
			const digit = this.digits.get(cells[at]) ?? (goesOn ? mark : undefined);
			if (digit === undefined) break;
			text += digit;
		}
		const rest = cells.slice(at);
		if (rest.length === 0) return text;
		const after = this.closes.get(rest.join(' ')) ?? this.pairs.get(rest.join(' '));
		const others =
			after ?? (rest[0] === this.base.letter ? this.spelled(rest.slice(1)) : this.part(rest));
		return others === null ? null : text + others;
	}

	/** A word, or several held by a hyphen or an apostrophe. */
	inside(cells) {
		for (let at = 1; at < cells.length - 1; at++) {
			const parts = this.divided(cells, at);
			if (parts !== null) return parts;
			const mark = this.letters.get(cells[at]);
			if (mark === "'") return this.elided(cells.slice(0, at), cells.slice(at + 1));
			if (mark === '-' && !(at === 1 && this.code.prefixes.includes(cells[0]))) {
				const [before, after] = [this.part(cells.slice(0, at)), this.part(cells.slice(at + 1))];
				return before === null || after === null ? null : `${before}-${after}`;
			}
		}
		return this.plain(cells);
	}

	/** « and/or », « McDonald »: a sign or a capital within the word, where the code leaves its cell free. */
	divided(cells, at) {
		const { capital } = this.base;
		if (this.letters.has(cells[at])) return null;
		if (this.groups.get(cells[at])?.some((one) => this.isAt(one, cells, at))) return null;
		const sign = this.pairs.get(cells.slice(at, at + 2).join(' '));
		if (sign === undefined && cells[at] !== capital) return null;
		const [start, end] = [cells.slice(0, at), cells.slice(sign === undefined ? at : at + 2)];
		const before = start.length < JOINED ? this.grouped(start) : this.part(start);
		const after = end.length === 0 ? null : this.part(end);
		return before === null || after === null ? null : before + (sign ?? '') + after;
	}

	/** Both sides of an apostrophe. */
	elided(before, after) {
		const { apostrophe } = this.code;
		const end = this.spelled(after) ?? '';
		if (apostrophe.elided) {
			const word = this.words.get(before.join(' '));
			const [short, rest] = [this.shorts.get(before.join(' ')), this.part(after)];
			// « lorsqu’il »: the sign of the word has lost its last letter.
			const start = short ?? (word?.endsWith('e') ? word.slice(0, -1) : this.plain(before));
			return start === null || rest === null ? null : `${start}'${rest}`;
		}
		for (const own of apostrophe.after) {
			const [kept, last] = own.split("'");
			const sign = before.slice(0, before.length - kept.length);
			// « that’s », « couldn’t »: the sign of the word stays in front of these alone.
			if (last !== end || this.spelled(before.slice(sign.length)) !== kept) continue;
			const word = this.words.get(sign.join(' '));
			if (word !== undefined) return word + own;
		}
		const [start, rest] = [this.grouped(before), end || this.grouped(after)];
		return start === null || rest === null ? null : `${start}'${rest}`;
	}

	/** One word without any sign around it. */
	plain(cells) {
		const word = this.words.get(cells.join(' '));
		if (word !== undefined) return word;
		const first = this.ended(cells) ?? this.grouped(cells);
		return this.weigh === null
			? first
			: this.likeliest([
					first,
					this.grouped(cells),
					...this.joined(cells),
					...this.otherwise(cells)
				]);
	}

	/** The sign of a word with an ending. */
	ended(cells) {
		for (const { dots, after, text } of this.code.endings) {
			const own = dots.split(' ');
			const stem = cells.slice(0, -own.length);
			if (stem.length < JOINED || cells.slice(-own.length).join(' ') !== dots) continue;
			const word = this.words.get(stem.join(' '));
			if (word === undefined || !word.endsWith(after) || !isLetters(word)) continue;
			return word.slice(0, word.length - after.length) + text;
		}
		return null;
	}

	isAt(group, cells, at) {
		return group.cells.every((cell, i) => cell === cells[at + i]);
	}

	/** Whether a group may stand at a place, `after` being the text that follows it. */
	stands(group, cells, at, after) {
		const { left, right } = group;
		const isPrefixed = at === 1 && this.code.prefixes.includes(cells[0]);
		const isLeft =
			left === 'any' ||
			(left === 'start' ? at === 0 : left === 'after' ? at > 0 : at === 0 || isPrefixed);
		if (!isLeft) return false;
		if (right === 'any') return true;
		const isEnd = after === '' || after === this.code.plural;
		return right.split(' ').some((kind) => {
			if (kind === 'end') return isEnd;
			if (after === '') return false;
			if (kind === 'letter') return true;
			if (kind === 'vowel') return VOWELS.has(after[0]);
			return kind === 'consonant' ? !VOWELS.has(after[0]) : kind.includes(after[0]);
		});
	}

	/** The word by the first meaning each cell may have there, before `tail`; `other` is a cell read as its letter. */
	grouped(cells, other = -1, tail = '') {
		const texts = Array(cells.length + 1).fill(null);
		texts[cells.length] = tail;
		for (let at = cells.length - 1; at >= 0; at--) {
			const group =
				at === other
					? undefined
					: this.groups
							.get(cells[at])
							?.find(
								(one) =>
									this.isAt(one, cells, at) &&
									texts[at + one.cells.length] !== null &&
									this.stands(one, cells, at, texts[at + one.cells.length])
							);
			if (group) texts[at] = group.text + texts[at + group.cells.length];
			else if (texts[at + 1] !== null && this.letters.has(cells[at]))
				texts[at] = this.letters.get(cells[at]) + texts[at + 1];
		}
		return texts[0];
	}

	/** The sign of a word beside other letters. */
	joined(cells) {
		const texts = [];
		for (let at = 1; at < cells.length; at++) {
			const [before, after] = [cells.slice(0, at), cells.slice(at)];
			const sign = (part) =>
				part.length < JOINED ? null : (this.words.get(part.join(' ')) ?? this.ended(part));
			const [start, end] = [sign(before), sign(after)];
			if (end !== null) texts.push(this.grouped(before, -1, end));
			const rest = start === null ? null : this.grouped(after);
			if (rest !== null) texts.push(start + rest);
		}
		return texts;
	}

	/** The same word with one cell read as its letter. */
	otherwise(cells) {
		return cells.flatMap((cell, at) => (this.groups.has(cell) ? [this.grouped(cells, at)] : []));
	}
}

module.exports = Object.freeze({ BrailleWords, CASES, FILES });
