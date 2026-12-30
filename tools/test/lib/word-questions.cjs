// tools/test/lib/word-questions.cjs

/**
 * ==============================================================================
 * MODULE: Drawn Questions About Words
 * DESCRIPTION:
 * Draws questions for the word engines from the held-out texts, always the same
 * ones: test-word-context.cjs asks them to the Java and the Swift engines, which
 * must answer alike far beyond the recorded cases.
 * ==============================================================================
 */

'use strict';

const { seeded } = require('../../lib/seeded-random.cjs');
const { coarseText } = require('./word-cases.cjs');

/** How many positions of each held-out text are asked about, and how the draw starts: always the same questions. */
const DRAWN = 600;
const DRAW_SEED = 7;
/** How many other words a drawn question asks for. */
const ALTERNATIVES = 6;
const STRENGTHS = ['quiet', 'normal', 'eager'];
const LETTERS = 'abcdefghijklmnopqrstuvwxyz';
/** What may follow a word besides another one: the end of the sentence, or a mark (Context.java). */
const MARKS = ['^', '#'];
/** How far from the middle of its key a drawn finger falls, in key widths. */
const SPREAD = 0.8;
/** The mistakes put in a drawn word, the last one being none. */
const MISTAKES = [
	(text, at, letter) => text.slice(0, at) + letter + text.slice(at + 1),
	(text, at) => text.slice(0, at) + text.slice(at + 1),
	(text) => text.normalize('NFD').replace(/\p{M}/gu, ''),
	(text) => text.replace(/ (?=\S+$)/, ''),
	(text) => text
];

/** How many words with two mistakes are asked about in each language, and the least letters they have. */
const DRAWN_FAR = 1000;
const FAR_LETTERS = 5;
/** The two mistakes put in a word: a letter near the one meant, left out, twice, swapped with the next, too many. */
const SLIPS = [
	(text, at, near) => text.slice(0, at) + near + text.slice(at + 1),
	(text, at) => text.slice(0, at) + text.slice(at + 1),
	(text, at) => text.slice(0, at + 1) + text.slice(at),
	(text, at) => text.slice(0, at) + (text[at + 1] ?? '') + text[at] + text.slice(at + 2),
	(text, at, near) => text.slice(0, at) + near + text.slice(at)
];

/**
 * Asks about words with two mistakes, which the engines look for each in its own way (Distant.java, distant.lua).
 * @param {object} what The draw, how to ask, the sentences of the language, its name and the letters near each one.
 */
function askFar({ draw, ask, sentences, language, beside }) {
	const slipped = (text) => {
		const at = draw(text.length);
		const near = beside(text[at]);
		return SLIPS[draw(SLIPS.length)](text, at, near[draw(near.length)]);
	};
	for (let i = 0; i < DRAWN_FAR; i++) {
		const sentence = sentences[draw(sentences.length)].replaceAll('\t', ' ');
		const words = [...sentence.matchAll(/(?<![\p{L}'’])\p{L}+(?![\p{L}'’])/gu)].filter(
			([word]) => word.length >= FAR_LETTERS
		);
		if (!words.length) continue;
		const { 0: word, index } = words[draw(words.length)];
		const next = /^ (\p{L}+)/u.exec(sentence.slice(index + word.length))?.[1].toLowerCase();
		const typed = sentence.slice(0, index) + slipped(slipped(word));
		ask('correct', [language], typed, draw(2) ? { next } : {});
	}
}

/** The lines of a text but its comments. */
const linesOf = (text) => text.split('\n').filter((line) => line && !line.startsWith('#'));

/** How many positions of each held-out text are asked which language they are in. */
const DRAWN_LANGUAGES = 200;

/**
 * Asks about the coarse words of every language once they are held back, a mistake put in each or not, in their
 * language and among all of them.
 * @param {object} what The draw, how to ask, all the languages and the coarse words of each.
 */
function askCoarse({ draw, ask, all, coarse }) {
	for (const [language, words] of coarse) {
		for (const word of words) {
			const slip = MISTAKES[draw(MISTAKES.length)];
			const typed = slip(word, draw(word.length), LETTERS[draw(LETTERS.length)]);
			for (const languages of [[language], all]) {
				ask('correct', languages, typed, { next: MARKS[draw(MARKS.length)] });
				ask('suggest', languages, typed);
				ask('alternatives', languages, typed, { count: ALTERNATIVES });
			}
		}
	}
}

/**
 * Asks, once every word is learned, about two mistakes in a word, the language of the text and the coarse words.
 * @param {object} what The draw, how to ask and to tell a line, all the languages, the letters near each one, the coarse
 *     words of each language, how to read the sentences of a held-out text, and the languages as their file has them.
 */
