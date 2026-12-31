// tools/test/test-key-use.cjs

/**
 * ==============================================================================
 * MODULE: Key Use Test
 * DESCRIPTION:
 * Holds key-use.cjs, hand-use.cjs, letter-chance.cjs, letter-places.cjs, layout-ranks.cjs and text-use.cjs to counts worked out by hand.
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
const {
	letterPairs,
	oneHandWords,
	pinkyAtRest,
	rolls
} = require('../lib/layouts/analysis/hand-use.cjs');
const { LETTERS, againstChance } = require('../lib/layouts/analysis/letter-chance.cjs');
const { ranks } = require('../lib/layouts/analysis/layout-ranks.cjs');
const { letterPlaces } = require('../lib/layouts/analysis/letter-places.cjs');
const { capitals, commonWords } = require('../lib/layouts/analysis/text-use.cjs');
const { keyUse } = require('../lib/layouts/analysis/key-use.cjs');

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
	// A dead key composes nothing with a letter the layout does not type.
	const lone = structuredClone(layout);
	lone.dead.circumflex.compose.o = 'ô';
	assert.equal(keyUse(lone, { e: 1, ô: 1 }).missing, 50);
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

{
	// A letter per finger, in a line: « ab » is one key wide, and chance is wider.
	const line = LETTERS.map((_, x) => ({ x, y: 0, finger: String(x) }));
	const apart = againstChance(line, { ab: 3, 'É ': 5, aa: 5 });
	assert.equal(apart.distance, 1);
	assert.equal(apart.same_finger, 0);
	assert.ok(Math.abs(apart.distance_random - 9) < 0.5, String(apart.distance_random));
	// Two letters on one finger and every other apart: about one draw in 325 does as badly.
	const pair = line.map((key, i) => (i < 2 ? { ...key, finger: 'shared' } : key));
	const shared = againstChance(pair, { ab: 1 });
	assert.equal(shared.same_finger, 100);
	assert.equal(shared.same_finger_beaten, 0);
	assert.ok(shared.same_finger_random < 2);
	assert.throws(() => againstChance(line, { 'a ': 1 }), /no pair/);
	assert.throws(() => againstChance(line.slice(1), { ab: 1 }), /a key per letter/);
}

{
	const codes = [...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'].map((letter) => `Key${letter}`);
	const typing = (letters) => ({
		rows: Object.fromEntries(codes.map((code, i) => [code, [letters[i]]]))
	});
	const usual = typing('abcdefghijklmnopqrstuvwxyz');
	const other = typing('ebcdafghijklmnopqrstuvwxyz');
	const lacking = typing('abcdefghijklmnopqrstuvwxyé');
	const { count, letters } = letterPlaces([usual, usual, other, lacking], (_, code) =>
		code === 'KeyA' ? 'pinky' : 'middle'
	);
	assert.equal(count, 2);
	assert.deepEqual(letters.a, { resting: 50, finger: 'pinky', finger_share: 50 });
	assert.deepEqual(letters.b, { resting: 0, finger: 'middle', finger_share: 100 });
	assert.throws(() => letterPlaces([lacking], () => 'index'), /no layout/);
}

{
	const layouts = [
		{ name: 'low', metrics: { sfb: 1, rolls: 1 } },
		{ name: 'high', metrics: { sfb: 2, rolls: 9 } },
		{ name: 'beaten', metrics: { sfb: 2, rolls: 5 } }
	];
	const measures = [
		{ id: 'sfb', better: 'lower' },
		{ id: 'rolls', better: 'higher' }
	];
	assert.deepEqual(ranks(layouts, measures), {
		count: 3,
		unbeaten: 2,
		first: { sfb: { name: 'low', value: 1 }, rolls: { name: 'high', value: 9 } }
	});
	assert.throws(() => ranks(layouts, [{ id: 'sfb', better: 'none' }]), /neither/);
	assert.throws(() => ranks([], measures), /no layout to rank/);
}

{
	const words = { the: 3, of: 5, rare: 1 };
	assert.equal(commonWords(words, 16, 2), 50);
	assert.throws(() => commonWords(words, 16, 4), /fewer/);
	const chars = { A: 3, É: 1, b: 15, ' ': 1 };
	assert.deepEqual(capitals(chars, { AÉ: 1, Ab: 2, ' A': 1 }), { share: 20, after_capital: 25 });
	assert.throws(() => capitals({ a: 1 }, {}), /no capital/);
}

console.log('key use: Shift, dead keys, curly apostrophes and missing characters are counted');
