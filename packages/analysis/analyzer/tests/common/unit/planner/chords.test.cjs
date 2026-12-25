// packages/analysis/analyzer/tests/common/unit/planner/chords.test.cjs

/**
 * ==============================================================================
 * MODULE: Outputs of Two Characters in the Typing Plan
 * DESCRIPTION:
 * A key that types two characters at once replaces the two taps of its bigram
 * when it costs less, and becomes one token of the corpus tables
 * (the layout analysis document, « Multi-character outputs » and
 * « Tables, not text »). The layouts here have a few keys, and the weights are
 * set to 0 but one or two, so every cost is a number worked by hand.
 *
 * WHAT IS CHECKED:
 * 1. Which outputs are used: cheaper than the taps and not only as cheap, of
 *    two different characters, present in the corpus; of two that overlap, the
 *    one that saves the most over the corpus.
 * 2. The token's counts where the tables know them: the key stream is that of
 *    the same text with one private character typed by the same key.
 * 3. The counts that need a fourth character: P(w | a, b) = tri(w, a, b) /
 *    bi(a, b), on both sides of a pair and through an output in the middle.
 * 4. Tables cut to their most frequent n-grams never give a negative count nor
 *    more than the pair holds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createChecks } = require('../lib/layout_analysis_modules.cjs');
const {
	engineOf: sharedEngineOf,
	layoutOf,
	plainTravel
} = require('../lib/analysis_planner_reference.cjs');

const check = createChecks('planner: chords');

const KEYBOARD = 'ortho';
const FLOAT_TOLERANCE = 1e-9;
const PRIVATE = '§';

/** An engine of the given weights alone, where every finger's travel weighs the same. */
const engineOf = (weights) => sharedEngineOf(weights, plainTravel);

/** keyNgrams()'s counts by the names of the keys. */
function stream(engine, layout, ngrams) {
	const found = engine.keyNgrams(layout, ngrams, { keyboard: KEYBOARD });
	const name = (k) => found.board.codes[k];
	const base = found.KEY_BASE;
	const pairOf = (id) => `${name(Math.floor(id / base))} ${name(id % base)}`;
	return {
		presses: Object.fromEntries(
			Array.from(found.presses, (n, k) => [name(k), n]).filter(([, n]) => n !== 0)
		),
		bigrams: Object.fromEntries(Array.from(found.bigrams, ([id, n]) => [pairOf(id), n])),
		trigrams: Object.fromEntries(
			Array.from(found.trigrams, ([id, n]) => [
				`${pairOf(Math.floor(id / base))} ${name(id % base)}`,
				n
			])
		)
	};
}

/** Asserts two { name: count } are the same, to rounding. */
function sameCounts(actual, expected, what = '') {
	assert.deepEqual(Object.keys(actual).sort(), Object.keys(expected).sort(), what);
	for (const [id, n] of Object.entries(expected))
		assert.ok(
			Math.abs(actual[id] - n) <= FLOAT_TOLERANCE,
			`${what} ${id}: ${actual[id]}, not ${n}`
		);
}

/** The outputs of two characters a layout uses on a text. */
const chordsUsed = (engine, keys, text, options) =>
	engine.typingPlan(layoutOf(keys), engine.ngramsFromText(text), {
		keyboard: KEYBOARD,
		...options
	}).chords;

// ================================
// ======= 1/ Which outputs =======
// ================================

check('an output is used under the cost of its two taps, not at it', () => {
	// The taps of « ab » (KeyE then KeyD) are an SFB of one row: 100 × 1 × N / B
	// = 200. The key costs 100 × altgr_usage × its two characters.
	const engine = engineOf({ sfb: 1 });
	const keys = { KeyE: 'a', KeyD: 'b', KeyJ: [null, null, 'ab', null] };
	const at = (altgr) => chordsUsed(engine, keys, 'ab', { weights: { altgr_usage: altgr } });
	assert.deepEqual(at(0.999), ['ab']);
	assert.deepEqual(at(1), []);
	assert.deepEqual(at(1.001), []);
});