function askBeyond({ draw, ask, tell, all, beside, coarse, sentencesOf, sources }) {
	const texts = sources.map((source) => [source.language, sentencesOf(source.held_out)]);
	for (const [language, sentences] of texts) askFar({ draw, ask, sentences, language, beside });
	for (const [, sentences] of texts) {
		for (let i = 0; i < DRAWN_LANGUAGES; i++) {
			const sentence = sentences[draw(sentences.length)].replaceAll('\t', ' ');
			ask('language-of', all, sentence.slice(0, draw(sentence.length)));
		}
	}
	tell(['coarse', coarseText(Object.fromEntries(coarse))].join('\t'), 'drawn coarse words');
	askCoarse({ draw, ask, all, coarse });
}

/**
 * What tells the letters whose keys touch the one of a letter.
 * @param {[string, number, number, number, number][]} keys The keys of a keyboard.
 * @returns {(letter: string) => string[]} This letter alone when it has no key.
 */
function lettersBeside(keys) {
	const letters = keys.filter(([letter]) => letter !== ' ');
	return (letter) => {
		const own = letters.find(([other]) => other === letter.toLowerCase());
		if (!own) return [letter];
		return letters
			.filter(([, x, y]) => Math.abs(x - own[1]) <= 1 && Math.abs(y - own[2]) <= 1)
			.map(([other]) => other);
	};
}

/**
 * Asks about a word where a touch wrote nothing.
 * @param {object} what How to ask, which touches to draw, the languages offered, the word and the next one.
 */
function askUnwritten({ ask, touches, languages, word, next }) {
	for (const missing of touches) {
		const lost = missing(word);
		if (lost) ask('correct', languages, lost.text, { next, strays: lost.strays });
	}
}

/**
 * Asks everything about one position of a sentence, a mistake put in its word or not.
 * @param {object} what The draw, how to ask, where a finger falls, which sign it hits, which letters stand just above the space bar,
 *     which touch wrote nothing, the languages offered and the sentence.
 * @param {(before: string, word: string) => void} learn Has the engines learn a word, now and then.
 */
