// tools/test/mutation/tools/build/build-word-context-words.test.js

/**
 * ==============================================================================
 * MODULE: Word Context Words Mutation Suite
 * DESCRIPTION:
 * How the builder cuts sentences into words, which words it may offer, how it
 * writes and scores them.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from './lib/word-context-world.cjs';

const { build, times } = worlds;

test('sentence starts, numbers, quotes and brackets break the context', async (t) => {
	const marks = [',', '(', ')', '«', '»', '"', '“', '”', '–', '—', '7', '2024'];
	const lines = marks.map((mark, i) => `aa${'b'.repeat(i)} ${mark} zz`);
	const stops = ['.', '!', '?', '…', ':', ';', '...'];
	lines.push(...stops.map((stop, i) => `cc${'d'.repeat(i)}${stop} yy`));
	const lexicon = lines.join(' ').match(/[a-z]+/g);
	const built = await build(t, lines, { lexicon });
	assert.deepEqual(Object.keys(built.pairs['#']), ['zz']);
	assert.ok(built.pairs['^'].yy !== undefined);
	for (const context of Object.keys(built.pairs)) {
		assert.ok(!context.startsWith('aa') && !context.startsWith('cc'), context);
	}
	// A triple never spans a break or a start.
	assert.deepEqual(built.triples, {});
});

test('elisions split, other apostrophes are kept and the text is normalized', async (t) => {
	const lines = ["L'ami qu’il voit", 'aujourdʼhui l’ café', "chez qu'un l’l’eau jusqu’"];
	const lexicon = ['l’', 'ami', 'qu’', 'il', 'voit', 'aujourd’hui', 'café', 'chez', 'un'];
	const built = await build(t, lines, { lexicon: [...lexicon, 'eau', 'jusqu'] });
	assert.deepEqual(Object.keys(built.words).sort(), [...lexicon, 'eau', 'jusqu'].sort());
	assert.deepEqual(Object.keys(built.pairs['qu’']).sort(), ['il', 'un']);
	assert.deepEqual(Object.keys(built.pairs['l’']).sort(), ['ami', 'café', 'eau', 'l’']);
});

test('a language with a ligature reads both spellings as one word', async (t) => {
	const lines = ['ma soeur 3', 'ta sœur'];
	const setup = {
		lexicon: ['ma', 'ta', 'sœur', 'soeur'],
		constants: { language: { ligature: true }, held_out: { one_in: 1 } }
	};
	const aside = await build(t, lines, setup);
	assert.deepEqual(aside.heldOut.split('\n').filter(Boolean).sort(), ['ma sœur 3', 'ta sœur']);
	const learned = await build(t, lines, { ...setup, constants: { language: { ligature: true } } });
	assert.deepEqual(Object.keys(learned.words).sort(), ['ma', 'sœur', 'ta']);
	const plain = await build(t, lines, { ...setup, constants: { held_out: { one_in: 1 } } });
	assert.deepEqual(plain.heldOut.split('\n').filter(Boolean).sort(), ['ma soeur 3', 'ta sœur']);
});

test('a word mostly written with a capital keeps it, sentence starts aside', async (t) => {
	const lines = [
		// Seven capitals in ten inside a sentence: exactly the share.
		...times(7, 'a Rome'),
		...times(3, 'a rome'),
		...times(6, 'a Lyon'),
		...times(4, 'a lyon'),
		// The most frequent spelling, not the first nor the first in the alphabet.
		'b PARIS',
		...times(2, 'b Paris'),
		// Equal counts: the first in the alphabet.
		'c NICE',
		'c Nice',
		'Metz',
		'Metz alors'
	];
	const lexicon = ['a', 'b', 'c', 'rome', 'lyon', 'paris', 'nice', 'metz', 'alors'];
	const built = await build(t, lines, { lexicon });
	assert.deepEqual(
		Object.keys(built.words).sort(),
		['a', 'b', 'c', 'Rome', 'lyon', 'Paris', 'NICE', 'metz', 'alors'].sort()
	);
});

test('no sentence, first name or never suggested word is ever offered', async (t) => {
	const lines = times(3, 'Tom voit le gros chien');
	const built = await build(t, lines, {
		lexicon: ['tom', 'voit', 'le', 'gros', 'chien'],
		never: ['gros'],
		constants: { language: { stock_names: ['tom'] } }
	});
	assert.deepEqual(Object.keys(built.words).sort(), ['chien', 'le', 'voit']);
	assert.ok(!built.context.includes('Tom'));
	assert.ok(!built.context.includes('gros'));
	assert.ok(!built.context.includes('voit le'));
	// A refused word takes its contexts with it.
	assert.deepEqual(
		Object.keys(built.pairs).sort(),
		['le', 'voit', '^'].filter((c) => c !== 'le' && c !== '^')
	);
});

test('a word of no dictionary needs a capital or an elision, and more occurrences', async (t) => {
	const lines = [
		...times(3, 'a Zorg'),
		...times(2, 'a Blip'),
		...times(3, 'a plop'),
		...times(3, 'a l’zug'),
		...times(2, 'a l’pim'),
		...times(3, 'a Ωmega'),
		'a rare',
		...times(2, 'a paire')
	];
	const setup = {
		lexicon: ['a', 'ωmega', 'rare', 'paire'],
		constants: { vocabulary: { min_count: 2 }, language: { elisions: [] } }
	};
	const built = await build(t, lines, setup);
	assert.deepEqual(Object.keys(built.words).sort(), ['Zorg', 'a', 'l’zug', 'paire']);
});

test('an unlisted word that is a listed one without accents is left out on request', async (t) => {
	const lines = [...times(3, 'a Ecole'), ...times(3, 'a Zorg'), ...times(3, 'a l’zug')];
	const setup = (refuse) => ({
		lexicon: ['a', 'école'],
		constants: { language: { elisions: [], vocabulary: { refuse_bare: refuse } } }
	});
	const strict = await build(t, lines, setup(true));
	assert.deepEqual(Object.keys(strict.words).sort(), ['Zorg', 'a', 'l’zug']);
	const lax = await build(t, lines, setup(false));
	assert.deepEqual(Object.keys(lax.words).sort(), ['Ecole', 'Zorg', 'a', 'l’zug']);
});

test('a score is the zipf10 of the word, blended with the dictionary and the messages', async (t) => {
	// Four words: one occurrence in four each, then ten per million in the dictionary.
	const lines = ['aa bb cc dd'];
	const built = await build(t, lines, {
		lexicon: ['aa', 'bb', 'cc', 'dd'],
		frequent: { 80: ['bb'], 40: ['cc'] },
		// Coverage 0.8: « cc » takes 0.4 of all the words typed, « dd » 0.4.
		messages: { cc: 1, dd: 1 }
	});
	// aa: 0.25 → 84. bb: (0.25 + 0.1) / 2 → 82. cc: halfway from 0.125 to 0.4 → 84. dd: from 0.25 to
	// 0.4 → 85.
	assert.deepEqual(built.words, { dd: 85, cc: 84, aa: 84, bb: 82 });
	assert.deepEqual(built.order, ['dd', 'aa', 'cc', 'bb']);
});

test('the most frequent words are kept, the alphabet breaking ties', async (t) => {
	const lines = ['zz zz zz yy xx ww', 'xx ww'];
	const setup = {
		lexicon: ['zz', 'yy', 'xx', 'ww'],
		// « yy » scores far above the others but is seen less.
		frequent: { 70: ['yy'] },
		constants: { vocabulary: { max_words: 2 } }
	};
	const built = await build(t, lines, setup);
	assert.deepEqual(built.order, ['zz', 'ww']);
});

test('words of equal score share a group, in alphabetical order', async (t) => {
	const built = await build(t, ['cc bb aa aa', 'dd'], { lexicon: ['aa', 'bb', 'cc', 'dd'] });
	assert.ok(built.context.includes('@words\n86:aa\n83:bb cc dd\n@pairs\n'), built.context);
});

test('a word is named by its place in base 36', async (t) => {
	const words = Array.from({ length: 40 }, (_, i) => `w${'a'.repeat(i + 1)}`);
	const built = await build(t, [words.join(' ')], { lexicon: words });
	const row = built.context.split('\n').find((line) => line.startsWith(`${words[38]}\t`));
	assert.equal(row, `${words[38]}\t87:13`);
});

test('equal counts at the limit are settled by the alphabet, whichever came first', async (t) => {
	for (const line of ['aa bb', 'bb aa']) {
		const built = await build(t, [line], {
			lexicon: ['aa', 'bb'],
			constants: { vocabulary: { max_words: 1 } }
		});
		assert.deepEqual(built.order, ['aa'], line);
	}
});

test('words of one score are in alphabetical order even when one is seen more', async (t) => {
	const lines = [`${'zz '.repeat(101)}${'aa '.repeat(100)}`];
	const built = await build(t, lines, { lexicon: ['aa', 'zz'] });
	assert.deepEqual(built.words, { aa: 87, zz: 87 });
	assert.deepEqual(built.order, ['aa', 'zz']);
});
