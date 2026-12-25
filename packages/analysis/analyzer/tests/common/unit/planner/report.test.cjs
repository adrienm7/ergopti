// packages/analysis/analyzer/tests/common/unit/planner/report.test.cjs

/**
 * ==============================================================================
 * MODULE: Typing Report and Edges of the Choice
 * DESCRIPTION:
 * analyse() reports how a layout types a corpus: the ways of each character
 * with several, how often each was used, and the share of the characters typed
 * otherwise than their cheapest way alone (the layout analysis document,
 * « API » and « Ways of typing »). The layouts have a few keys and every count
 * is read off a text of one or two words.
 *
 * WHAT IS CHECKED:
 * 1. Rows: the kind of each way, its keys with their levels, its count, a
 *    repeat or magic key's after the character's own.
 * 2. Totals: `alternatives` and `changed`, for a choice of context, an output
 *    of two characters and a repeat key.
 * 3. Edges of the choice: a tie keeps the earlier way, an unknown token is
 *    refused by its name, a neighbour the layout cannot type is a missing side.
 * 4. A dead key closed by the space bar is a way of a character without
 *    another, and never an alternative.
 * 5. The switch of the alternation reward reaches the choice.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createChecks } = require('../lib/layout_analysis_modules.cjs');
const { at, engineOf, layoutOf } = require('../lib/analysis_planner_reference.cjs');

const check = createChecks('planner: report');

const KEYBOARD = 'ortho';
const FLOAT_TOLERANCE = 1e-9;

/** The typing report of a layout on a text. */
function report(engine, layout, text, options) {
	return engine.measure(layout, engine.ngramsFromText(text), { keyboard: KEYBOARD, ...options })
		.typing;
}

const near = (actual, expected) =>
	assert.ok(Math.abs(actual - expected) <= FLOAT_TOLERANCE, `${actual}, not ${expected}`);

// ======================
// ======= 1/ Rows ======
// ======================

// « i » types « x » cheapest directly, but KeyI is on the finger of KeyK, whose
// SFB costs more than any access weight here.
const SFB_ENGINE = engineOf({ sfb: 1 });

check('each way is a row of its kind, its keys and its count', () => {
	const kinds = {
		shift: [{ KeyR: at(1, 'x') }, [['KeyR', 'shift']], { modifier_usage: 0.1 }],
		altgr: [{ KeyR: at(2, 'x') }, [['KeyR', 'altgr']], { altgr_usage: 0.1 }],
		altgr_shift: [{ KeyR: at(3, 'x') }, [['KeyR', 'shift_altgr']], { altgr_usage: 0.1 }],
		dead: [
			{ KeyR: { dead: 'ring' }, KeyD: 'o' },
			[
				['KeyR', 'base'],
				['KeyD', 'base']
			],
			{ dead_key_usage: 0.1 }
		],
		dead_shift: [
			{ KeyR: { dead: 'ring' }, KeyD: at(1, 'o') },
			[
				['KeyR', 'base'],
				['KeyD', 'shift']
			],
			{ dead_key_usage: 0.1 }
		],
		direct: [{ KeyA: 'x' }, [['KeyA', 'base']], {}]
	};
	for (const [name, [keys, steps, weights]] of Object.entries(kinds)) {
		// After « k » (KeyK) « x » on KeyI is an SFB; alone it is typed there.
		const layout = layoutOf({ KeyK: 'k', KeyI: 'x', ...keys }, { dead: { ring: { o: 'x' } } });
		const { paths } = report(SFB_ENGINE, layout, 'kx\nkx\nx\nx\nx', { weights });
		const other = { kind: name.replace('_shift', ''), steps, count: 2 };
		const direct = { kind: 'direct', steps: [['KeyI', 'base']], count: 3 };
		// Of two direct keys, the lower key index comes first out of context.
		assert.deepEqual(paths, { x: [direct, other] }, name);
	}
});

