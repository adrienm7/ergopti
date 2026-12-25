// packages/features/ergotype-engine/tests/common/unit/drills.mutation.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Drills Mutation Tests
 * DESCRIPTION:
 * The drills of drills.js to the exact text: a scripted random source replays
 * each draw, so the word, the letter group, the bigram queue and the sentence
 * chosen are known. Also the keys each drill allows, the bounds of every pool,
 * and the message of every refusal. The script runs in Node's own context,
 * where a mutation run can reach it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const FILE = path.join(__dirname, '../../../src/common/engine/drills.js');
vm.runInThisContext(fs.readFileSync(FILE, 'utf8'), { filename: FILE });
const drills = globalThis.TYPING_TRAINER_DRILLS;

// The largest number a random source in [0, 1) gives.
const ALMOST_ONE = 1 - 2 ** -53;
const NOTHING_TYPABLE = {
	code: 'no_typable_word',
	message: 'typing trainer: nothing of this drill is typable'
};

/** A random source that replays the given numbers and refuses one draw more. */
function replay(...values) {
	const left = [...values];
	return () => (left.length > 0 ? left.shift() : assert.fail('one random draw too many'));
}

/** Words made of letters only, w + an index in the letters a to j, most frequent first. */
function wordList(count) {
	const letters = (index) => Array.from(String(index), (digit) => 'abcdefghij'[digit]).join('');
	return Array.from({ length: count }, (_, index) => [`w${letters(index)}`, count - index]);
}

/** Draws words from one language (or several) with everything typable, unless told. */
function draw(drill, language, random, rest) {
	return drills.words({
		drill,
		languages: Array.isArray(language) ? language : [{ id: 'aa', weight: 1, ...language }],
		typable: () => true,
		random,
		count: 1,
		...rest
	});
}

// ============================
// ======= 1/ Random ==========
// ============================

test('the drills are named in the order the page lists them', () => {
	assert.deepStrictEqual(drills.DRILLS, [
		'home_row',
		'top_row',
		'bottom_row',
		'left_hand',
		'right_hand',
		'finger',
		'bigrams',
		'words_100',
		'words_1000',
		'text'
	]);
	assert.equal(drills.TEXT_DRILL, 'text');
	assert.equal(drills.FINGER_DRILL, 'finger');
	assert.deepStrictEqual(drills.WORD_DRILLS, { words_100: 100, words_1000: 1000 });
});

test('a seed gives the numbers of mulberry32', () => {
	for (const [seed, numbers] of [
		[0, [0.26642920868471265, 0.0003297457005828619, 0.2232720274478197]],
		[1, [0.6270739405881613, 0.002735721180215478, 0.5274470399599522]],
		[-1, [0.8964226141106337, 0.189478256739676, 0.7156526781618595]]
	]) {
		const random = drills.seeded(seed);
		assert.deepStrictEqual([random(), random(), random()], numbers);
	}
	for (const seed of [1.5, '1', undefined])
		assert.throws(() => drills.seeded(seed), {
			message: 'typing trainer: a seed is an integer'
		});
});

// ============================
// ======= 2/ Keys ============
// ============================

const LAB = {
	geometry: {
		KeyQ: { iso: { row: 2 }, ansi: { row: 3 } },
		KeyA: { iso: { row: 3 }, ansi: { row: 2 } },
		KeyJ: { iso: { row: 3 } },
		KeyZ: { iso: { row: 4 } },
		KeyM: { iso: { row: 4 } },
		IntlRo: { jis: { row: 3 } },
		// On the home row, yet no finger types it.
		Lang1: { iso: { row: 3 } }
	},
	// « lr » is the left ring finger, « rl » the right little one.
	fingering: { KeyQ: 'lr', KeyA: 'li', KeyJ: 'ri', KeyZ: 'li', KeyM: 'rl', IntlRo: '', F13: null }
};