check('the taps count their own costs and the triples between them', () => {
	// « b » is typed behind a dead key, whose KeyW and KeyE after a's KeyA are
	// a roll of three keys. N / T = 3 in « abx », so the roll saves 300 and the
	// dead key of « b » costs as much at a weight of 3: under it the taps cost
	// less than nothing, and a free key is not cheaper.
	const keys = {
		KeyA: 'a',
		KeyW: { dead: 'ring' },
		KeyE: 'x',
		KeyJ: 'ab'
	};
	const layout = { ...layoutOf(keys), dead: { ring: { x: 'b' } } };
	const used = (weights, text) => {
		const engine = engineOf(weights);
		return engine.typingPlan(layout, engine.ngramsFromText(text), { keyboard: KEYBOARD }).chords;
	};
	assert.deepEqual(used({ roll3_in: 1 }, 'abx'), []);
	assert.deepEqual(used({ roll3_in: 1, dead_key_usage: 2.999 }, 'abx'), []);
	assert.deepEqual(used({ roll3_in: 1, dead_key_usage: 3.001 }, 'abx'), ['ab']);
});

check('outputs of one character twice, of three characters or absent are left out', () => {
	const engine = engineOf({ distance: 1 });
	const keys = { KeyQ: 'a', KeyW: 'b', KeyE: 'c', KeyA: 'aa', KeyS: 'abc', KeyD: 'ba', KeyF: 'ab' };
	// Every output is on a home key (no travel) and every letter one row up.
	assert.deepEqual(chordsUsed(engine, keys, 'aab\nabc'), ['ab']);
});

check('outputs that cannot be used are not, even alone on the layout', () => {
	const engine = engineOf({ distance: 1 });
	const letters = { KeyQ: 'a', KeyW: 'b' };
	assert.deepEqual(chordsUsed(engine, { ...letters, KeyA: 'aa' }, 'aab'), []);
	assert.deepEqual(chordsUsed(engine, { ...letters, KeyA: 'ba' }, 'aab'), []);
	// Not even when it is the only way to type its characters.
	assert.deepEqual(chordsUsed(engine, { KeyQ: 'a', KeyA: 'cb' }, 'aab'), []);
});

check('Shift and a dead key cost an output once per character', () => {
	// The taps are the SFB of 200 above; « ab » on Shift, or behind a dead key
	// typed by the other hand, costs 100 × the weight × its two characters.
	const engine = engineOf({ sfb: 1 });
	const taps = { KeyE: 'a', KeyD: 'b' };
	const shifted = { ...layoutOf({ ...taps, KeyJ: [null, 'ab', null, null] }) };
	const composed = {
		...layoutOf({ ...taps, KeyR: { dead: 'ring' }, KeyU: 'o' }),
		dead: { ring: { o: 'ab' } }
	};
	for (const [layout, id] of [
		[shifted, 'modifier_usage'],
		[composed, 'dead_key_usage']
	]) {
		const at = (weight) =>
			engine.typingPlan(layout, engine.ngramsFromText('ab'), {
				keyboard: KEYBOARD,
				weights: { [id]: weight }
			}).chords;
		assert.deepEqual(at(0.999), ['ab'], id);
		assert.deepEqual(at(1.001), [], id);
	}
});

check('an output whose characters have no key of their own is used', () => {
	const engine = engineOf({ distance: 1 });
	const keys = { KeyA: 'a', KeyT: 'ab', KeyC: 'c' };
	assert.deepEqual(chordsUsed(engine, keys, 'abc'), ['ab']);
	assert.deepEqual(chordsUsed(engine, { ...keys, KeyT: 'ba' }, 'bac'), ['ba']);
});

check('of two outputs that overlap, the one that saves the most stays', () => {
	const engine = engineOf({ distance: 1 });
	// Travel: a 0, b 19.05 mm, c 38.1 mm, the outputs 0. « ab » saves 19.05 a
	// time and « bc » 57.15.
	const keys = { KeyA: 'a', KeyR: 'b', Digit9: 'c', KeyJ: 'ab', KeyK: 'bc' };
	const lines = (ab, bc) => `${'ab\n'.repeat(ab)}${'bc\n'.repeat(bc)}`;
	// 4 × 19.05 = 76.2 against 57.15, then 2 × 19.05 = 38.1.
	assert.deepEqual(chordsUsed(engine, keys, lines(4, 1)), ['ab']);
	assert.deepEqual(chordsUsed(engine, keys, lines(2, 1)), ['bc']);
});