check('only the characters of the corpus with several ways have rows', () => {
	const layout = layoutOf({ KeyK: 'k', KeyI: 'x', KeyR: at(1, 'x'), KeyT: 'z', KeyY: at(1, 'z') });
	const typing = report(SFB_ENGINE, layout, 'kx');
	assert.deepEqual(Object.keys(typing.paths), ['x']);
	assert.equal(typing.alternatives, 1);
	assert.equal(report(SFB_ENGINE, layout, 'kxz').alternatives, 2);
	// The fixed path has no choice to report.
	const fixed = report(SFB_ENGINE, layout, 'kx', { typing: 'fixed' });
	assert.deepEqual([fixed.paths, fixed.alternatives, fixed.changed], [{}, 0, 0]);
});

check('a character without a way of its own is no choice', () => {
	const layout = layoutOf({ KeyK: 'k', KeyI: 'x', KeyR: at(1, 'x') });
	const typing = report(SFB_ENGINE, layout, 'k?\nx?\nx');
	assert.deepEqual(Object.keys(typing.paths), ['x']);
	assert.deepEqual(typing.paths.x[0].count, 2);
});

// =========================
// ======= 2/ Totals =======
// =========================

check('changed is the share typed otherwise than the cheapest way', () => {
	const layout = layoutOf({ KeyK: 'k', KeyI: 'x', KeyR: at(1, 'x') });
	// Two « x » of five characters after a « k », one alone.
	near(report(SFB_ENGINE, layout, 'kx\nkx\nx').changed, 40);
	near(report(SFB_ENGINE, layout, 'x\nx\nxk').changed, 25);
	near(report(SFB_ENGINE, layout, 'x\nx').changed, 0);
});

check('an output of two characters is a chord, all its characters changed', () => {
	const layout = layoutOf({ KeyR: 'a', KeyU: 'b', KeyJ: 'ab', KeyD: 'c' });
	const engine = engineOf({ distance: 1 });
	const typing = report(engine, layout, 'abc\nab\ncc');
	assert.deepEqual(typing.chords, { ab: 2 });
	assert.deepEqual(typing.paths, {
		ab: [{ kind: 'chord', steps: [['KeyJ', 'base']], count: 2 }]
	});
	assert.equal(typing.alternatives, 0);
	// Four characters of seven.
	near(typing.changed, 400 / 7);
});

check('a chord with two keys keeps a row per key, and counts once in changed', () => {
	// « ab » is on KeyI (free alone) and on KeyR; after « k » KeyI is an SFB.
	// Its two taps stay an SFB (KeyE then KeyD).
	const layout = layoutOf({ KeyE: 'a', KeyD: 'b', KeyK: 'k', KeyI: 'ab', KeyR: at(1, 'ab') });
	const typing = report(SFB_ENGINE, layout, 'kab\nab\nab');
	assert.deepEqual(typing.chords, { ab: 3 });
	assert.deepEqual(typing.paths, {
		ab: [
			{ kind: 'chord', steps: [['KeyI', 'base']], count: 2 },
			{ kind: 'chord', steps: [['KeyR', 'shift']], count: 1 }
		]
	});
	assert.equal(typing.alternatives, 1);
	near(typing.changed, 600 / 7);
});

/** A layout whose KeyF repeats the last character, on a level. */
const repeating = (keys, level = 0) =>
	layoutOf({ ...keys, KeyF: at(level, null) }, { context: { KeyF: at(level, { repeat: 1 }) } });

check('a repeat key has the last row of its character and counts as changed', () => {
	// The second « x » of « xx » goes to the free key: a pinky's « x » costs.
	const engine = engineOf({ pinky_load: 1 });
	const typing = report(engine, repeating({ KeyQ: 'x', KeyK: 'k' }), 'xxk\nx\nkx');
	assert.deepEqual(typing.paths, {
		x: [
			{ kind: 'direct', steps: [['KeyQ', 'base']], count: 3 },
			{ kind: 'repeat', steps: [['KeyF', 'base']], count: 1 }
		]
	});
	assert.equal(typing.alternatives, 1);
	// One of six characters.
	near(typing.changed, 100 / 6);
});