for (const [drill, codes, finger] of [
	['top_row', ['KeyQ']],
	['home_row', ['KeyA', 'KeyJ']],
	['bottom_row', ['KeyZ', 'KeyM']],
	['left_hand', ['KeyQ', 'KeyA', 'KeyZ']],
	['right_hand', ['KeyJ', 'KeyM']],
	['finger', ['KeyA', 'KeyZ'], 'li']
])
	test(`${drill} allows its keys and the space bar, on the base level`, () => {
		assert.deepStrictEqual(drills.allowedKeys(drill, { ...LAB, finger }), {
			codes: new Set([...codes, 'Space']),
			levels: new Set(['base'])
		});
	});

test('the other drills allow every key', () => {
	for (const drill of ['bigrams', 'words_100', 'words_1000', 'text'])
		assert.equal(drills.allowedKeys(drill, LAB), null);
});

test('an unknown drill or finger throws', () => {
	assert.throws(() => drills.allowedKeys('toString', LAB), {
		message: 'typing trainer: no drill toString'
	});
	assert.throws(() => drills.allowedKeys('finger', { ...LAB, finger: 'lm' }), {
		message: 'typing trainer: the fingering has no finger lm'
	});
});

// ============================
// ======= 3/ Languages =======
// ============================

test('a mix keeps the languages that weigh something', () => {
	const some = { id: 'aa', weight: 0.5, words: [] };
	const none = { id: 'bb', weight: 0, words: [] };
	assert.deepStrictEqual(drills.checkedMix([none, some]), [some]);
	assert.throws(() => drills.checkedMix([none]), {
		message: 'typing trainer: every language weighs nothing'
	});
});

test('a mix refuses no language, and one without an id, a weight or words', () => {
	for (const languages of [undefined, [], { length: 1 }])
		assert.throws(() => drills.checkedMix(languages), {
			message: 'typing trainer: a drill needs at least one language'
		});
	assert.throws(() => drills.checkedMix([{ weight: 1, words: [] }]), {
		message: 'typing trainer: a language needs an id'
	});
	for (const weight of [undefined, '1', -1, NaN])
		assert.throws(() => drills.checkedMix([{ id: 'aa', weight, words: [] }]), {
			message: 'typing trainer: aa has no valid weight'
		});
	assert.throws(() => drills.checkedMix([{ id: 'aa', weight: 1, words: 'le' }]), {
		message: 'typing trainer: aa has no word list'
	});
});

test('each word comes from a language drawn by its weight', () => {
	const languages = [
		{ id: 'aa', weight: 1, words: [['un', 1]] },
		{ id: 'bb', weight: 3, words: [['one', 1]] },
		{ id: 'cc', weight: 4, words: [['eins', 1]] }
	];
	// Per word: the language's draw, then the word's. A draw on a bound takes the next.
	const random = replay(0, 0, 0.124, 0, 0.125, 0, 0.499, 0, 0.5, 0, 0.999, 0);
	assert.equal(draw('words_100', languages, random, { count: 6 }), 'un un one one eins eins');
});

test('a draw at the very end of rounded weights takes the last language', () => {
	const languages = ['un', 'one', 'eins'].map((word, index) => ({
		id: word,
		weight: (index + 1) / 10,
		words: [[word, 1]]
	}));
	assert.equal(draw('words_100', languages, replay(ALMOST_ONE, 0)), 'eins');
});

test('a language that types nothing gives its share to the others', () => {
	const languages = [
		{ id: 'aa', weight: 9, words: [['é', 1]] },
		{ id: 'bb', weight: 1, words: [['one', 1]] }
	];
	const typable = (text) => text !== 'é';
	assert.equal(draw('words_100', languages, replay(0, 0), { typable }), 'one');
});

// ============================
// ======= 4/ Words ===========
// ============================