check('what an output saves is the taps less its own cost', () => {
	const engine = engineOf({ distance: 1 });
	// Travel: a 0, b 38.1 mm, c 19.05 mm. « ab » on the home row saves 38.1 mm;
	// « bc », whose taps cost 57.15 mm, is itself 38.1 mm away and saves 19.05.
	const keys = { KeyA: 'a', Digit4: 'b', KeyI: 'c', KeyJ: 'ab', Digit7: 'bc' };
	assert.deepEqual(chordsUsed(engine, keys, 'ab\nbc'), ['ab']);
	assert.deepEqual(chordsUsed(engine, { ...keys, KeyJ: null }, 'ab\nbc'), ['bc']);
});

check('an output that must be used comes before one that saves travel', () => {
	const engine = engineOf({ distance: 1 });
	// « d » has no key: « bd » is its only way, whatever « ab » saves.
	const keys = { KeyA: 'a', KeyR: 'b', KeyJ: 'ab', KeyK: 'bd' };
	assert.deepEqual(chordsUsed(engine, keys, 'ab\nab\nab\nbd'), ['bd']);
	const mirrored = { KeyA: 'a', KeyR: 'b', KeyJ: 'ba', KeyK: 'db' };
	assert.deepEqual(chordsUsed(engine, mirrored, 'ba\nba\nba\ndb'), ['db']);
});

check('outputs that share a first or a last character are all used', () => {
	const engine = engineOf({ distance: 1 });
	const shared = { KeyR: 'a', KeyU: 'b', KeyI: 'c' };
	assert.deepEqual(chordsUsed(engine, { ...shared, KeyJ: 'ab', KeyK: 'ac' }, 'ab\nab\nac'), [
		'ab',
		'ac'
	]);
	assert.deepEqual(chordsUsed(engine, { ...shared, KeyJ: 'bc', KeyK: 'ac' }, 'bc\nac\nac'), [
		'ac',
		'bc'
	]);
});

check('of two that overlap and save as much, the first in the alphabet stays', () => {
	const engine = engineOf({ distance: 1 });
	const letters = { KeyR: 'a', KeyU: 'b', KeyI: 'c' };
	// Whatever the order the layout lists its keys in; without own keys too.
	for (const extra of [letters, {}])
		for (const outputs of [
			{ KeyJ: 'ab', KeyK: 'bc', KeyL: 'ca' },
			{ KeyJ: 'ca', KeyK: 'bc', KeyL: 'ab' },
			{ KeyJ: 'bc', KeyK: 'ab', KeyL: 'ca' }
		])
			assert.deepEqual(
				chordsUsed(engine, { ...extra, ...outputs }, 'ab\nbc\nca'),
				['ab'],
				JSON.stringify(outputs)
			);
});

check('the fixed path uses no output of two characters', () => {
	const engine = engineOf({ distance: 1 });
	const keys = { KeyR: 'a', KeyU: 'b', KeyJ: 'ab' };
	assert.deepEqual(chordsUsed(engine, keys, 'ab', { typing: 'fixed' }), []);
});

// ==================================
// ======= 2/ Counts it knows =======
// ==================================

// Two outputs on home keys, every letter one row up or down.
const PAIR_KEYS = {
	KeyQ: 'q',
	KeyU: 'u',
	KeyE: 'e',
	KeyR: 'r',
	KeyC: 'a',
	KeyM: 'b',
	KeyV: 'c',
	KeyS: ['s', 'S', null, null],
	KeyT: 't',
	KeyF: 'qu',
	KeyJ: 'er',
	Space: ' '
};

check('an output counts as one private character typed by its key', () => {
	const engine = engineOf({ distance: 1 });
	// « qu » stands between « a » and « c » alone, and no other « u » comes
	// before « c »: no n-gram needs a fourth character.
	const text = 'aquc e\naquc e\nbu ab\nq au';
	const own = layoutOf({ ...PAIR_KEYS, KeyJ: null, KeyE: 'x' });
	const single = layoutOf({ ...PAIR_KEYS, KeyJ: null, KeyE: 'x', KeyF: PRIVATE });
	const replaced = engine.ngramsFromText(text.replaceAll('qu', PRIVATE));
	const actual = stream(engine, own, engine.ngramsFromText(text));
	const expected = stream(engine, single, replaced);
	for (const part of ['presses', 'bigrams', 'trigrams'])
		sameCounts(actual[part], expected[part], part);
});

// =======================================
// ======= 3/ The fourth character =======
// =======================================

