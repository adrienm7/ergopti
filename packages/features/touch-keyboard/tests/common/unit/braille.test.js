// packages/features/touch-keyboard/tests/common/unit/braille.test.js

/**
 * ==============================================================================
 * MODULE: Codes Of Braille
 * DESCRIPTION:
 * Holds the codes of braille: their cells are written as such, the words the manuals
 * give are read, and nearly every word of a dictionary comes back once written in
 * contracted braille.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const test = require('node:test');
const { createRequire } = require('node:module');
const repoPaths = createRequire(path.join(process.cwd(), 'package.json'))('#paths');

const tool = (name) => require(repoPaths.abs('tools.codegen', 'touch-keyboard', name));
const { BrailleWords, CASES, FILES } = tool('braille-words.cjs');
const { mixed, weigh } = tool('braille-mixed.cjs');
const { codeOf, measure } = tool('measure-braille.cjs');

const LANGUAGES = ['fr', 'en'];
const CELLS = /^(?=\d)1?2?3?4?5?6?(?: (?=\d)1?2?3?4?5?6?)*$/;
/** Tenths of the logarithm of a frequency: the words of every day. */
const USUAL = 40;

test('every cell has its dots in order, and no two meanings for the same cells', () => {
	for (const id of Object.keys(FILES)) {
		const code = codeOf(id);
		for (const list of [
			code.letters,
			code.digits,
			code.pairs,
			code.opens,
			code.words,
			code.closes
		]) {
			for (const { dots } of list ?? []) assert.match(dots, CELLS, id);
			assert.equal(new Set(list?.map(({ dots }) => dots)).size, list?.length ?? 0, id);
		}
		for (const { dots } of [...(code.groups ?? []), ...(code.endings ?? [])])
			assert.match(dots, CELLS, id);
	}
});

test('the groups stand where the reader knows how to look', () => {
	for (const language of LANGUAGES)
		for (const { text, left, right } of codeOf(`${language}_contracted`).groups) {
			assert.ok(['any', 'start', 'after', 'prefix'].includes(left), text);
			for (const kind of right.split(' '))
				assert.match(kind, /^(?:any|end|letter|vowel|consonant|mbp)$/, text);
		}
});

test('the English letters are those of the alphabet of Braille', () => {
	const of = (id) => new Map(codeOf(id).letters.map(({ text, dots }) => [text, dots]));
	const [french, english] = LANGUAGES.map(of);
	for (const letter of 'abcdefghijklmnopqrstuvwxyz')
		assert.equal(english.get(letter), french.get(letter), letter);
});

test('the words of the manuals are read', () => {
	for (const [id, { likely, cells }] of Object.entries(CASES)) {
		const words = new Map(Object.entries(likely));
		const reader = new BrailleWords(
			codeOf(id.split('_')[0]),
			codeOf(id),
			(word) => words.get(word) ?? 0
		);
		for (const [dots, text] of cells) assert.equal(reader.read(dots.split(' ')), text, dots);
	}
});

test('cells that mean nothing have no reading, however many they are', () => {
	const signs = [
		['fr', '45', '2356', '2356'],
		['en', '456', '236', '356']
	];
	for (const [language, nothing, opens, closes] of signs) {
		const reader = new BrailleWords(codeOf(language), codeOf(`${language}_contracted`));
		const many = (dots) => Array(40).fill(dots);
		assert.equal(reader.read([...many(opens), nothing, ...many(closes)]), null, language);
	}
});

test('the mixed cells are the same at each build, and meet both a reading and none', () => {
	for (const [id, { cells }] of Object.entries(CASES)) {
		const [base, more] = [codeOf(id.split('_')[0]), codeOf(id)];
		const rows = mixed(base, more, cells);
		assert.deepEqual(mixed(base, more, cells), rows, id);
		assert.equal(new Set(rows).size, rows.length, id);
		const [known, unknown] = [weigh, null].map((how) => new BrailleWords(base, more, how));
		const read = rows.map((dots) => [known, unknown].map((one) => one.read(dots.split(' '))));
		assert.ok(read.filter(([text]) => text !== null).length > rows.length / 4, id);
		assert.ok(read.filter(([text]) => text === null).length > rows.length / 20, id);
		assert.ok(
			read.some(([text, plain]) => text !== plain),
			`${id}: no word decides`
		);
	}
	assert.equal(weigh('ab'), 3);
});

test('the words of every day come back from contracted braille', () => {
	for (const language of LANGUAGES) {
		const { words, used, cells } = measure(language, USUAL);
		assert.ok(words > 1000, language);
		assert.ok(used > 0.995, `${language}: ${used}`);
		assert.ok(cells < 0.75, `${language}: ${cells}`);
	}
});