test('a word drill needs a known drill and one word at least', () => {
	for (const drill of ['text', 'nope'])
		assert.throws(() => draw(drill, { words: [['a', 1]] }, replay()), {
			message: `typing trainer: no word drill ${drill}`
		});
	for (const count of [0, -1, 1.5, undefined])
		assert.throws(() => draw('words_100', { words: [['a', 1]] }, replay(), { count }), {
			message: 'typing trainer: a drill has at least one word'
		});
});

for (const [drill, size] of Object.entries({ words_100: 100, words_1000: 1000 }))
	test(`${drill} draws evenly among the first ${size} words, then keeps the typable ones`, () => {
		const words = wordList(size + 5);
		assert.equal(draw(drill, { words }, replay(0, 0)), words[0][0]);
		assert.equal(draw(drill, { words }, replay(0, 0.5)), words[size / 2][0]);
		assert.equal(draw(drill, { words }, replay(0, ALMOST_ONE)), words[size - 1][0]);
		const last = (text) => text === words[size - 1][0];
		assert.equal(draw(drill, { words }, replay(0, 0.99), { typable: last }), words[size - 1][0]);
		const past = (text) => text === words[size][0];
		assert.throws(() => draw(drill, { words }, replay(), { typable: past }), NOTHING_TYPABLE);
	});

test('a bigram comes twice, then in the most frequent word that holds more than it', () => {
	const language = {
		words: [
			['no', 9],
			['on', 8],
			['bon', 7],
			['ton', 6]
		],
		bigrams: [
			['on', 3],
			['qu', 1]
		]
	};
	// The language is drawn for each word; the pair only when the queue is empty.
	const random = replay(0, 0.74, 0, 0, 0, 0.75, 0, 0, 0);
	assert.equal(draw('bigrams', language, random, { count: 6 }), 'on on bon qu qu on');
});

test('a bigram is two typable letters, and has a weight', () => {
	const bigrams = [
		['a1', 1],
		['1a', 1],
		['n ', 1],
		['abc', 1],
		['a', 1],
		['zz', 1],
		// Two letters, four UTF-16 units.
		['𝒶𝒷', 1]
	];
	const typable = (text) => text !== 'zz';
	assert.equal(draw('bigrams', { words: [], bigrams }, replay(0, 0), { typable }), '𝒶𝒷');
	assert.throws(
		() => draw('bigrams', { words: [], bigrams: bigrams.slice(0, 6) }, replay(), { typable }),
		NOTHING_TYPABLE
	);
	assert.throws(() => draw('bigrams', { words: [['a', 1]] }, replay()), NOTHING_TYPABLE);
	assert.throws(() => draw('bigrams', { words: [], bigrams: [['ab', 0]] }, replay(0, 0)), {
		message: 'typing trainer: nothing to draw from'
	});
});

test('bigrams are drawn among the 40 most frequent typable ones', () => {
	const letters = 'abcdefghijklmnopqrstuvwxyz';
	const pairs = Array.from({ length: 50 }, (_, index) => [
		(index < 26 ? 'a' : 'b') + letters[index % 26],
		1
	]);
	const bigrams = [['1a', 1], ...pairs];
	assert.equal(draw('bigrams', { words: [], bigrams }, replay(0, ALMOST_ONE)), pairs[39][0]);
});

// ============================
// ======= 5/ Groups ==========
// ============================

const CHARS = [
	[' ', 50],
	['1', 50],
	['é', 50],
	['a', 3],
	['b', 1]
];
const notAccented = (text) => !text.includes('é');

test('without a word, groups of 2 to 5 typable letters are drawn by frequency', () => {
	const language = { words: [], chars: CHARS };
	const rest = { typable: notAccented };
	assert.equal(draw('home_row', language, replay(0, 0, 0, 0.75), rest), 'ab');
	assert.equal(draw('home_row', language, replay(0, 0.25, 0.74, 0.75, 0), rest), 'aba');
	assert.equal(
		draw('home_row', language, replay(0, ALMOST_ONE, 0.9, 0.9, 0, 0, 0.9), rest),
		'bbaab'
	);
});