check('a character of several ways and a repeat key has one entry', () => {
	// « x » on KeyI is an SFB after « k » (KeyK); Shift costs 0.1 a character.
	const layout = repeating({ KeyK: 'k', KeyI: 'x', KeyR: at(1, 'x') });
	const engine = engineOf({ sfb: 1, home_row: 0.2 });
	const typing = report(engine, layout, 'kx\nxx\nx', { weights: { modifier_usage: 0.1 } });
	assert.deepEqual(typing.paths, {
		x: [
			{ kind: 'direct', steps: [['KeyI', 'base']], count: 2 },
			{ kind: 'shift', steps: [['KeyR', 'shift']], count: 1 },
			{ kind: 'repeat', steps: [['KeyF', 'base']], count: 1 }
		]
	});
	assert.equal(typing.alternatives, 1);
	// The Shift one and the repeated one, of five characters.
	near(typing.changed, 40);
});

check('a character only its repeat key types is changed there', () => {
	// « x » has no key of its own: the magic key alone types it after « k ».
	const layout = layoutOf(
		{ KeyK: 'k', KeyF: at(0, null) },
		{
			context: { KeyF: at(0, { magic: 'm' }) },
			magic: { m: { rules: [{ after: 'k', types: 'x' }] } }
		}
	);
	// Its home key earns points, so the path that uses it costs less.
	const typing = report(engineOf({ home_row: 1 }), layout, 'kx\nkx\nx');
	assert.deepEqual(typing.paths, {
		x: [{ kind: 'magic', steps: [['KeyF', 'base']], count: 2 }]
	});
	assert.equal(typing.alternatives, 0);
	// « x » alone is not typed: two of the four characters typed.
	near(typing.changed, 50);
});

/** A layout of keys with magic keys on KeyF (base) and KeyD (AltGr). */
const withMagic = (keys, first, second) =>
	layoutOf(
		{ ...keys, KeyF: null, KeyD: null },
		{
			context: { KeyF: at(0, { magic: 'first' }), KeyD: at(2, { magic: 'second' }) },
			magic: { first: { rules: first }, second: { rules: second } }
		}
	);

check('only the uses of the magic key count as changed', () => {
	// « x » costs 50 on KeyQ (pinky); the magic key costs nothing, but an SFB
	// before « c » (KeyR). N / B = 5 / 3.
	const layout = withMagic(
		{ KeyK: 'k', KeyQ: 'x', KeyR: 'c' },
		[{ after: 'k', types: 'x' }],
		[{ after: 'c', types: 'c' }]
	);
	const typing = report(engineOf({ sfb: 1, pinky_load: 0.5 }), layout, 'kx\nkxc');
	assert.deepEqual(typing.paths, {
		x: [
			{ kind: 'direct', steps: [['KeyQ', 'base']], count: 1 },
			{ kind: 'magic', steps: [['KeyF', 'base']], count: 1 }
		]
	});
	near(typing.changed, 20);
});

check('a character the same key types in two contexts has one row', () => {
	// After « a » both keys type « x », after « k » the first alone.
	const [afterK, afterA] = ['k', 'a'].map((after) => ({ after, types: 'x' }));
	const layout = withMagic({ KeyK: 'k', KeyU: 'a', KeyQ: 'x' }, [afterK, afterA], [afterA]);
	const typing = report(engineOf({ pinky_load: 1 }), layout, 'kx\nax\nax');
	assert.deepEqual(typing.paths, {
		x: [{ kind: 'magic', steps: [['KeyF', 'base']], count: 3 }]
	});
	assert.equal(typing.alternatives, 1);
	near(typing.changed, 50);
	// Without a key of its own, every « x » is one typed by those keys.
	const only = withMagic({ KeyK: 'k', KeyU: 'a' }, [afterA], [afterA]);
	near(report(engineOf({ home_row: 1 }), only, 'ax').changed, 50);
});

