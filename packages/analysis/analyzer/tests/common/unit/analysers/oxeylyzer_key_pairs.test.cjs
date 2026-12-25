// packages/analysis/analyzer/tests/common/unit/analysers/oxeylyzer_key_pairs.test.cjs

/**
 * ==============================================================================
 * MODULE: Oxeylyzer's Finger Speed, Stretches And Pinky-Ring Pairs
 * DESCRIPTION:
 * Every pair of keys of Oxeylyzer's 3 × 10 block, against positions and fingers
 * written out here: a same-finger pair costs its distance over the finger's
 * strength, two fingers of one hand cost how much farther apart their keys are
 * than the fingers are, and a pinky and a ring cost a flat weight.
 *
 * WHAT IS CHECKED:
 * 1. The three costs of all 435 pairs on the staggered board, with the angle
 *    mod, on the ortho grid and on a user's fingering with thumbs.
 * 2. Worked examples of a stretch at its limits.
 * 3. What the block reads of a layout, and an empty corpus.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: oxeylyzer_key_pairs');
const { engine, scores } = loadAnalysis();

const cell = (base) => [base, null, null, null];

// =================================
// ======= 1/ The key block ========
// =================================

const BLOCK = [
	{ codes: 'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP', chars: 'qwertyuiop' },
	{ codes: 'KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon', chars: 'asdfghjkl;' },
	{ codes: 'KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash', chars: 'zxcvbnm,./' }
];
const ROWS = {};
for (const { codes, chars } of BLOCK)
	codes.split(' ').forEach((code, column) => (ROWS[code] = cell(chars[column])));

// The row stagger of a keyboard, in keys, and none on an ortho grid.
const STAGGER = [0, 0.25, 0.75];
const NO_STAGGER = [0, 0, 0];
// Fingers from the left pinky (0) to the right one (9), thumbs 4 and 5.
const STANDARD = [0, 1, 2, 3, 3, 6, 6, 7, 8, 9];
// The angle mod: the left hand's bottom row one finger inward.
const ANGLE_BOTTOM = [1, 2, 3, 3, 3, 6, 6, 7, 8, 9];
// How far each finger reaches, how strong it is, and how much two neighbours
// overlap (libdof's hand, Oxeylyzer's config).
const REACH = [-0.15, 0.35, 0.25, -0.3, -1.8, -1.8, -0.3, 0.25, 0.35, -0.15];
const STRENGTH = [1.4, 3.6, 4.8, 5.5, 3.3, 3.3, 5.5, 4.8, 3.6, 1.4];
const STRONGEST = 5.5;
const OVERLAP = {
	'0-1': 0.8,
	'1-2': 0.4,
	'2-3': 0.1,
	'3-4': -2.5,
	'5-6': -2.5,
	'6-7': 0.1,
	'7-8': 0.4,
	'8-9': 0.8
};
// Hundredths, as Oxeylyzer keeps them.
const hundredths = (x) => Math.trunc(x * 100);

/** The 30 keys of a board, in the block's order. */
function keysOf({ stagger, bottom, own = {} }) {
	return BLOCK.flatMap(({ chars }, y) =>
		Array.from(chars, (char, column) => ({
			char,
			x: column + stagger[y],
			y,
			finger: char in own ? own[char] : (y === 2 ? bottom : STANDARD)[column]
		}))
	);
}

/** Same-finger distance, stretch distance and pinky-ring pair of two keys. */
function costsOf(a, b) {
	const costs = { speed: 0, stretch: 0, pinkyRing: 0 };
	const isLeft = (key) => key.finger < 5;
	if (isLeft(a) !== isLeft(b)) return costs;
	const height = Math.abs(a.y + REACH[a.finger] - (b.y + REACH[b.finger]));
	const width = Math.abs(a.x - b.x);
	if (a.finger === b.finger) {
		costs.speed = hundredths(Math.hypot(width, height) * (STRONGEST / STRENGTH[a.finger]));
		return costs;
	}
	const [low, high] = a.finger < b.finger ? [a, b] : [b, a];
	const overlap = OVERLAP[`${low.finger}-${high.finger}`] || 0;
	// The spread is negative once the two fingers cross, or come closer than
	// their overlap.
	const spread = high.x - low.x < overlap ? -width : width;
	const twist = Math.max(0, overlap - 1.3 * spread + 0.3333 * height);
	const natural = 1.35 * (high.finger - low.finger);
	const stretch = Math.hypot(width, height) + twist - natural;
	if (stretch > 0.001) costs.stretch = hundredths(stretch);
	const outer = `${low.finger}-${high.finger}`;
	costs.pinkyRing = outer === '0-1' || outer === '8-9' ? 1 : 0;
	return costs;
}

// =================================
// ======= 2/ All the pairs ========
// =================================

const PAIR_COUNT = 100;
// 100 pairs weigh -700 for a same finger, -30 for a stretch, -0.2 · 100 · 100
// between the pinky and the ring.
const SPEED_WEIGHT = -700;
const STRETCH_WEIGHT = -30;
const PINKY_RING_WEIGHT = -2000;

