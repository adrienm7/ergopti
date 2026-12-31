// tools/test/test-word-grammar.cjs

/**
 * ==============================================================================
 * MODULE: Words In Context, Their Grammar
 * DESCRIPTION:
 * Learns the grammar of an invented language small enough to be read, and checks
 * what word-grammar.cjs hands to the engines: one class for each word, tables of
 * the right size, and scores that prefer the plural after « les » even for a noun
 * never seen there. That is what pairs of words cannot say.
 *
 * USAGE: npm run test:word-grammar
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { grammarSections } = require('../lib/word-grammar.cjs');
const { BREAK, START } = require('../lib/word-context-inputs.cjs');

const RULES = Object.freeze({
	classes: 12,
	alone: 4,
	landmarks: 8,
	dimensions: 32,
	ending_weight: 0.72,
	rare: 200,
	rounds: 8,
	rivals: 6,
	ending_letters: 3,
	longest: 12,
	passes: 3,
	rate: 0.15,
	alone_share: 0.3,
	reading: 1.5,
	least: 1
});
const POSITIONS = 4;
const BEFORE = 2;
const FIRST_CLASS = 4;
const NOUNS = ['chat', 'mur', 'livre', 'bras', 'pont', 'four', 'vase', 'banc', 'coq', 'drap'];
/** Its plural only ever stands after « des »: the pair « les ponts » is never seen. */
const UNSEEN = 'pont';

/** Sentences where « le » and « un » lead to a noun, « les » and « des » to its plural. */
function sentences() {
	const found = [];
	for (let i = 0; i < 4000; i++) {
		const noun = NOUNS[i % NOUNS.length];
		const many = Math.floor(i / NOUNS.length) % 2 === 1;
		const often = Math.floor(i / 2 / NOUNS.length) % 2 === 1;
		const article = many ? (often && noun !== UNSEEN ? 'les' : 'des') : often ? 'le' : 'un';
		found.push({ tokens: [START, article, many ? `${noun}s` : noun], weight: i % 3 ? 1 : 2 });
	}
	return found;
}

const bytes = (lines) =>
	[...lines.join('').matchAll(/../g)].map(([pair]) => Number.parseInt(pair, 16));
const signed = (value) => (value > 127 ? value - 256 : value);

const predicted = ['le', 'les', 'un', 'des', ...NOUNS, ...NOUNS.map((noun) => `${noun}s`)].map(
	(word) => ({ word, score: 50 })
);
// A word the texts never use, and one both lists have.
const frequent = new Map([
	['pontons', 30],
	['chat', 50]
]);
const lines = grammarSections(sentences(), predicted, frequent, RULES);
const cut = lines.indexOf('@grammar');
assert.equal(lines[0], '@classes');
const classes = bytes(lines.slice(1, cut));
const table = bytes(lines.slice(cut + 1)).map(signed);

assert.equal(classes.length, predicted.length + 1, 'one class for each word, a shared one once');
assert.ok(
	classes.every((own) => own >= FIRST_CLASS && own < RULES.classes),
	'the first classes are those of the marks'
);
assert.equal(new Set(classes.slice(0, RULES.alone)).size, RULES.alone, 'the tools stand alone');
assert.equal(table.length, POSITIONS * RULES.classes ** 2);
assert.equal(lines.length - cut - 1, POSITIONS * RULES.classes, 'one line for each class around');

const classOf = (word) => classes[predicted.findIndex((entry) => entry.word === word)];
const says = (around, word) =>
	table[(BEFORE * RULES.classes + classOf(around)) * RULES.classes + classOf(word)];
for (const noun of NOUNS) {
	assert.ok(says('les', `${noun}s`) > says('les', noun), `« les ${noun}s »`);
	assert.ok(says('le', noun) > says('le', `${noun}s`), `« le ${noun} »`);
}

assert.deepEqual(grammarSections(sentences(), predicted, frequent, RULES), lines, 'same bytes');

// The texts write « cœur » and the dictionary « coeur »: the engine reads one class for both.
{
	const texts = sentences().map(({ tokens, weight }) => ({
		tokens: tokens.map((token) => (token === 'chat' ? 'cœur' : token)),
		weight
	}));
	const joined = [...predicted, { word: 'cœur', score: 50 }];
	const spelled = new Map([
		['pontons', 30],
		['coeur', 30]
	]);
	const all = grammarSections(texts, joined, spelled, RULES);
	const [heart, unseen, bare] = bytes(all.slice(1, all.indexOf('@grammar'))).slice(-3);
	assert.equal(bare, heart);
	assert.notEqual(unseen, heart, 'a word no text has is in a class of its own kind');
	// Without a « pœsie », « poesie » keeps the class it has as the word it is.
	const last = (word) =>
		bytes(
			grammarSections(texts, joined, new Map([...spelled, [word, 30]]), RULES).slice(
				1,
				all.indexOf('@grammar')
			)
		).at(-1);
	assert.ok(last('poesie') >= FIRST_CLASS);
	assert.equal(last('poesie'), last('pavise'));
}

// What stands before a number or a quote says nothing of the word after it.
const parted = sentences().map(({ tokens: [start, article, noun], weight }) => ({
	tokens: [start, article, BREAK, noun],
	weight
}));
const silent = grammarSections(parted, predicted, frequent, RULES);
const apart = bytes(silent.slice(silent.indexOf('@grammar') + 1)).map(signed);
const own = bytes(silent.slice(1, silent.indexOf('@grammar')));
for (const [place, { word }] of predicted.entries()) {
	if (place >= RULES.alone) break;
	const row = (1 * RULES.classes + own[place]) * RULES.classes;
	assert.ok(
		apart.slice(row, row + RULES.classes).every((score) => score === 0),
		`« ${word} » is not read across a break`
	);
}
console.log('word grammar: classes, tables and what they prefer are right.');
