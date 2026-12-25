// packages/analysis/analyzer/tests/common/unit/planner/context_keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Repeat and Magic Keys in the Typing Plan
 * DESCRIPTION:
 * A repeat or magic key types a character only after the text that makes it do
 * so, and the plan takes it there when the whole path costs less
 * (the layout analysis document, « Repeat and magic keys »). The layouts
 * here have a few keys and the weights are set to 0 but one or two, so the
 * weight at which the key stops being worth it is worked by hand.
 *
 * WHAT IS CHECKED:
 * 1. Break-even: for each cost of a press (pinky, outer column, home row,
 *    travel, access weights), the magic key is used under the weight where it
 *    costs as much as the character's own key, and not over it.
 * 2. Whole path: two such keys in a row on one finger are kept only when what
 *    they save is more than the SFB they make together.
 * 3. Texts: a rule that types a text is taken whatever the points say, and
 *    stays when the characters are given up.
 * 4. Room: a character keeps its own ways first and four ways in all.
 * 5. A trial's compiled ways hold characters alone, whatever the plan adds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createChecks } = require('../lib/layout_analysis_modules.cjs');
const {
	at,
	engineOf,
	layoutOf: plainLayoutOf,
	plainTravel
} = require('../lib/analysis_planner_reference.cjs');

const check = createChecks('planner: context_keys');

const KEYBOARD = 'ortho';
// How far on each side of a break-even weight the plan is read.
const GAP = 1e-6;
const FLOAT_TOLERANCE = 1e-9;

/**
 * A layout with repeat or magic keys.
 * @param {object} keys - As layoutOf().
 * @param {object} context - Code → actions, one per level.
 * @param {object} [magic] - The magic tables.
 * @returns {object} The layout.
 */
function layoutOf(keys, context, magic) {
	const empty = Object.fromEntries(Object.keys(context).map((code) => [code, null]));
	return plainLayoutOf({ ...empty, ...keys }, magic ? { context, magic } : { context });
}

/** A magic table of the given rules, « ed » meaning « d » typed after « e ». */
const tableOf = (...rules) => ({
	rules: rules.map((rule) => ({ after: rule.slice(0, -1), types: rule.slice(-1) }))
});

/** How often each character of a text is typed by a repeat or magic key. */
function keyUses(engine, layout, text, options) {
	const { typing } = engine.measure(layout, engine.ngramsFromText(text), {
		keyboard: KEYBOARD,
		...options
	});
	const uses = {};
	for (const [char, rows] of Object.entries(typing.paths))
		for (const { kind, count } of rows)
			if (kind === 'magic' || kind === 'repeat') uses[char] = (uses[char] || 0) + count;
	return uses;
}

// ==========================
// ======= 1/ Break-even ====
// ==========================

/**
 * Checks that « d » after « e » is typed by the magic key when the access
 * weight is under the break-even one, and by its own key over it.
 */
function breaksEvenAt(weights, keys, magicLevel, access, even) {
	const layout = layoutOf(
		{ KeyK: 'e', ...keys },
		{ KeyF: at(magicLevel, { magic: 'm' }) },
		{ m: tableOf('ed') }
	);
	const engine = engineOf(weights);
	const used = (value) => keyUses(engine, layout, 'ed\nd', { weights: { [access]: value } });
	assert.deepEqual(used(even - GAP), { d: 1 }, `under ${even}`);
	assert.deepEqual(used(even + GAP), {}, `over ${even}`);
}

check('a key on a pinky costs the pinky load, of either hand', () => {
	for (const code of ['KeyQ', 'KeyP'])
		breaksEvenAt({ pinky_load: 0.7 }, { [code]: 'd' }, 2, 'altgr_usage', 0.7);
});

check('a key on the outer column costs its weight', () => {
	breaksEvenAt({ outer_column: 0.7 }, { BracketRight: 'd' }, 2, 'altgr_usage', 0.7);
});

check('a magic key on the home row earns the home row', () => {
	breaksEvenAt({ home_row: 0.7 }, { KeyT: 'd' }, 2, 'altgr_usage', 0.7);
});

