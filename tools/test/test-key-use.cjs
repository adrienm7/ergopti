// tools/test/test-key-use.cjs

/**
 * ==============================================================================
 * MODULE: Key Use Test
 * DESCRIPTION:
 * Holds key-use.cjs and hand-use.cjs to counts worked out by hand.
 *
 * ROOT CAUSE ENCODED:
 * A letter's share of a text is not its key's share of the presses: a capital
 * also presses Shift and an accent its dead key. A count that forgot either, or
 * dropped in silence a character the layout cannot type, would give every
 * article a wrong ranking with nothing to show it. An accented vowel counted as a
 * consonant, or a thumb as a hand, would do the same to the shares of alternation.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { letterPairs, oneHandWords, pinkyAtRest, rolls } = require('../lib/hand-use.cjs');
const { keyUse } = require('../lib/key-use.cjs');

{
	const layout = {
		rows: {
			KeyE: ['e', 'E', null, null],
			Quote: ["'", null, null, null],
			BracketLeft: [{ dead: 'circumflex' }, null, null, null]
		},
		dead: { circumflex: { terminator: '^', compose: { e: 'ê' } } }
	};
	// e: 1 press; E: 2; ê: 2; ’: 1; ß: none. Ten presses in all, half the characters twice.
	const { shares, top, missing } = keyUse(layout, { e: 3, E: 1, ê: 2, '\u2019': 1, ß: 3 });
	assert.deepEqual(
		Object.fromEntries(Object.entries(shares).map(([key, share]) => [key, Math.round(share)])),
		{ KeyE: 60, Shift: 10, BracketLeft: 20, Quote: 10 }
	);
	assert.equal(Math.round(top), 100);
	assert.equal(Math.round(missing), 30);
	assert.throws(() => keyUse(layout, { ß: 1 }), /types none/);
}

{
	// « éc » and « Na » mix, « œu » is two vowels, « nt » two consonants; the rest is left out.
	assert.deepEqual(letterPairs({ éc: 3, Na: 3, œu: 1, nt: 1, Ee: 9, 'e ': 9, abc: 9 }), {
		mixed: 75,
		vowels: 12.5,
		consonants: 12.5
	});
	assert.throws(() => letterPairs({ 'a ': 1 }), /no pair/);

	const fingers = { a: 'lp', b: 'li', c: 'ri', é: 'lm' };
	const trace = (word) => [...word, ' '].map((char) => ({ finger: fingers[char] ?? 'rt' }));
	const { share, words } = oneHandWords(trace, { abéa: 1, baba: 2, abca: 1, ab: 9, 'a-ba': 9 }, 4);
	assert.equal(share, 75);
	assert.deepEqual(words, ['baba', 'abéa']);
	assert.throws(() => oneHandWords(trace, { ab: 1 }, 4), /no word/);
}

{
	const pairs = [
		{ share: 4, events: ['roll_in'] },
		{ share: 2, events: ['roll_out', 'row_jump'] },
		{ share: 1, events: ['roll_in', 'pinky_ring'] },
		{ share: 9, events: ['hand_change'] }
	];
	assert.deepEqual(rolls(pairs), { all: 7, flat: 4 });
}

{
	const board = {
		q: [{ finger: 'lp', code: 'KeyA' }],
		a: [{ finger: 'lp', code: 'KeyQ' }],
		e: [{ finger: 'lm', code: 'KeyE' }]
	};
	const trace = (char) => board[char] ?? [];
	assert.equal(pinkyAtRest(trace, { q: 1, a: 3, e: 9, ß: 9 }, ['KeyA']), 25);
	assert.throws(() => pinkyAtRest(trace, { e: 1 }, ['KeyA']), /nothing/);
}

console.log('key use: Shift, dead keys, curly apostrophes and missing characters are counted');