const outputs = (text) => {
	const engine = engineOf({ distance: 1 });
	return stream(engine, layoutOf(PAIR_KEYS), engine.ngramsFromText(text));
};

check('the first character of a triple is the end of an output for its share', () => {
	// Two « qua » of three « ua »: 2 / 3 of « uab » (2) and of « uac » (1).
	const { trigrams, bigrams } = outputs('quab\nquab\nuac');
	sameCounts(bigrams, { 'KeyF KeyC': 2, 'KeyU KeyC': 1, 'KeyC KeyM': 2, 'KeyC KeyV': 1 });
	sameCounts(trigrams, {
		'KeyF KeyC KeyM': 4 / 3,
		'KeyU KeyC KeyM': 2 / 3,
		'KeyF KeyC KeyV': 2 / 3,
		'KeyU KeyC KeyV': 1 / 3
	});
});

check('the last character of a triple is the start of an output for its share', () => {
	const { trigrams, bigrams } = outputs('baqu\nbaqu\ncaq');
	sameCounts(bigrams, { 'KeyC KeyF': 2, 'KeyC KeyQ': 1, 'KeyM KeyC': 2, 'KeyV KeyC': 1 });
	sameCounts(trigrams, {
		'KeyM KeyC KeyF': 4 / 3,
		'KeyM KeyC KeyQ': 2 / 3,
		'KeyV KeyC KeyF': 2 / 3,
		'KeyV KeyC KeyQ': 1 / 3
	});
});

check('a triple over an output joins the characters around it', () => {
	// « qu » three times: after a (2) or c (1), before b (2) or r (1).
	const { trigrams } = outputs('aqub\naqub\ncqur');
	sameCounts(trigrams, {
		'KeyC KeyF KeyM': 4 / 3,
		'KeyC KeyF KeyR': 2 / 3,
		'KeyV KeyF KeyM': 2 / 3,
		'KeyV KeyF KeyR': 1 / 3
	});
});

check('two outputs side by side share their pair and the triples around', () => {
	// « ue » twice, once after a q: half its « er » (all of them) follow « qu ».
	const before = outputs('querb\nuerb');
	sameCounts(before.presses, { KeyF: 1, KeyU: 1, KeyJ: 2, KeyM: 2 });
	sameCounts(before.bigrams, { 'KeyF KeyJ': 1, 'KeyU KeyJ': 1, 'KeyJ KeyM': 2 });
	sameCounts(before.trigrams, { 'KeyF KeyJ KeyM': 1, 'KeyU KeyJ KeyM': 1 });
	// « rq » twice, once before a u.
	const after = outputs('berqu\nberq');
	sameCounts(after.presses, { KeyJ: 2, KeyF: 1, KeyQ: 1, KeyM: 2 });
	sameCounts(after.bigrams, { 'KeyJ KeyF': 1, 'KeyJ KeyQ': 1, 'KeyM KeyJ': 2 });
	sameCounts(after.trigrams, { 'KeyM KeyJ KeyF': 1, 'KeyM KeyJ KeyQ': 1 });
});

check('two outputs of one last or first character share it', () => {
	const engine = engineOf({ distance: 1 });
	const count = (keys, text) =>
		stream(engine, layoutOf({ KeyC: 'a', KeyM: 'b', ...keys }), engine.ngramsFromText(text));
	// « ua » four times: after q twice, after o once, alone once.
	const ends = count(
		{ KeyQ: 'q', KeyO: 'o', KeyU: 'u', KeyF: 'qu', KeyJ: 'ou' },
		'qua\nqua\noua\nuab'
	);
	sameCounts(ends.presses, { KeyF: 2, KeyJ: 1, KeyU: 1, KeyC: 4, KeyM: 1 });
	sameCounts(ends.bigrams, { 'KeyF KeyC': 2, 'KeyJ KeyC': 1, 'KeyU KeyC': 1, 'KeyC KeyM': 1 });
	sameCounts(ends.trigrams, {
		'KeyF KeyC KeyM': 1 / 2,
		'KeyJ KeyC KeyM': 1 / 4,
		'KeyU KeyC KeyM': 1 / 4
	});
	// « aq » four times: before u twice, before o once, alone once.
	const starts = count(
		{ KeyQ: 'q', KeyO: 'o', KeyU: 'u', KeyF: 'qu', KeyJ: 'qo' },
		'aqu\naqu\naqo\nbaq'
	);
	sameCounts(starts.presses, { KeyF: 2, KeyJ: 1, KeyQ: 1, KeyC: 4, KeyM: 1 });
	sameCounts(starts.bigrams, { 'KeyC KeyF': 2, 'KeyC KeyJ': 1, 'KeyC KeyQ': 1, 'KeyM KeyC': 1 });
	sameCounts(starts.trigrams, {
		'KeyM KeyC KeyF': 1 / 2,
		'KeyM KeyC KeyJ': 1 / 4,
		'KeyM KeyC KeyQ': 1 / 4
	});
});