function drawQuestions(
	{ draw, ask, touch, signed, strayed, joinedBy, low, languages, sentence },
	learn
) {
	const start = sentence.slice(0, 1 + draw(sentence.length));
	ask('suggest', languages, start);
	ask('next-letters', languages, start);
	const word = start + /^[\p{L}'’]*/u.exec(sentence.slice(start.length))[0];
	const at = word.length - 1 - draw(Math.min(4, word.length));
	const typed = MISTAKES[draw(MISTAKES.length)](word, at, LETTERS[draw(LETTERS.length)]);
	ask('correct', languages, typed);
	const last = /\p{L}+$/u.exec(typed)?.[0];
	// After an apostrophe, the word may begin before it.
	const whole = /(?<![\p{L}'’])\p{L}+$/u.exec(typed)?.[0];
	if (whole) ask('correct', languages, typed, { touches: touch(whole.toLowerCase()) });
	ask('correct', languages, typed, { next: MARKS[draw(MARKS.length)] });
	const [next, beyond] = (sentence.slice(word.length).match(/\p{L}[\p{L}'’]*/gu) ?? []).map(
		(after) => after.toLowerCase()
	);
	if (next) ask('correct', languages, typed, { next });
	if (next) ask('correct', languages, typed, { next, beyond: beyond ?? MARKS[draw(MARKS.length)] });
	askUnwritten({ ask, touches: [strayed, joinedBy], languages, word, next });
	// « tu mange », « un chiens »: the word before says which ending is right.
	if (last && next)
		ask('correct', languages, word.endsWith('s') ? word.slice(0, -1) : `${word}s`, { next });
	const missed = signed(word, draw);
	if (missed)
		ask('mend', languages, missed.text, { next: draw(2) ? next : '', keyboard: missed.keyboard });
	ask('alternatives', languages, typed, { count: ALTERNATIVES });
	if (last?.length > 1) {
		const cut = typed.length - 1 - draw(last.length - 1);
		const apart = `${typed.slice(0, cut)} ${typed.slice(cut)}`;
		ask('join', languages, apart, { next });
	}
	const hits = [...word].flatMap((letter, i) =>
		i > start.length - 1 && low.has(letter) ? [i] : []
	);
	if (hits.length) {
		const hit = hits[draw(hits.length)];
		ask('join', languages, `${word.slice(0, hit)} ${word.slice(hit + 1)}`, { next });
	}
	if (last && draw(4) === 0) learn(typed.slice(0, -last.length), last);
}

/**
 * What a finger writes when it misses a letter for the key of a sign beside it.
 * @param {Record<string, [string, number, number, number, number, string?][]>} keyboards The recorded keyboards.
 * @returns {(text: string, draw: (below: number) => number) => {text: string, keyboard: string} | null} Puts such a
 *     sign in the last word of a text, for a keyboard that has one; null when no letter of the word has such a neighbor.
 */
function signsOf(keyboards) {
	const beside = Object.entries(keyboards).flatMap(([keyboard, keys]) => {
		const signs = keys.filter(([sign]) => !/[\p{L} ]/u.test(sign));
		return signs.length
			? [{ keyboard, letters: keys.filter(([letter]) => /\p{L}/u.test(letter)), signs }]
			: [];
	});
	const isNear = ([, x, y], [, left, top]) => Math.abs(x - left) <= 1 && Math.abs(y - top) <= 1;
	return (text, draw) => {
		const { keyboard, letters, signs } = beside[draw(beside.length)];
		const from = text.length - /\p{L}*$/u.exec(text)[0].length;
		const hits = [...text.slice(from).toLowerCase()].flatMap((letter, i) => {
			const key = letters.find(([own]) => own === letter);
			return key
				? signs.filter((sign) => isNear(key, sign)).map((sign) => ({ at: from + i, sign }))
				: [];
		});
		if (!hits.length) return null;
		const { at, sign } = hits[draw(hits.length)];
		const written = sign[5] && draw(2) ? sign[5] : sign[0];
		return { keyboard, text: text.slice(0, at) + written + text.slice(at + 1) };
	};
}

/**
 * What two words become when their space fell at one of the ends of the space bar, or right under it.
 * @param {[number, number, number, number]} place The left, the top, the width and the height of the space bar.
 * @param {() => number} random The draw, between 0 and 1.
 * @param {(start: number, size: number) => string} fell Where a finger falls on a key, along one of its sides.
 * @returns {(text: string) => {text: string, strays: string} | null} Null when the text ends with no two words.
 */
function spacesOf([left, top, width, height], random, fell) {
	return (text) => {
		const both = /(?<![\p{L}'’])(\p{L}{2,}) (\p{L}{2,})$/u.exec(text);
		if (!both) return null;
		const x = left + Math.floor(random() * 2) * width + (random() - 0.5) * SPREAD;
		const strays = [both[1].length, x.toFixed(3), fell(top, height), ''].join(',');
		return { text: text.slice(0, both.index) + both[1] + both[2], strays };
	};
}

/**
 * A word that lacks a letter whose key was missed, or that Backspace took the one before away with it.
 * @param {Map<string, [number, number, number, number]>} places Where each letter is.
 * @param {(below: number) => number} draw The draw.
 * @param {(start: number, size: number) => string} fell Where a finger falls on a key, along one of its sides.
 * @returns {(text: string) => {text: string, strays: string} | null} Null when the last word is short or has no such key.
 */
function strayedOf(places, draw, fell) {
	return (text) => {
		const own = /(?<![\p{L}'’])\p{L}{3,}$/u.exec(text)?.[0];
		if (!own) return null;
		const at = 1 + draw(own.length - 1);
		const place = places.get(own[at].toLowerCase());
		if (!place) return null;
		const [left, top, width, height] = place;
		const erased = draw(2);
		const kept = text.length - own.length + at - erased;
		return {
			text: text.slice(0, kept) + text.slice(kept + erased + 1),
			strays: [at - erased, fell(left, width), fell(top, height), erased ? own[at - 1] : ''].join(
				','
			)
		};
	};
}

/**
 * What asks a question: it draws its strength and adds its line, as ReplayContextCases reads it, to the others.
 * @param {object} to Where and how.
 * @param {{line: string, where: string}[]} to.out The lines.
 * @param {string[]} to.all The languages the engine knows.
 * @param {string} to.keyboard The keyboard a question names when it names none.
 * @param {(below: number) => number} to.draw The draw.
 * @returns {(kind: string, languages: string[], before: string, how?: object) => void} The asker.
 */
function asking({ out, all, keyboard, draw }) {
	return (kind, languages, before, how = {}) => {
		const {
			touches = '',
			count = '',
			next = '',
			beyond = '',
			strays = '',
			keyboard: keys = keyboard
		} = how;
		const fields = [kind, languages.join(','), all.join(','), keys, STRENGTHS[draw(3)], before];
		out.push({
			line: [...fields, touches, count, next, beyond, strays].join('\t'),
			where: `drawn ${kind} « ${before} » ${next} ${beyond} ${touches} ${strays}`
		});
	};
}

/**
 * Questions nobody recorded an answer for, drawn from the held-out texts: both engines must answer
 * alike far beyond the recorded cases, with words learned on the way.
 * @param {object} from What to draw from.
 * @param {object[]} from.sources The languages, as context_sources.json has them.
 * @param {Record<string, [string, number, number, number, number][]>} from.keyboards The recorded keyboards.
 * @param {(held: object) => string} from.readHeld Reads a held-out text.
 * @param {(source: object) => string} from.readCoarse Reads the coarse words of a language.
 * @returns {{line: string, where: string}[]} The lines, as ReplayContextCases reads them.
 */
function drawnLines({ sources, keyboards, readHeld, readCoarse }) {
	const random = seeded(DRAW_SEED);
	const draw = (below) => Math.floor(random() * below);
	const [[keyboard, keys]] = Object.entries(keyboards);
	const places = new Map(keys.map(([letter, ...place]) => [letter, place]));
	/** Where a finger falls on a key, along one of its sides. */
	const fell = (start, size) => (start + size / 2 + (random() - 0.5) * 2 * SPREAD).toFixed(3);
	/** Where the finger fell for each letter of a word, or nothing when the keyboard lacks one of them. */
	const touch = (word) => {
		if ([...word].some((letter) => !places.has(letter))) return '';
		return [...word]
			.map((letter) => places.get(letter))
			.map(([left, top, width, height]) => `${fell(left, width)},${fell(top, height)}`)
			.join(',');
	};
	const signed = signsOf(keyboards);
	const strayed = strayedOf(places, draw, fell);
	const [left, top, width] = places.get(' ');
	const joinedBy = spacesOf(places.get(' '), random, fell);
	/** The letters a finger may miss for the space bar. */
	const low = new Set(
		keys
			.filter(([, x, y]) => y === top - 1 && x >= left && x < left + width)
			.map(([letter]) => letter)
	);
	const beside = lettersBeside(keys);
	const sentencesOf = (held) => linesOf(readHeld(held));
	const all = sources.map(({ language }) => language);
	const out = [{ line: 'forget-all', where: 'drawn' }];
	const ask = asking({ out, all, keyboard, draw });
	for (const source of sources) {
		const others = all.filter((language) => language !== source.language);
		const texts = [
			[source.held_out, [source.language]],
			...(source.spoken ? [[source.spoken, [source.language, ...others]]] : [])
		];
		for (const [held, languages] of texts) {
			const sentences = sentencesOf(held);
			for (let i = 0; i < DRAWN; i++) {
				const sentence = sentences[draw(sentences.length)].replaceAll('\t', ' ');
				drawQuestions(
					{ draw, ask, touch, signed, strayed, joinedBy, low, languages, sentence },
					(before, word) =>
						out.push({ line: ['learn', source.language, before, word].join('\t'), where: 'drawn' })
				);
			}
		}
	}
	out.push({ line: 'words', where: 'drawn words learned' });
	const tell = (line, where) => out.push({ line, where });
	const coarse = sources.map((source) => [source.language, linesOf(readCoarse(source))]);
	askBeyond({ draw, ask, tell, all, beside, coarse, sentencesOf, sources });
	return out;
}

/** How the questions of the speed measure are drawn: always the same ones, apart from those of the tests. */
const FAR_SEED = 11;

/**
 * Only the words with two mistakes of every language, in a draw of their own: those word-two-mistakes.cjs times.
 * @param {object} from Where they come from.
 * @param {object[]} from.sources The languages, as context_sources.json has them.
 * @param {Record<string, [string, number, number, number, number][]>} from.keyboards The recorded keyboards.
 * @param {(held: object) => string} from.readHeld Reads a held-out text.
 * @returns {{line: string, where: string, language: string}[]} The lines, each with the language asked.
 */
function farQuestions({ sources, keyboards, readHeld }) {
	const random = seeded(FAR_SEED);
	const draw = (below) => Math.floor(random() * below);
	const [[keyboard, keys]] = Object.entries(keyboards);
	const beside = lettersBeside(keys);
	const all = sources.map(({ language }) => language);
	const out = [];
	for (const { language, held_out: held } of sources) {
		const from = out.length;
		const sentences = linesOf(readHeld(held));
		askFar({ draw, ask: asking({ out, all, keyboard, draw }), sentences, language, beside });
		for (let i = from; i < out.length; i++) out[i].language = language;
	}
	return out;
}

module.exports = { drawnLines, farQuestions };
