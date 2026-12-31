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
	const layout = {
		rows: {
			KeyA: ['a', 'A', 'æ', 'Æ'],
			KeyB: ['b', 'a', null, null],
			Space: [' ', null, null, null],
			Quote: [{ dead: 'caron' }, null, null, null]
		},
		dead: { caron: { compose: { z: 'ž' } } }
	};
	const pressed = (characters) => keyUse(layout, characters).shares;
	assert.deepEqual(pressed({ æ: 1 }), { AltGr: 50, KeyA: 50 });
	assert.deepEqual(
		Object.keys(pressed({ Æ: 1 })),
		['Shift', 'AltGr', 'KeyA'],
		'the third layer needs both modifiers'
	);
	assert.deepEqual(pressed({ a: 1 }), { KeyA: 100 }, 'the plainest press types a letter');
	for (const space of ['\u00a0', '\u202f'])
		assert.deepEqual(pressed({ [space]: 1 }), { Space: 100 });
	// The layout has no z to put the caron on, so half the characters are missing.
	assert.equal(keyUse(layout, { b: 1, ž: 1 }).missing, 50);
}

{
	// Twelve keys pressed 1 to 12 times, in no order: the ten most used leave out 1 and 2.
	const times = [3, 12, 1, 7, 9, 2, 11, 5, 4, 10, 8, 6];
	const letters = LETTERS.slice(0, times.length);
	const layout = {
		rows: Object.fromEntries(letters.map((letter) => [letter, [letter]])),
		dead: {}
	};
	const { top } = keyUse(
		layout,
		Object.fromEntries(letters.map((letter, i) => [letter, times[i]]))
	);
	assert.equal(top.toFixed(9), ((75 / 78) * 100).toFixed(9));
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
		{ share: 9, events: ['hand_change'] },
		...['scissors', 'half_scissors', 'lsb'].map((move) => ({ share: 1, events: ['roll_in', move] }))
	];
	assert.deepEqual(rolls(pairs), { all: 10, flat: 4 });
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
	// The letters of the alphabet on two rows of thirteen keys, three keys to a finger.
	const keys = LETTERS.map((_, i) => ({
		x: i % 13,
		y: 1 + Math.floor(i / 13),
		finger: String(Math.floor(i / 3))
	}));
	const distance = (bigrams) => againstChance(keys, bigrams).distance;
	assert.equal(distance({ ca: 1, am: 3 }), 9.5, 'each pair weighs its share');
	assert.equal(distance({ éa: 1, zn: 1 }), 8, 'an accent aside, é is e');
	for (const [pair, why] of [
		['abc', 'three letters'],
		['a', 'one letter'],
		[' a', 'a space first'],
		['a ', 'a space last'],
		['aa', 'a letter twice']
	]) {
		assert.throws(() => againstChance(keys, { [pair]: 1 }), /no pair/, why);
		assert.equal(distance({ [pair]: 9, ba: 1 }), 1, why);
	}
	assert.throws(() => againstChance(keys.slice(1), { ab: 1 }), {
		message: 'letter chance: a key per letter'
	});

	// The seed is fixed: every machine publishes these figures.
	const figures = againstChance(keys, { ad: 1, be: 1, ab: 1 });
	assert.deepEqual(
		Object.fromEntries(Object.entries(figures).map(([name, value]) => [name, value.toFixed(9)])),
		{
			distance: '2.333333333',
			// Worked out over every pair of keys, chance is 4.5995 key widths and 7.69 %.
			distance_random: '4.599766481',
			same_finger: '33.333333333',
			same_finger_random: '7.975000000',
			same_finger_beaten: '1.400000000'
		}
	);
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

	// The fingers rest on eight keys; q stands on the one that is no letter key.
	const { KeyQ, ...rows } = usual.rows;
	const resting = letterPlaces([{ rows: { ...rows, Semicolon: KeyQ } }], () => 'index').letters;
	const rested = Object.keys(resting).filter((letter) => resting[letter].resting === 100);
	assert.deepEqual(rested, [...'adfjklqs']);

	// The first layout seen gives a finger of its own, the two others share theirs.
	const third = typing('bacdefghijklmnopqrstuvwxyz');
	const most = letterPlaces([usual, other, third], (layout) =>
		layout === usual ? 'ring' : 'thumb'
	);
	assert.equal(most.letters.z.finger, 'thumb');
	assert.equal(Math.round(most.letters.z.finger_share), 67);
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

	assert.throws(() => ranks([], measures), { message: 'layout ranks: no layout to rank' });
	assert.equal(ranks(layouts.slice(0, 1), measures).unbeaten, 1);
	// Half a point is enough to be first and to beat, and the first listed keeps a tie.
	const close = ranks(
		[
			{ name: 'one', metrics: { sfb: 2, rolls: 5 } },
			{ name: 'two', metrics: { sfb: 2, rolls: 5.5 } }
		],
		measures
	);
	assert.deepEqual(close, {
		count: 2,
		unbeaten: 1,
		first: { sfb: { name: 'one', value: 2 }, rolls: { name: 'two', value: 5.5 } }
	});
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