check('a character its outputs type everywhere is no choice left', () => {
	// « q » has two ways, and every « q » of the text is typed by « qu ».
	const engine = engineOf({ distance: 1 });
	const layout = layoutOf({ ...PAIR_KEYS, KeyP: 'q' });
	const { typing } = engine.measure(layout, engine.ngramsFromText('aqua'), {
		keyboard: KEYBOARD
	});
	assert.equal(typing.alternatives, 0);
	assert.deepEqual(Object.keys(typing.paths), ['qu']);
	assert.deepEqual(typing.chords, { qu: 1 });
});

// ==============================
// ======= 4/ Cut tables ========
// ==============================

check('a cut table gives no output more than the pair holds', () => {
	const engine = engineOf({ distance: 1 });
	const keys = {
		KeyQ: 'q',
		KeyO: 'o',
		KeyU: 'u',
		KeyC: 'a',
		KeyI: 'i',
		KeyF: 'qu',
		KeyJ: 'ou',
		KeyK: 'ia'
	};
	// The triples « qua » (5) and « oua » (4) are more than the pair « ua » (6):
	// 5 go to « qu », the 1 left to « ou », none to a plain u. The characters
	// q and u stand fewer times than their pairs: none is left alone.
	const left = stream(engine, layoutOf(keys), {
		chars: { q: 2, o: 4, u: 6, a: 6 },
		bigrams: { qu: 5, ou: 4, ua: 6 },
		trigrams: { qua: 5, oua: 4 }
	});
	sameCounts(left.presses, { KeyF: 5, KeyJ: 4, KeyC: 6 });
	sameCounts(left.bigrams, { 'KeyF KeyC': 5, 'KeyJ KeyC': 1 });
	// The mirror: « aqu » (5) and « aqo » (4) for 6 « aq ».
	const right = stream(engine, layoutOf({ ...keys, KeyJ: 'qo' }), {
		chars: { q: 6, o: 4, u: 2, a: 6 },
		bigrams: { qu: 5, qo: 4, aq: 6 },
		trigrams: { aqu: 5, aqo: 4 }
	});
	sameCounts(right.presses, { KeyF: 5, KeyJ: 4, KeyC: 6 });
	sameCounts(right.bigrams, { 'KeyC KeyF': 5, 'KeyC KeyJ': 1 });
});

check('a triple whose pair was cut keeps its plain characters', () => {
	const engine = engineOf({ distance: 1 });
	// « ua » and « aq » are missing from the pairs: no share can be read, so
	// « uab » and « baq » are typed as they stand.
	const { trigrams } = stream(engine, layoutOf(PAIR_KEYS), {
		chars: { q: 2, u: 2, a: 2, b: 2 },
		bigrams: { qu: 1 },
		trigrams: { uab: 3, baq: 2, qua: 1 }
	});
	sameCounts(trigrams, { 'KeyU KeyC KeyM': 3, 'KeyM KeyC KeyQ': 2 });
});

check('two layouts on one table keep the outputs of each', () => {
	const engine = engineOf({ distance: 1 });
	const text = 'querb\nuerb\nquab';
	const shared = engine.prepareNgrams(engine.ngramsFromText(text));
	const variants = [
		PAIR_KEYS,
		{ ...PAIR_KEYS, KeyJ: null },
		{ ...PAIR_KEYS, KeyF: null },
		{ ...PAIR_KEYS, KeyF: 'er', KeyJ: 'qu' }
	];
	for (const keys of variants.concat(variants)) {
		const alone = stream(engineOf({ distance: 1 }), layoutOf(keys), engine.ngramsFromText(text));
		assert.deepEqual(stream(engine, layoutOf(keys), shared), alone);
	}
});