check('a key off the home position costs its travel, Shift its own', () => {
	const ortho = engineOf({}).keyboard(KEYBOARD);
	const reach = (code) => ortho.reach[ortho.index.get(code)];
	// « d » on Equal, two keys and one row away from the right pinky's; the magic
	// key on the index's home key with the other hand's Shift. A pinky's travel
	// weighs 1.7 times an index's (the default grades).
	const even = (1.7 * (reach('Equal') - reach('ShiftRight'))) / 100;
	breaksEvenAt({ distance: 1 }, { Equal: 'd' }, 1, 'modifier_usage', even);
});

check('fingers of one travel weight cost the plain travel, on a fractional table too', () => {
	const engine = engineOf({ distance: 1 }, plainTravel);
	const { reach, index } = engine.keyboard(KEYBOARD);
	const layout = layoutOf(
		{ KeyK: 'e', Equal: 'd' },
		{ KeyF: at(1, { magic: 'm' }) },
		{ m: tableOf('ed') }
	);
	// As above without the pinky's factor; a blend's table holds such counts.
	const even = (reach[index.get('Equal')] - reach[index.get('ShiftRight')]) / 100;
	for (const count of [1, 0.1]) {
		const ngrams = { chars: { e: count, d: count }, bigrams: { ed: count }, trigrams: {} };
		const kinds = (value) =>
			(
				engine.measure(layout, ngrams, {
					keyboard: KEYBOARD,
					weights: { modifier_usage: value }
				}).typing.paths.d || []
			).map((row) => row.kind);
		assert.deepEqual(kinds(even - GAP), ['magic'], `${count} under ${even}`);
		assert.deepEqual(kinds(even + GAP), [], `${count} over ${even}`);
	}
});

check('a thumb on the home row earns nothing', () => {
	// « d » is a thumb's with Shift, the magic key is on the top row: neither
	// earns the home row, so « d » costs its Shift alone.
	const thumbs = [
		{ keyboard: 'ortho', keys: { Space: [' ', 'd', null, null] } },
		{ keyboard: 'corne', keys: { Convert: at(1, 'd') } }
	];
	for (const { keyboard, keys } of thumbs) {
		const layout = layoutOf(
			{ KeyI: 'e', ...keys },
			{ KeyR: at(0, { magic: 'm' }) },
			{ m: tableOf('ed') }
		);
		const uses = keyUses(engineOf({ home_row: 1 }), layout, 'ed\nd', {
			keyboard,
			weights: { modifier_usage: 0.5 }
		});
		assert.deepEqual(uses, { d: 1 }, keyboard);
	}
});

check('the key types a character of a text nothing else is typed of', () => {
	// « e » has no key: without the magic key nothing is typed, at no cost; its
	// home row key earns points, so the path with it costs less.
	const layout = layoutOf({}, { KeyF: at(0, { magic: 'm' }) }, { m: tableOf('ed') });
	assert.deepEqual(keyUses(engineOf({ home_row: 1 }, plainTravel), layout, 'ed'), { d: 1 });
});

check('a corpus without the text before the key is typed without it', () => {
	const engine = engineOf({ pinky_load: 1 });
	const keys = { KeyK: 'e', KeyQ: 'd', KeyR: at(1, 'd') };
	const layout = layoutOf(keys, { KeyF: at(0, { magic: 'm' }) }, { m: tableOf('ed') });
	const plain = { ...layout };
	delete plain.context;
	delete plain.magic;
	const ngrams = engine.ngramsFromText('de\nd');
	const [mine, theirs] = [layout, plain].map(
		(l) => engine.measure(l, ngrams, { keyboard: KEYBOARD }).typing
	);
	assert.deepEqual(mine, theirs);
});

check('each access weight is a cost of the whole path', () => {
	const uses = (own, dead, weights) => {
		const layout = {
			...layoutOf({ KeyK: 'e', ...own }, { KeyF: at(0, { magic: 'm' }) }, { m: tableOf('ed') }),
			dead
		};
		return keyUses(engineOf({ sfb: 0 }), layout, 'ed\nd', { weights });
	};
	// The magic key types « d » for nothing; its own way costs one weight.
	assert.deepEqual(uses({ KeyR: at(1, 'd') }, {}, { modifier_usage: 0.1 }), { d: 1 });
	assert.deepEqual(uses({ KeyR: at(2, 'd') }, {}, { altgr_usage: 0.1 }), { d: 1 });
	const ring = { ring: { e: 'd' } };
	assert.deepEqual(uses({ KeyR: { dead: 'ring' } }, ring, { dead_key_usage: 0.1 }), { d: 1 });
	// At the same cost the character's own way, the earlier, stays.
	assert.deepEqual(uses({ KeyR: at(1, 'd') }, {}, { modifier_usage: 0 }), {});
});