check('a plain form typed for a character the layout lacks is a substitution', () => {
	// « ’ » is typed as « ' » (a pinky's), and by the magic key after « k ».
	const layout = withMagic(
		{ KeyK: 'k', KeyQ: "'" },
		[{ after: 'k', types: '’' }],
		[{ after: 'c', types: 'c' }]
	);
	assert.deepEqual(report(engineOf({ pinky_load: 1 }), layout, 'k’\n’').paths, {
		'’': [
			{ kind: 'substitution', steps: [['KeyQ', 'base']], count: 1 },
			{ kind: 'magic', steps: [['KeyF', 'base']], count: 1 }
		]
	});
});

check('a text a magic key types is no character: no row and no change', () => {
	const layout = layoutOf(
		{ KeyK: 'k', KeyU: 'x', KeyI: 'y', KeyF: at(0, null), KeyD: at(1, null) },
		{
			context: { KeyF: at(0, { magic: 'm' }), KeyD: at(1, { magic: 'm' }) },
			magic: { m: { rules: [{ after: 'k', types: 'xy' }] } }
		}
	);
	const typing = report(engineOf({ sfb: 1 }), layout, 'kxy\nkxy\nx');
	assert.deepEqual([typing.paths, typing.chords, typing.changed], [{}, {}, 0]);
});

check('a text beside a character of the same keys leaves the character its rows', () => {
	// Two keys type « xy » after « k » and « z » after « u »; « z » is a pinky's.
	const magic = {
		m: {
			rules: [
				{ after: 'k', types: 'xy' },
				{ after: 'u', types: 'z' }
			]
		}
	};
	const layout = layoutOf(
		{ KeyK: 'k', KeyU: 'u', KeyO: 'x', KeyI: 'y', KeyQ: 'z', KeyF: at(0, null), KeyD: at(2, null) },
		{ context: { KeyF: at(0, { magic: 'm' }), KeyD: at(2, { magic: 'm' }) }, magic }
	);
	const typing = report(engineOf({ pinky_load: 1 }), layout, 'kxy\nkxy\nuz');
	assert.deepEqual(typing.paths, {
		z: [{ kind: 'magic', steps: [['KeyF', 'base']], count: 1 }]
	});
});

// ==========================================
// ======= 3/ Edges of the choice ===========
// ==========================================

const planOf = (engine, layout, text, options) =>
	engine.typingPlan(layout, engine.ngramsFromText(text), { keyboard: KEYBOARD, ...options });

check('a tie keeps the earlier way, one that rounding breaks included', () => {
	const layout = layoutOf({ KeyK: 'k', KeyI: 'x', KeyR: at(1, 'x') });
	const choice = (weights, modifier) =>
		planOf(engineOf(weights), layout, 'kx', { weights: { modifier_usage: modifier } }).choose(
			'k',
			'x',
			null
		);
	// The SFB costs 100 × 0.3 × N / B = 60; Shift 100 × 0.6 = 60 (59.99… as floats).
	assert.equal(choice({ sfb: 0.3 }, 0.6), 0);
	assert.equal(choice({ sfb: 0.3 }, 0.599999), 1);
	// The gap grows with the costs: 1 part in 10^10 is a tie, 1 in 10^8 is not.
	const large = 3e6;
	assert.equal(choice({ sfb: large }, 2 * large * (1 - 1e-10)), 0);
	assert.equal(choice({ sfb: large }, 2 * large * (1 - 1e-8)), 1);
	// A billionth is the widest tie: « x » on the home row earns that, then more.
	const home = layoutOf({ KeyR: 'x', KeyF: 'x' });
	const earning = (points) =>
		planOf(engineOf({ home_row: points / 100 }), home, 'x').choose(null, 'x', null);
	assert.equal(earning(1e-9), 0);
	assert.equal(earning(1.001e-9), 1);
});