const layoutOn = (fingering) => ({ id: 'oxeylyzer_block', fingering, rows: ROWS });
const BOARDS = [
	{
		name: 'the staggered board',
		layout: layoutOn('standard'),
		options: { keyboard: 'iso' },
		keys: keysOf({ stagger: STAGGER, bottom: STANDARD })
	},
	{
		name: "the layout's angle mod",
		layout: layoutOn('angle'),
		options: { keyboard: 'ansi' },
		keys: keysOf({ stagger: STAGGER, bottom: ANGLE_BOTTOM })
	},
	{
		name: "the board's angle mod",
		layout: layoutOn('standard'),
		options: { keyboard: 'iso_angle' },
		keys: keysOf({ stagger: STAGGER, bottom: ANGLE_BOTTOM })
	},
	{
		// An ortho grid has no stagger to correct: no angle mod on it.
		name: 'the ortho grid',
		layout: layoutOn('angle'),
		options: { keyboard: 'ortho' },
		keys: keysOf({ stagger: NO_STAGGER, bottom: STANDARD })
	},
	{
		name: "a user's fingering with thumbs",
		layout: layoutOn('standard'),
		options: {
			keyboard: 'iso',
			fingering: 'custom',
			profile: { fingers: { KeyB: 'lt', KeyV: 'lt', KeyN: 'rt', KeyX: 'lp', KeyO: 'rm' } }
		},
		keys: keysOf({
			stagger: STAGGER,
			bottom: STANDARD,
			own: { b: 4, v: 4, n: 5, x: 0, o: 7 }
		})
	}
];

for (const { name, layout, options, keys } of BOARDS)
	check(`the pairs of each key cost their geometry, on ${name}`, () => {
		keys.slice(0, -1).forEach((a, i) => {
			const others = keys.slice(i + 1);
			const bigrams = {};
			// Whole hundredths, summed over the pairs of this key.
			const sum = { speed: 0, stretch: 0, pinkyRing: 0, sameFinger: 0 };
			others.forEach((b, j) => {
				// One order of the pair, then the other for the next key.
				bigrams[(i + j) % 2 === 0 ? a.char + b.char : b.char + a.char] = PAIR_COUNT;
				const costs = costsOf(a, b);
				for (const [cost, n] of Object.entries(costs)) sum[cost] += n;
				if (a.finger === b.finger) sum.sameFinger += 1;
			});
			const tables = { chars: { a: 1 }, bigrams };
			const { value, parts } = scores.score('oxeylyzer', layout, tables, options);
			const pairs = PAIR_COUNT * others.length;
			const speed = SPEED_WEIGHT * sum.speed + 0;
			const stretch = STRETCH_WEIGHT * sum.stretch + 0;
			assert.equal(value, (speed + stretch + PINKY_RING_WEIGHT * sum.pinkyRing) / 100, a.char);
			// Shown per pair, a tenth of the speed and ten times the stretch.
			assert.equal(parts.finger_speed, speed / pairs / 10, a.char);
			assert.equal(parts.stretches, (stretch / pairs) * 10, a.char);
			assert.equal(parts.sfb_pct, (100 * sum.sameFinger) / others.length, a.char);
		});
	});

// ====================================
// ======= 3/ Stretches at a limit =====
// ====================================

// An instance of its own, whose fingers are straight and overlap or twist only
// as an example asks.
const plain = loadAnalysis({
	change(data) {
		const { model } = data.analysers.oxeylyzer;
		for (const finger of Object.keys(model.f_len)) model.f_len[finger] = 0;
	}
});

/** The stretch distance of a pair on the ortho grid, in hundredths of a key. */
function plainStretch(pair, { stretch, overlap = 0 }) {
	const { model } = plain.data.analysers.oxeylyzer;
	for (const fingers of Object.keys(model.x_finger_overlap))
		model.x_finger_overlap[fingers] = overlap;
	model.stretch = { finger_step: 1, dx_coeff: 0, dy_coeff: 0, threshold: 0, ...stretch };
	const tables = { chars: { a: 1 }, bigrams: { [pair]: PAIR_COUNT } };
	const { parts } = plain.scores.score('oxeylyzer', layoutOn('standard'), tables, {
		keyboard: 'ortho'
	});
	return (parts.stretches * PAIR_COUNT) / 10 / STRETCH_WEIGHT;
}

check('a stretch counts above its threshold only', () => {
	// « d » and « g » are two keys apart on neighbour fingers: one key too far.
	assert.equal(plainStretch('dg', { stretch: { threshold: 0.75 } }), 100);
	assert.equal(plainStretch('dg', { stretch: { threshold: 1 } }) + 0, 0);
});

check('two fingers exactly their overlap apart do not cross', () => {
	// Neighbours one key apart, overlapping by one key: 1 - 1 · 1 is no twist;
	// crossed, it would be 1 + 1. The pair is then 1 - 0.5 key too far, and
	// « r » above « d » the diagonal √2 - 0.5.
	const model = { stretch: { finger_step: 0.5, dx_coeff: 1 }, overlap: 1 };
	assert.equal(plainStretch('df', model), 50);
	assert.equal(plainStretch('rd', model), 91);
});

// =====================================
// ======= 4/ What the block reads ======
// =====================================

check('only the base character of a key is typed', () => {
	const rows = {
		KeyE: ['e', 'x', 'x', 'x'],
		KeyD: ['d', null, null, null],
		KeyC: [{ dead: 'acute' }, 'x', null, null],
		KeyS: ['sch', null, null, null]
	};
	const layout = { id: 'few_keys', rows };
	// « ed » of the four pairs is the only one with both keys.
	const { parts } = scores.score('oxeylyzer', layout, engine.ngramsFromText('ed\nex\nxd\nsd'));
	assert.equal(parts.sfb_pct, 25);
});

check('a corpus without a kept character scores zero', () => {
	for (const text of ['', ' é\n']) {
		const { value, parts } = scores.score(
			'oxeylyzer',
			layoutOn('standard'),
			engine.ngramsFromText(text)
		);
		assert.equal(value, 0);
		for (const [part, share] of Object.entries(parts)) assert.equal(share, 0, part);
	}
});
