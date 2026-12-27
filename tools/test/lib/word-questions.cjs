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

/**
 * Asks everything about one position of a sentence, a mistake put in its word or not.
 * @param {object} what The draw, how to ask, where a finger falls, the languages offered and the sentence.
 * @param {(before: string, word: string) => void} learn Has the engines learn a word, now and then.
 */
function drawQuestions({ draw, ask, touch, languages, sentence }, learn) {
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
	const next = /\p{L}[\p{L}'’]*/u.exec(sentence.slice(word.length))?.[0];
	if (next) ask('correct', languages, typed, { next: next.toLowerCase() });
	ask('alternatives', languages, typed, { count: ALTERNATIVES });
	if (last?.length > 1) {
		const cut = typed.length - 1 - draw(last.length - 1);
		const apart = `${typed.slice(0, cut)} ${typed.slice(cut)}`;
		ask('join', languages, apart, { next: next?.toLowerCase() });
	}
	if (last && draw(4) === 0) learn(typed.slice(0, -last.length), last);
}

/**
 * Questions nobody recorded an answer for, drawn from the held-out texts: both engines must answer
 * alike far beyond the recorded cases, with words learned on the way.
 * @param {object} from What to draw from.
 * @param {object[]} from.sources The languages, as context_sources.json has them.
 * @param {Record<string, [string, number, number, number, number][]>} from.keyboards The recorded keyboards.
 * @param {(held: object) => string} from.readHeld Reads a held-out text.
 * @returns {{line: string, where: string}[]} The lines, as ReplayContextCases reads them.
 */
function drawnLines({ sources, keyboards, readHeld }) {
	const random = seeded(DRAW_SEED);
	const draw = (below) => Math.floor(random() * below);
	const [[keyboard, keys]] = Object.entries(keyboards);
	const places = new Map(keys.map(([letter, ...place]) => [letter, place]));
	/** Where the finger fell for each letter of a word, or nothing when the keyboard lacks one of them. */
	const touch = (word) => {
		if ([...word].some((letter) => !places.has(letter))) return '';
		const fell = (start, size) => (start + size / 2 + (random() - 0.5) * 2 * SPREAD).toFixed(3);
		return [...word]
			.map((letter) => places.get(letter))
			.map(([left, top, width, height]) => `${fell(left, width)},${fell(top, height)}`)
			.join(',');
	};
	const all = sources.map(({ language }) => language);
	const out = [{ line: 'forget-all', where: 'drawn' }];
	const ask = (kind, languages, before, { touches = '', count = '', next = '' } = {}) => {
		const fields = [kind, languages.join(','), all.join(','), keyboard, STRENGTHS[draw(3)], before];
		out.push({
			line: [...fields, touches, count, next].join('\t'),
			where: `drawn ${kind} « ${before} » ${next} ${touches}`
		});
	};
	for (const source of sources) {
		const others = all.filter((language) => language !== source.language);
		const texts = [
			[source.held_out, [source.language]],
			...(source.spoken ? [[source.spoken, [source.language, ...others]]] : [])
		];
		for (const [held, languages] of texts) {
			const sentences = readHeld(held)
				.split('\n')
				.filter((line) => line && !line.startsWith('#'));
			for (let i = 0; i < DRAWN; i++) {
				const sentence = sentences[draw(sentences.length)].replaceAll('\t', ' ');
				drawQuestions({ draw, ask, touch, languages, sentence }, (before, word) =>
					out.push({ line: ['learn', source.language, before, word].join('\t'), where: 'drawn' })
				);
			}
		}
	}
	return [...out, { line: 'words', where: 'drawn words learned' }];
}

module.exports = { drawnLines };