check('a token the corpus does not hold is refused by its name', () => {
	const layout = layoutOf({ KeyK: 'k', KeyI: 'x', KeyR: at(1, 'x') });
	const plan = planOf(SFB_ENGINE, layout, 'kx');
	const message = 'layout_analysis: "q" is not a token of the plan';
	assert.throws(() => plan.choose('q', 'x', null), { name: 'Error', message });
	assert.throws(() => plan.choose(null, 'x', 'q'), { name: 'Error', message });
});

check('a neighbour the layout cannot type is a missing side', () => {
	const layout = layoutOf({ KeyK: 'k', KeyI: 'x', KeyR: at(1, 'x') });
	const weights = { modifier_usage: 0.1 };
	const plan = planOf(SFB_ENGINE, layout, '?x?\nkxk', { weights });
	assert.equal(plan.choose('?', 'x', '?'), 0);
	assert.equal(plan.choose('k', 'x', '?'), 1);
	assert.equal(plan.choose('?', 'x', 'k'), 1);
	assert.equal(plan.choose(null, 'x', null), 0);
});

// ==========================================
// ======= 4/ A sign closed by the space ====
// ==========================================

check('a dead key closed by the space bar is no alternative', () => {
	const dead = { ring: { ' ': 'x', o: 'y' } };
	const keys = { KeyK: 'k', KeyR: { dead: 'ring' }, Space: ' ', KeyD: 'o', KeyU: 'y' };
	// Its only way: « x » behind the dead key.
	const only = planOf(SFB_ENGINE, layoutOf(keys, { dead }), 'kx');
	assert.equal(only.ways.get('x').length, 1);
	assert.equal(only.ways.get('x')[0].keys.length, 2);
	// Beside a key of its own, the SFB after « k » is typed as it stands.
	const beside = layoutOf({ ...keys, KeyI: 'x' }, { dead });
	assert.deepEqual(
		planOf(SFB_ENGINE, beside, 'kx')
			.ways.get('x')
			.map((way) => way.keys.length),
		[1]
	);
	assert.deepEqual(report(SFB_ENGINE, beside, 'kx').paths, {});
	// With a third way, that one is still a choice.
	const third = layoutOf({ ...keys, KeyI: 'x', KeyF: at(2, 'x') }, { dead });
	assert.deepEqual(report(SFB_ENGINE, third, 'kx', { weights: { altgr_usage: 0.1 } }).paths, {
		x: [{ kind: 'altgr', steps: [['KeyF', 'altgr']], count: 1 }]
	});
	// A dead key closed by a finger's key is one.
	assert.equal(planOf(SFB_ENGINE, beside, 'ky').ways.get('y').length, 2);
});

check('a sign closed by the space bar stays when it is the cheapest way alone', () => {
	const layout = layoutOf(
		{ KeyR: { dead: 'ring' }, KeyT: at(2, { dead: 'bar' }), Space: ' ', KeyD: 'o' },
		{ dead: { ring: { ' ': 'x' }, bar: { o: 'x' } } }
	);
	const keyCounts = planOf(SFB_ENGINE, layout, 'xo').ways.get('x');
	assert.deepEqual(
		keyCounts.map((way) => [way.keys.length, way.altgr]),
		[
			[2, 0],
			[2, 1]
		]
	);
});

check('the ways a trial compiled keep the sign closed by the space bar', () => {
	const layout = layoutOf(
		{ KeyR: { dead: 'ring' }, KeyI: 'x', Space: ' ' },
		{ dead: { ring: { ' ': 'x' } } }
	);
	const session = SFB_ENGINE.scoreSession(layout, SFB_ENGINE.ngramsFromText('x x'), {
		keyboard: KEYBOARD
	});
	const moved = layoutOf({ ...layout.rows, KeyI: null, KeyU: 'x' }, { dead: layout.dead });
	for (const tried of [layout, moved]) {
		const { compiled } = session.trial(tried);
		assert.deepEqual(
			compiled.ways.get('x').map((way) => way.keys.length),
			[1, 2]
		);
	}
});