check('a held key on the home row earns nothing', () => {
	// A hand whose pinkies rest on the bottom row has Shift on its home row.
	// « d » is typed on the top row with Shift, the magic key is on the top row
	// too: Shift earns no home row, so « d » costs its modifier alone.
	const profile = { id: 'low', name: 'low', home: { lp: 'KeyZ', rp: 'Slash' } };
	const layout = layoutOf(
		{ KeyI: 'e', KeyR: at(1, 'd') },
		{ KeyT: at(0, { magic: 'm' }) },
		{ m: tableOf('ed') }
	);
	const uses = keyUses(engineOf({ home_row: 1 }), layout, 'ed\nd', {
		profile,
		weights: { modifier_usage: 0.5 }
	});
	assert.deepEqual(uses, { d: 1 });
});

// ==============================
// ======= 2/ Whole path ========
// ==============================

// b and c on the pinkies; the keys that type them after « a » and after « b »
// are both the left index's. N / B = 3 / 2 in « abc ».
const TWO_KEYS = {
	keys: { KeyK: 'a', KeyQ: 'b', KeyP: 'c' },
	context: { KeyR: at(0, { magic: 'first' }), KeyV: at(0, { magic: 'second' }) },
	magic: { first: tableOf('ab'), second: tableOf('bc') }
};
// The two keys save 2 × 100 × pinky_load and make an SFB of two rows: 100 ×
// its grade × 3 / 2 × sfb.
const SFB_TWO_ROWS = 2;
const WHOLE_EVEN = (SFB_TWO_ROWS * 3) / 2 / 2;

check('two keys in a row on one finger are kept when they save more than their SFB', () => {
	const uses = (pinky) => {
		const layout = layoutOf(TWO_KEYS.keys, TWO_KEYS.context, TWO_KEYS.magic);
		return keyUses(engineOf({ sfb: 1, pinky_load: pinky }), layout, 'abc');
	};
	assert.deepEqual(uses(WHOLE_EVEN + GAP), { b: 1, c: 1 });
	assert.deepEqual(uses(WHOLE_EVEN), {});
	assert.deepEqual(uses(WHOLE_EVEN - GAP), {});
});

check('the path given up is the one of the layout without its keys', () => {
	const engine = engineOf({ sfb: 1, pinky_load: WHOLE_EVEN - GAP });
	const ngrams = engine.ngramsFromText('abc\nabc\ncba');
	const layout = layoutOf(TWO_KEYS.keys, TWO_KEYS.context, TWO_KEYS.magic);
	const plain = layoutOf(TWO_KEYS.keys, {}, undefined);
	delete plain.context;
	const [mine, theirs] = [layout, plain].map((l) =>
		engine.measure(l, ngrams, { keyboard: KEYBOARD })
	);
	assert.deepEqual(mine.metrics, theirs.metrics);
	assert.equal(mine.typing.cost, theirs.typing.cost);
	assert.equal(mine.typing.alternatives, 0);
});

// ========================
// ======= 3/ Texts =======
// ========================

check('a text a key types is taken whatever its points', () => {
	// The key is a pinky's and « x », « y » are free: only the points object.
	const layout = layoutOf(
		{ KeyK: 'a', KeyR: 'x', KeyU: 'y' },
		{ KeyQ: at(0, { magic: 'm' }) },
		{ m: { rules: [{ after: 'a', types: 'xy' }] } }
	);
	const engine = engineOf({ pinky_load: 1 });
	const found = engine.keyNgrams(layout, engine.ngramsFromText('axy\nxy'), { keyboard: KEYBOARD });
	const presses = (code) => found.presses[found.board.index.get(code)];
	assert.deepEqual(['KeyK', 'KeyQ', 'KeyR', 'KeyU'].map(presses), [1, 1, 1, 1]);
});

