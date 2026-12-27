// tools/test/mutation/tools/build/build-word-context-contexts.test.js

/**
 * ==============================================================================
 * MODULE: Word Context Followers Mutation Suite
 * DESCRIPTION:
 * Which contexts and followers are kept, and which sentences are learned, how
 * much each counts and which are kept aside.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from './lib/word-context-world.cjs';

const { build, times, world } = worlds;

const lexiconOf = (lines) => [...new Set(lines.join(' ').match(/[a-zé]+/g))];

const aside = (built) => built.heldOut.split('\n').filter(Boolean);

test('a context must be seen often enough and its follower too', async (t) => {
	const lines = [...times(2, 'aa bb'), 'aa cc', ...times(2, 'dd ee'), 'ff ff'];
	const built = await build(t, lines, {
		lexicon: lexiconOf(lines),
		constants: { pairs: { min_context: 3, min_count: 2 } }
	});
	// « aa » is seen 3 times and « bb » twice after it: both exactly enough. « cc » once.
	assert.deepEqual(Object.keys(built.pairs.aa), ['bb']);
	assert.equal(built.pairs.dd, undefined);
});

test('a context with no follower left is dropped', async (t) => {
	const built = await build(t, ['aa bb', 'aa cc'], {
		lexicon: ['aa', 'bb', 'cc'],
		constants: { pairs: { min_count: 2 } }
	});
	assert.deepEqual(Object.keys(built.pairs), ['^']);
	assert.ok(!built.context.includes('\naa\t'));
});

test('a follower is kept when its context makes it clearly more likely', async (t) => {
	const lines = [...times(3, 'aa bb'), 'aa cc', ...times(6, 'bb')];
	const setup = (gain) => ({
		lexicon: ['aa', 'bb', 'cc'],
		constants: { pairs: { min_gain: gain, discount: 0.5, doubt: 1 } }
	});
	const free = await build(t, lines, setup(0));
	// bb: (3 - 0.5) / (4 + 1) → 87; cc: (1 - 0.5) / 5 → 80. Alone: bb 88, cc 79; a step is 4.
	assert.deepEqual(free.words, { bb: 88, aa: 85, cc: 79 });
	assert.deepEqual(free.pairs.aa, { bb: 87, cc: 80 });
	// bb gains 3 over 88 - 4, cc gains 5 over 79 - 4.
	assert.deepEqual((await build(t, lines, setup(3))).pairs.aa, { bb: 87, cc: 80 });
	assert.deepEqual((await build(t, lines, setup(4))).pairs.aa, { cc: 80 });
	assert.deepEqual((await build(t, lines, setup(5))).pairs.aa, { cc: 80 });
	assert.equal((await build(t, lines, setup(6))).pairs.aa, undefined);
});

test('the best followers are kept, best first, the alphabet breaking ties', async (t) => {
	const lines = ['aa dd', 'aa cc', ...times(2, 'aa ee'), 'aa bb'];
	const built = await build(t, lines, {
		lexicon: ['aa', 'bb', 'cc', 'dd', 'ee'],
		constants: { pairs: { max_words: 3 } }
	});
	assert.deepEqual(Object.keys(built.pairs.aa).length, 3);
	assert.ok(built.context.includes('\naa\t85:'), built.context);
	const row = built.context.split('\n').find((line) => line.startsWith('aa\t'));
	const names = row
		.split('\t')[1]
		.split(/[;:]/)
		.filter((_, i) => i % 2)
		.flatMap((list) => list.split(' '))
		.map((index) => built.order[Number.parseInt(index, 36)]);
	assert.deepEqual(names, ['ee', 'bb', 'cc']);
});

test('after two words a follower must beat what the last word alone already says', async (t) => {
	// « cc » follows « bb » as often after « aa » as elsewhere; « dd » only after « aa bb ».
	const lines = [...times(4, 'aa bb dd'), ...times(4, 'ee bb cc'), ...times(2, 'dd cc')];
	const setup = (gain) => ({
		lexicon: ['aa', 'bb', 'cc', 'dd', 'ee'],
		constants: { triples: { min_gain: gain } }
	});
	const free = await build(t, lines, setup(0));
	assert.deepEqual(free.pairs.bb, { cc: 86, dd: 86 });
	assert.deepEqual(free.triples['aa bb'], { dd: 89 });
	// The triple scores 89 against the pair's 86 less a step of 4: 7 more.
	assert.deepEqual((await build(t, lines, setup(7))).triples['aa bb'], { dd: 89 });
	assert.equal((await build(t, lines, setup(8))).triples['aa bb'], undefined);
});

test('after two words a follower never seen after the last one beats the word alone', async (t) => {
	const lines = [...times(2, 'aa bb cc'), ...times(2, 'dd')];
	const setup = (gain) => ({
		lexicon: ['aa', 'bb', 'cc', 'dd'],
		// No pair is kept: the word alone, less a step, then less another, is the bar.
		constants: { pairs: { min_count: 99 }, triples: { min_gain: gain } }
	});
	const free = await build(t, lines, setup(0));
	assert.deepEqual(free.pairs, {});
	assert.equal(free.words.cc, 84);
	assert.equal(free.triples['aa bb'].cc, 89);
	assert.ok((await build(t, lines, setup(13))).triples['aa bb']);
	assert.equal((await build(t, lines, setup(14))).triples['aa bb'], undefined);
});

test('a context holding a word that may not be offered is dropped', async (t) => {
	const lines = ['aa xx bb cc'];
	const built = await build(t, lines, { lexicon: ['aa', 'bb', 'cc'] });
	assert.deepEqual(Object.keys(built.pairs).sort(), ['^', 'bb']);
	assert.deepEqual(Object.keys(built.triples), []);
});

test('each language overrides the thresholds of the pairs and triples', async (t) => {
	const lines = ['aa bb cc'];
	const built = await build(t, lines, {
		lexicon: ['aa', 'bb', 'cc'],
		constants: { language: { pairs: { min_count: 99 }, triples: { min_context: 99 } } }
	});
	assert.deepEqual([built.pairs, built.triples], [{}, {}]);
});

test('a short message of a chatty input counts several times', async (t) => {
	const count = async (input, line) => {
		const built = await world(t, {
			inputs: [{ lines: [line], weight: 2, ...input }],
			lexicon: ['aa', 'bb', 'cc', 'dd', 'ee', 'ff'],
			constants: {
				chatty: { max_words: 4, weight: 3 },
				language: { chatty: ['aa'] },
				// Kept from the count 6 = input weight 2 × chatty weight 3.
				pairs: { min_count: 6 }
			}
		}).build();
		return Object.keys(built.pairs).length > 0;
	};
	// Four tokens, the start included, one of them a marker whatever its case.
	assert.equal(await count({ chatty: true }, 'bb AA cc'), true);
	assert.equal(await count({ chatty: true }, 'bb aa cc dd'), false);
	assert.equal(await count({ chatty: true }, 'bb cc dd'), false);
	assert.equal(await count({}, 'bb aa cc'), false);
	// Without a marker the sentence counts once: 2, under a threshold of 4.
	const once = await world(t, {
		inputs: [{ lines: ['bb cc'], weight: 2, chatty: true }],
		lexicon: ['bb', 'cc'],
		constants: { pairs: { min_count: 4 } }
	}).build();
	assert.deepEqual(once.pairs, {});
});

test('a marker anywhere in a message is enough', async (t) => {
	const built = await world(t, {
		inputs: [{ lines: ['aa bb'], chatty: true }],
		lexicon: ['aa', 'bb'],
		constants: { language: { chatty: ['bb'] }, pairs: { min_count: 3 } }
	}).build();
	assert.deepEqual(Object.keys(built.pairs).sort(), ['^', 'aa']);
});

test('a sentence that differs from a measured one by short words or a name is not learned', async (t) => {
	const nouns = ['pomme', 'table', 'route', 'fleur', 'ferme', 'plage', 'porte', 'vigne'];
	const plain = nouns.map((noun) => `grande ${noun}`);
	const variants = nouns.map((noun) => `le ${noun.toUpperCase()} tom grande ma ${noun}`);
	const setup = {
		lexicon: [...nouns, 'grande', 'le', 'ma'],
		constants: { held_out: { one_in: 2 }, language: { stock_names: ['tom'] } }
	};
	const built = await world(t, {
		inputs: [{ lines: plain }, { lines: variants }],
		...setup
	}).build();
	const measured = aside(built).map((line) => line.split(' ')[1]);
	assert.ok(measured.length > 0 && measured.length < nouns.length);
	const known = Object.keys(built.words).map((word) => word.toLowerCase());
	assert.deepEqual(
		nouns.filter((noun) => known.includes(noun)).sort(),
		nouns.filter((noun) => !measured.includes(noun)).sort()
	);
	// The measured sentences come from the first input only.
	assert.ok(aside(built).every((line) => plain.includes(line)));
});

test('the sentences kept aside are the same on every run, in the order of their hash', async (t) => {
	const lines = ['alpha', 'bravo', 'delta', 'hotel', 'india', 'kilos', 'limas', 'mikes'];
	lines.push('oscar', 'romeo', 'tango', 'victor', 'whisky', 'yankee', 'zoulou', 'papas');
	const half = await build(t, lines, { constants: { held_out: { one_in: 3 } } });
	assert.deepEqual(aside(half), HALF);
	const all = await build(t, lines, { constants: { held_out: { one_in: 1, sentences: 5 } } });
	assert.deepEqual(aside(all), FIRST);
	assert.ok(half.heldOut.endsWith('\n'));
	assert.deepEqual(all.words, {});
});

test('words of the key length count in the key, shorter ones do not', async (t) => {
	// Alone, « abcd » and « abc » decide; with a shorter word added, nothing moves.
	const words = ['abcd', 'efgh', 'ijkl', 'mnop', 'qrst', 'uvwx', 'yzab', 'cdef'];
	const setup = (one) => ({
		lexicon: words,
		constants: { held_out: { one_in: 2, key_word_min_length: one } }
	});
	const counted = aside(await build(t, words, setup(4)));
	const ignored = aside(await build(t, words, setup(5)));
	// Above the length every key is empty: all or nothing.
	assert.ok(ignored.length === 0 || ignored.length === words.length);
	assert.ok(counted.length > 0 && counted.length < words.length);
});

test('two sentences with one hash are kept aside in the order of the alphabet', async (t) => {
	const lines = [...COLLIDING].reverse();
	const built = await build(t, lines, { constants: { held_out: { one_in: 1 } } });
	assert.deepEqual(aside(built), COLLIDING);
	const straight = await build(t, COLLIDING, { constants: { held_out: { one_in: 1 } } });
	assert.deepEqual(aside(straight), COLLIDING);
});

// One in three by hash, then the five smallest hashes; computed once from FNV-1a and its final mix.
test('the contexts are written in alphabetical order', async (t) => {
	const lines = ['mm bb', 'zz aa', 'cc dd', 'qq aa'];
	const built = await build(t, lines, { lexicon: lexiconOf(lines) });
	const order = ['^', 'cc', 'mm', 'qq', 'zz'];
	assert.deepEqual(Object.keys(built.pairs), order);
});

test('a score rounds from the billion it states', async (t) => {
	// A hair under half-way between 85 and 86.
	const probability = (10 ** 8.55 / 1e9) * (1 - 5e-10);
	const built = await build(t, ['aa bb'], {
		lexicon: ['aa', 'bb'],
		constants: { pairs: { discount: 1 - probability, min_gain: -100 } }
	});
	assert.deepEqual(built.pairs.aa, { bb: 85 });
});

test('a pair that was not kept counts for nothing in the bar of a triple', async (t) => {
	// Messages that are a sliver of the words typed give scores below zero.
	const setup = (gain) => ({
		lexicon: ['aa', 'bb', 'cc'],
		messages: { aa: 1, bb: 1, cc: 1 },
		constants: {
			vocabulary: { message_share: 1, message_coverage: 3e-12 },
			pairs: { min_count: 99 },
			triples: { min_gain: gain }
		}
	});
	const free = await build(t, ['aa bb cc'], setup(0));
	assert.deepEqual(free.words, { aa: -30, bb: -30, cc: -30 });
	// The bar is max(0, -34) - 4 = -4, and the triple scores 87.
	assert.equal(free.triples['aa bb'].cc, 87);
	assert.ok((await build(t, ['aa bb cc'], setup(91))).triples['aa bb']);
	assert.equal((await build(t, ['aa bb cc'], setup(92))).triples['aa bb'], undefined);
});

test('the words of a sentence are apart in its key', async (t) => {
	const built = await build(t, KEYED, { constants: { held_out: { one_in: 2 } } });
	assert.deepEqual(aside(built), KEPT);
});

const KEYED = [
	'pomme table',
	'table route',
	'route fleur',
	'fleur ferme',
	'ferme plage',
	'plage porte',
	'porte vigne',
	'vigne lampe',
	'lampe carte',
	'carte poire',
	'poire sable',
	'sable pomme'
];
const KEPT = [
	'ferme plage',
	'fleur ferme',
	'plage porte',
	'route fleur',
	'pomme table',
	'sable pomme',
	'carte poire',
	'poire sable'
];

const HALF = ['bravo', 'tango', 'hotel', 'india', 'mikes', 'romeo', 'limas'];
const FIRST = ['bravo', 'tango', 'victor', 'zoulou', 'yankee'];
const COLLIDING = ['n512789', 'n749192'];