check('a layout with an output of two characters alone is walked whole', () => {
	const keys = { KeyR: 'a', KeyU: 'b', KeyJ: 'ab', KeyD: 'c' };
	const engine = engineOf({ distance: 1 });
	const ngrams = engine.ngramsFromText('abc\ncc');
	const session = engine.scoreSession(layoutOf(keys), ngrams, { keyboard: KEYBOARD });
	const trial = session.trial(layoutOf({ ...keys, KeyD: null, KeyE: 'c' }));
	assert.deepEqual([trial.walk, trial.changed], ['whole', 1]);
	assert.deepEqual(trial.typing().chords, { ab: 1 });
});

check('without a pair in the corpus, the pairs inside a way cost nothing', () => {
	// « x » by Shift costs 100; behind the dead key it costs nothing but the
	// pair of its two keys, an SFB no pair of the corpus gives a weight to.
	const layout = layoutOf(
		{ KeyT: at(1, 'x'), KeyR: { dead: 'ring' }, KeyF: 'o' },
		{ dead: { ring: { o: 'x' } } }
	);
	const plan = planOf(SFB_ENGINE, layout, 'x\nx', { weights: { modifier_usage: 1 } });
	assert.equal(plan.choose(null, 'x', null), 1);
	// With pairs, the SFB costs 100 × N / B = 200.
	const paired = planOf(SFB_ENGINE, layout, 'xo', { weights: { modifier_usage: 1 } });
	assert.equal(paired.choose(null, 'x', null), 0);
});

check('each key a level holds is pressed once', () => {
	const levels = (hold) => [
		{ id: 'base' },
		{ id: 'shift', shift: true },
		{ id: 'mod3', hold: ['mod3'] },
		{ id: 'shift_mod3', shift: true, hold: ['mod3'] },
		{ id: 'both', hold }
	];
	const held = (code) => ({ for_left_hand: [code], for_right_hand: [code] });
	const modifiers = {
		mod3: { label: 'Mod3', ...held('CapsLock') },
		mod4: { label: 'Mod4', ...held('AltRight') }
	};
	for (const hold of [
		['mod3', 'mod4'],
		['mod4', 'mod3']
	]) {
		const layout = {
			id: 'levels',
			name: 'levels',
			rows: {
				KeyK: ['k', null, null, null, null],
				KeyI: ['x', null, null, null, null],
				KeyR: [null, null, null, null, 'x']
			},
			levels: levels(hold),
			modifiers
		};
		// The SFB costs 100 × N / B = 200, one press of Caps Lock 100 × pinky_load.
		const choice = (pinky) =>
			planOf(engineOf({ sfb: 1, pinky_load: pinky }), layout, 'kx').choose('k', 'x', null);
		assert.equal(choice(1.999), 1, hold.join());
		assert.equal(choice(2.001), 0, hold.join());
	}
});

// =================================
// ======= 5/ Alternation switch ===
// =================================

check('the alternation counts for the choice only when it is rewarded', () => {
	// « x » between « d » and « f » (left hand): the right-hand key, dearer by
	// 0.1 of Shift, makes the trigram alternate.
	const layout = layoutOf({ KeyD: 'd', KeyF: 'f', KeyR: 'x', KeyU: at(1, 'x') });
	const choice = (rewarded) => {
		const engine = engineOf({ alternation: 1 }, (data) => {
			data.grades.alternation.rewarded = rewarded;
		});
		const weights = { modifier_usage: 0.1 };
		return planOf(engine, layout, 'dxf', { weights }).choose('d', 'x', 'f');
	};
	assert.equal(choice(true), 1);
	assert.equal(choice(false), 0);
});