check('a text stays when the characters of the keys are given up', () => {
	const context = {
		...TWO_KEYS.context,
		KeyS: at(0, { magic: 'text' })
	};
	const magic = { ...TWO_KEYS.magic, text: { rules: [{ after: 'a', types: 'xy' }] } };
	const layout = layoutOf({ ...TWO_KEYS.keys, KeyI: 'x', KeyU: 'y' }, context, magic);
	// « abc » twice and « axy » twice: N / B = 12 / 8 as before.
	const uses = (pinky) => {
		const engine = engineOf({ sfb: 1, pinky_load: pinky });
		const found = engine.keyNgrams(layout, engine.ngramsFromText('abc\nabc\naxy\naxy'), {
			keyboard: KEYBOARD
		});
		const press = (code) => found.presses[found.board.index.get(code)];
		return ['KeyS', 'KeyI', 'KeyU', 'KeyR', 'KeyV', 'KeyQ', 'KeyP'].map(press);
	};
	assert.deepEqual(uses(2 * WHOLE_EVEN), [2, 0, 0, 2, 2, 0, 0]);
	assert.deepEqual(uses(WHOLE_EVEN / 2), [2, 0, 0, 0, 0, 2, 2]);
});

check('a text and an output of two characters are used side by side', () => {
	const layout = layoutOf(
		{ KeyT: 'a', KeyY: 'b', KeyI: 'x', KeyU: 'y', KeyJ: 'ab' },
		{ KeyS: at(0, { magic: 'm' }) },
		{ m: { rules: [{ after: 'b', types: 'xy' }] } }
	);
	const engine = engineOf({ distance: 1 });
	const found = engine.keyNgrams(layout, engine.ngramsFromText('abxy\nab\nbxy'), {
		keyboard: KEYBOARD
	});
	const press = (code) => found.presses[found.board.index.get(code)];
	// « ab » twice, « xy » after a « b » once with it and once alone.
	assert.equal(press('KeyJ'), 2);
	assert.equal(press('KeyT'), 0);
	assert.equal(press('KeyY'), 1);
});

check('the trace types the characters of a text on their own keys', () => {
	const layout = layoutOf(
		{ KeyK: 'a', KeyI: 'x', KeyU: 'y' },
		{ KeyS: at(0, { magic: 'm' }) },
		{ m: { rules: [{ after: 'a', types: 'xy' }] } }
	);
	const { chars } = engineOf({}).traceText(layout, 'axy', { keyboard: KEYBOARD });
	assert.deepEqual(
		chars.map(({ steps }) => steps.map(([code]) => code)),
		[['KeyK'], ['KeyI'], ['KeyU']]
	);
});

check('a text two keys type is typed by the cheaper one', () => {
	const magic = { m: { rules: [{ after: 'a', types: 'xy' }] } };
	const uses = (context) => {
		const engine = engineOf({});
		const layout = layoutOf({ KeyK: 'a', KeyI: 'x', KeyU: 'y' }, context, magic);
		const found = engine.keyNgrams(layout, engine.ngramsFromText('axy'), { keyboard: KEYBOARD });
		return ['KeyE', 'KeyR'].map((code) => found.presses[found.board.index.get(code)]);
	};
	const [base, held] = [at(0, { magic: 'm' }), at(2, { magic: 'm' })];
	assert.deepEqual(uses({ KeyE: base, KeyR: held }), [1, 0]);
	assert.deepEqual(uses({ KeyE: held, KeyR: base }), [0, 1]);
});

// =======================
// ======= 4/ Room =======
// =======================

/** The ways of « a » after « a » in « aa », as « kind:code », in the plan's order. */
function waysAfterItself(keys, context) {
	const engine = engineOf({ pinky_load: 1 });
	const layout = layoutOf(keys, context);
	const { ways, board } = engine.typingPlan(layout, engine.ngramsFromText('aa'), {
		keyboard: KEYBOARD
	});
	const token = Array.from(ways.keys()).find((key) => key !== 'a' && key.startsWith('a'));
	if (token === undefined) return null;
	return ways.get(token).map((way) => `${way.context || 'own'}:${board.codes[way.keys[0]]}`);
}

const REPEAT = { repeat: 1 };