test('12 words are enough, 11 are mixed with groups', () => {
	const enough = { words: wordList(12), chars: [['z', 1]] };
	assert.equal(draw('home_row', enough, replay(0, ALMOST_ONE)), 'wbb');
	const few = { words: wordList(11), chars: [['z', 1]] };
	assert.equal(draw('home_row', few, replay(0, 0.49, ALMOST_ONE)), 'wba');
	assert.equal(draw('home_row', few, replay(0, 0.5, 0, 0, 0)), 'zz');
});

test('only the typable words count, and serve alone without letters', () => {
	const words = [['é', 9], ...wordList(3)];
	const rest = { typable: notAccented };
	assert.equal(draw('home_row', { words }, replay(0, 0), rest), 'wa');
	assert.equal(draw('home_row', { words, chars: [['1', 5]] }, replay(0, 0.99), rest), 'wc');
	assert.equal(
		draw('home_row', { words: words.slice(0, 1), chars: [['z', 1]] }, replay(0, 0, 0, 0), rest),
		'zz'
	);
});

test('without a typable word or letter a drill throws', () => {
	assert.throws(() => draw('home_row', { words: [] }, replay()), NOTHING_TYPABLE);
	assert.throws(
		() =>
			draw('home_row', { words: [['é', 1]], chars: [['é', 1]] }, replay(), {
				typable: notAccented
			}),
		NOTHING_TYPABLE
	);
});

// ============================
// ======= 6/ Passages ========
// ============================

/** A passage from the sentence a random number picks. */
function passageOf(text, length, random = 0, typable = () => true) {
	return drills.passage(text, { typable, random: () => random, length });
}

test('a passage joins lines and spaces, and cuts after each sentence mark', () => {
	const asked = [];
	drills.passage(' \tUn \t\r\n deux.\nTrois  ?   Quatre !\u00a0\u202fCinq… Six 3.5\u00a0%. ', {
		typable: (sentence) => asked.push(sentence) > 0,
		random: () => 0,
		length: 1
	});
	assert.deepStrictEqual(asked, ['Un deux.', 'Trois ?', 'Quatre !', 'Cinq…', 'Six 3.5\u00a0%.']);
});

test('a passage ends with the sentence that reaches its length, a space included', () => {
	const text = 'Abc. Def. Ghi.';
	assert.equal(passageOf(text, 1), 'Abc.');
	assert.equal(passageOf(text, 5), 'Abc.');
	assert.equal(passageOf(text, 6), 'Abc. Def.');
	assert.equal(passageOf(text, 10), 'Abc. Def.');
	assert.equal(passageOf(text, 11), 'Abc. Def. Ghi.');
});

test('a passage starts at a random sentence and comes back once to the first', () => {
	const text = 'Abc. Def. Ghi.';
	assert.equal(passageOf(text, 1000, 0.33), 'Abc. Def. Ghi.');
	assert.equal(passageOf(text, 1000, 0.34), 'Def. Ghi. Abc.');
	assert.equal(passageOf(text, 1000, ALMOST_ONE), 'Ghi. Abc. Def.');
	assert.equal(
		passageOf(text, 1000, 0, (sentence) => sentence !== 'Def.'),
		'Abc. Ghi.'
	);
});

test('a passage needs a length and a typable sentence', () => {
	for (const length of [0, -1, 2.5, undefined])
		assert.throws(() => passageOf('Abc.', length), {
			message: 'typing trainer: a passage has a length'
		});
	const refusal = {
		code: 'no_typable_passage',
		message: 'typing trainer: no sentence of the text is typable'
	};
	assert.throws(() => passageOf('Abc.', 5, 0, () => false), refusal);
	for (const text of ['', ' \n '])
		assert.throws(() => passageOf(text, 5), refusal, 'a blank is no sentence');
});