check('the keys take the room the own ways leave, and one place at least', () => {
	const one = { KeyF: at(0, REPEAT) };
	const four = {
		KeyR: at(0, REPEAT),
		KeyF: at(1, REPEAT),
		KeyV: at(2, REPEAT),
		KeyG: at(3, REPEAT)
	};
	const own = (count) =>
		Object.fromEntries(
			['KeyQ', 'KeyA', 'KeyZ', 'KeyP'].slice(0, count).map((code, level) => [code, at(level, 'a')])
		);
	const ownWays = ['own:KeyQ', 'own:KeyA', 'own:KeyZ', 'own:KeyP'];
	const keyWays = ['repeat:KeyR', 'repeat:KeyF', 'repeat:KeyV', 'repeat:KeyG'];
	assert.deepEqual(waysAfterItself(own(1), one), [ownWays[0], 'repeat:KeyF']);
	assert.deepEqual(waysAfterItself(own(1), four), [ownWays[0], ...keyWays.slice(0, 3)]);
	assert.deepEqual(waysAfterItself(own(2), four), [...ownWays.slice(0, 2), ...keyWays.slice(0, 2)]);
	assert.deepEqual(waysAfterItself(own(3), four), [...ownWays.slice(0, 3), keyWays[0]]);
	// Four own ways: the dearest leaves its place to the best key.
	assert.deepEqual(waysAfterItself(own(4), four), [...ownWays.slice(0, 3), keyWays[0]]);
	assert.deepEqual(waysAfterItself(own(4), one), [...ownWays.slice(0, 3), 'repeat:KeyF']);
});

check("a key on the character's own key is no other way", () => {
	// Shift on KeyF repeats « a », which KeyF types alone.
	assert.equal(waysAfterItself({ KeyF: 'a' }, { KeyF: [null, REPEAT, null, null] }), null);
	assert.deepEqual(
		waysAfterItself({ KeyQ: 'a' }, { KeyQ: [null, REPEAT, null, null], KeyR: at(0, REPEAT) }),
		['own:KeyQ', 'repeat:KeyR']
	);
	const engine = engineOf({ pinky_load: 1 });
	const layout = layoutOf({ KeyQ: 'a' }, { KeyQ: [null, REPEAT, null, null], KeyR: at(0, REPEAT) });
	assert.deepEqual(keyUses(engine, layout, 'aa'), { a: 1 });
});

// ===================================
// ======= 5/ Shared compiles ========
// ===================================

check('the plan adds its tokens to maps of its own', () => {
	const engine = engineOf({ sfb: 1, pinky_load: 2 * WHOLE_EVEN });
	const magic = { ...TWO_KEYS.magic, text: { rules: [{ after: 'a', types: 'xy' }] } };
	const keys = { ...TWO_KEYS.keys, KeyI: 'x', KeyU: 'y' };
	for (const context of [
		TWO_KEYS.context,
		{ ...TWO_KEYS.context, KeyS: at(0, { magic: 'text' }) },
		{ KeyS: at(0, { magic: 'text' }) }
	]) {
		const layout = layoutOf(keys, context, magic);
		const ngrams = engine.ngramsFromText('abc\naxy');
		const session = engine.scoreSession(layout, ngrams, { keyboard: KEYBOARD });
		const { compiled } = session.trial(layout);
		assert.deepEqual(Array.from(compiled.ways.keys()).sort(), ['a', 'b', 'c', 'x', 'y']);
		assert.deepEqual(Array.from(compiled.best.keys()).sort(), ['a', 'b', 'c', 'x', 'y']);
	}
});

check('a text rule leaves the cost of the path to the points of its stream', () => {
	// « axy » typed a (KeyK) then the key on KeyQ: one pinky press, for the
	// three characters of the corpus: 100 / 3 points at a pinky load of 1.
	const layout = layoutOf(
		{ KeyK: 'a', KeyR: 'x', KeyU: 'y' },
		{ KeyQ: at(0, { magic: 'm' }) },
		{ m: { rules: [{ after: 'a', types: 'xy' }] } }
	);
	const engine = engineOf({ pinky_load: 1 });
	const { typing } = engine.measure(layout, engine.ngramsFromText('axy'), { keyboard: KEYBOARD });
	assert.ok(Math.abs(typing.cost - 100 / 3) <= FLOAT_TOLERANCE, `${typing.cost}`);
});
