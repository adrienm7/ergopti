// packages/analysis/analyzer/tests/common/unit/analysers/ergol_sequences.test.cjs

/**
 * ==============================================================================
 * MODULE: Ergo-L Key Sequences
 * DESCRIPTION:
 * Which keys the Ergo-L analyser presses for one character, read from the
 * finger load of a corpus holding that character alone: each layout puts the
 * competing keys under different fingers, so the load names the sequence.
 *
 * WHAT IS CHECKED:
 * 1. The preference between two ways of typing a character: through the
 *    one-dead-key, fewer keys outside the 3 × 10 block, a lower level, fewer
 *    keys, and the first one on a tie.
 * 2. Dead-key compositions: chains, a dead key after a dead key in its three
 *    spellings, the depth limit, rules nothing can type.
 * 3. The Enter key and the typographic substitutes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: ergol_sequences');
const { scores } = loadAnalysis();

const FINGERS = ['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr', 'rp'];
// The character every layout below types in one or two ways.
const TARGET = 'é';
const LEVELS = 4;
const SHIFT = 1;
const ALTGR = 2;
const ONE_DEAD_KEY = { dead: '1dk' };
const ACUTE = { dead: 'acute' };
// Decimals the shares are compared at (a third has no exact double).
const DIGITS = 9;

// ==========================
// ======= 1/ Helpers =======
// ==========================

/** A key's four cells with one cell filled. */
function at(level, cell) {
	const row = new Array(LEVELS).fill(null);
	row[level] = cell;
	return row;
}

/** A key's four cells with its base cell filled. */
const base = (cell) => at(0, cell);

/** The Ergo-L statistics of one character on a layout. */
function partsOf(rows, dead, char) {
	const ngrams = { chars: { [char]: 1 }, bigrams: {}, trigrams: {} };
	return scores.score('ergol', { id: 'sequences', rows, dead }, ngrams).parts;
}

/** Each finger's share of the presses that type a character, idle ones left out. */
function loadOf(rows, dead = {}, char = TARGET) {
	const parts = partsOf(rows, dead, char);
	const load = {};
	for (const id of FINGERS)
		if (parts[`finger_${id}`] > 0) load[id] = Number(parts[`finger_${id}`].toFixed(DIGITS));
	return load;
}

/** The load of a sequence written as the finger of each of its presses. */
function pressedBy(...fingers) {
	const load = {};
	for (const id of FINGERS) {
		const presses = fingers.filter((finger) => finger === id).length;
		if (presses > 0) load[id] = Number(((100 * presses) / fingers.length).toFixed(DIGITS));
	}
	return load;
}

/** The share of a character's presses that no key types: 0 or 100. */
const unsupported = (rows, dead, char = TARGET) => partsOf(rows, dead, char).unsupported;

// ==================================
// ======= 2/ Two single keys =======
// ==================================

check('a lower level wins whichever key comes first', () => {
	assert.deepEqual(loadOf({ KeyJ: at(SHIFT, TARGET), KeyK: base(TARGET) }), pressedBy('rm'));
	assert.deepEqual(loadOf({ KeyK: base(TARGET), KeyJ: at(SHIFT, TARGET) }), pressedBy('rm'));
});

check('two keys that tie: the first of the layout is kept', () => {
	assert.deepEqual(loadOf({ KeyJ: base(TARGET), KeyK: base(TARGET) }), pressedBy('ri'));
	assert.deepEqual(loadOf({ KeyK: base(TARGET), KeyJ: base(TARGET) }), pressedBy('rm'));
});

check('a key of the 3 × 10 block wins over a lower level outside it', () => {
	assert.deepEqual(loadOf({ Digit5: base(TARGET), KeyK: at(SHIFT, TARGET) }), pressedBy('rm'));
	assert.deepEqual(loadOf({ KeyK: at(SHIFT, TARGET), Digit5: base(TARGET) }), pressedBy('rm'));
});

check('the punctuation keys of the block count as inside it', () => {
	const inside = { Semicolon: 'rp', Comma: 'rm', Period: 'rr', Slash: 'rp' };
	for (const [code, finger] of Object.entries(inside)) {
		// Outside the block, the digit would tie on level and win as the first.
		assert.deepEqual(
			loadOf({ Digit5: base(TARGET), [code]: base(TARGET) }),
			pressedBy(finger),
			code
		);
		assert.deepEqual(
			loadOf({ [code]: base(TARGET), KeyD: base(TARGET) }),
			pressedBy(finger),
			`${code} ties with a letter key`
		);
	}
});

check('a key that types several characters types none of them', () => {
	assert.equal(unsupported({ KeyJ: base('éa') }, {}), 100);
	assert.equal(unsupported({ KeyJ: base('éa') }, {}, 'a'), 100);
});

// =================================
// ======= 3/ Dead-key rules =======
// =================================

check('the one-dead-key is preferred to another dead key, even outside the block', () => {
	const oneDeadKey = { Quote: base(ONE_DEAD_KEY) };
	const acute = { KeyF: base(ACUTE) };
	const letter = { KeyE: base('e') };
	const dead = { '1dk': { e: TARGET }, acute: { e: TARGET } };
	assert.deepEqual(loadOf({ ...acute, ...oneDeadKey, ...letter }, dead), pressedBy('rp', 'lm'));
	assert.deepEqual(loadOf({ ...oneDeadKey, ...acute, ...letter }, dead), pressedBy('rp', 'lm'));
});

check('two ways through the one-dead-key: lower level first, then the first rule', () => {
	const rows = { KeyO: base(ONE_DEAD_KEY), KeyE: base('e'), KeyR: base('r') };
	assert.deepEqual(loadOf(rows, { '1dk': { e: TARGET, r: TARGET } }), pressedBy('rr', 'lm'));
	const shifted = { ...rows, KeyE: at(SHIFT, 'e') };
	assert.deepEqual(loadOf(shifted, { '1dk': { e: TARGET, r: TARGET } }), pressedBy('rr', 'li'));
	assert.deepEqual(loadOf(shifted, { '1dk': { r: TARGET, e: TARGET } }), pressedBy('rr', 'li'));
});

check('two ways through another dead key: the first rule wins a tie', () => {
	const rows = { KeyO: base(ACUTE), KeyE: base('e'), KeyR: base('r') };
	assert.deepEqual(loadOf(rows, { acute: { e: TARGET, r: TARGET } }), pressedBy('rr', 'lm'));
});

check('the highest level of a sequence decides, not its lowest', () => {
	// Both hold a base-level press: levels (AltGr, base) lose to (Shift, base).
	const rows = { KeyO: base(ACUTE), KeyE: at(ALTGR, 'e'), KeyR: at(SHIFT, 'r') };
	assert.deepEqual(loadOf(rows, { acute: { e: TARGET, r: TARGET } }), pressedBy('rr', 'li'));
});

check('fewer keys outside the block win over a lower level', () => {
	const rows = { Quote: base(ACUTE), Digit5: base('5'), KeyE: at(SHIFT, 'e') };
	assert.deepEqual(loadOf(rows, { acute: { 5: TARGET, e: TARGET } }), pressedBy('rp', 'lm'));
});

check('one key beats a dead-key sequence of the same level', () => {
	const rows = { KeyO: base(ONE_DEAD_KEY), KeyE: base('e'), KeyJ: base(TARGET) };
	assert.deepEqual(loadOf(rows, { '1dk': { e: TARGET } }), pressedBy('ri'));
});

check('a dead-key sequence beats one key of a higher level or outside the block', () => {
	const sequence = { KeyO: base(ONE_DEAD_KEY), KeyE: base('e') };
	const dead = { '1dk': { e: TARGET } };
	assert.deepEqual(loadOf({ ...sequence, KeyJ: at(ALTGR, TARGET) }, dead), pressedBy('rr', 'lm'));
	assert.deepEqual(loadOf({ ...sequence, Digit5: base(TARGET) }, dead), pressedBy('rr', 'lm'));
});

check('fewer keys win between two sequences of one level', () => {
	// 1dk, 1dk, e first; 1dk, r next.
	const rows = { KeyO: base(ONE_DEAD_KEY), KeyE: base('e'), KeyR: base('r') };
	const dead = { '1dk': { '**': { dead: 'second' }, r: TARGET }, second: { e: TARGET } };
	assert.deepEqual(loadOf(rows, dead), pressedBy('rr', 'li'));
});

check('a dead key on two keys is pressed at its lowest level', () => {
	const rows = { KeyJ: at(ALTGR, ACUTE), KeyK: base(ACUTE), KeyE: base('e') };
	assert.deepEqual(loadOf(rows, { acute: { e: TARGET } }), pressedBy('rm', 'lm'));
});

check('a rule whose base no key types, or that gives several characters, is left out', () => {
	const rows = { KeyO: base(ACUTE), KeyE: base('e') };
	assert.equal(unsupported(rows, { acute: { x: TARGET } }), 100);
	assert.equal(unsupported(rows, { acute: { e: 'éa' } }), 100);
	assert.equal(unsupported(rows, { acute: { x: TARGET, e: TARGET } }), 0);
});

check('a dead key without rules types nothing and stops nothing', () => {
	const rows = { KeyP: base({ dead: 'grave' }), KeyO: base(ACUTE), KeyE: base('e') };
	assert.deepEqual(loadOf(rows, { acute: { e: TARGET } }), pressedBy('rr', 'lm'));
});

// ==========================================
// ======= 4/ A dead key after another ======
// ==========================================

check('« ** » in a rule is the one-dead-key, under either of its names', () => {
	for (const state of ['1dk', 'odk']) {
		const rows = { KeyO: base({ dead: state }), KeyE: base('e') };
		const dead = { [state]: { '**': { dead: 'second' } }, second: { e: TARGET } };
		assert.deepEqual(loadOf(rows, dead), pressedBy('rr', 'rr', 'lm'), state);
	}
});

check('« ** » stays the one-dead-key when a key or a rule types two asterisks', () => {
	const dead = { '1dk': { '**': { dead: 'second' } }, second: { e: TARGET } };
	const rows = { KeyO: base(ONE_DEAD_KEY), KeyE: base('e') };
	assert.deepEqual(loadOf({ KeyJ: base('**'), ...rows }, dead), pressedBy('rr', 'rr', 'lm'));
	assert.deepEqual(
		loadOf({ KeyP: base(ACUTE), ...rows }, { acute: { e: '**' }, ...dead }),
		pressedBy('rr', 'rr', 'lm')
	);
});

check('« dead:<state> » and a bare state name press that dead key', () => {
	for (const typed of ['dead:acute', 'acute']) {
		const rows = { KeyO: base(ONE_DEAD_KEY), KeyK: base(ACUTE), KeyE: base('e') };
		const dead = { '1dk': { [typed]: { dead: 'both' } }, both: { e: TARGET } };
		assert.deepEqual(loadOf(rows, dead), pressedBy('rr', 'rm', 'lm'), typed);
	}
});

check('a rule on a character that also names a dead key presses the character', () => {
	const rows = { KeyO: base(ONE_DEAD_KEY), KeyK: base({ dead: '^' }), KeyF: base('^') };
	assert.deepEqual(loadOf(rows, { '1dk': { '^': TARGET } }), pressedBy('rr', 'li'));
	delete rows.KeyF;
	assert.deepEqual(loadOf(rows, { '1dk': { '^': TARGET } }), pressedBy('rr', 'rm'));
});

check('a chain is followed through five rules, no further', () => {
	const rows = { KeyO: base({ dead: 's0' }), KeyE: base('e') };
	const dead = {};
	for (let i = 0; i < 5; i++) dead[`s${i}`] = { e: { dead: `s${i + 1}` } };
	// The fifth rule (four states entered from the first) still gives its character.
	dead.s4.a = 'x';
	dead.s4.e = TARGET;
	assert.deepEqual(loadOf(rows, dead), pressedBy('rr', 'lm', 'lm', 'lm', 'lm', 'lm'));
	dead.s4.e = { dead: 's5' };
	dead.s5 = { e: TARGET };
	assert.equal(unsupported(rows, dead), 100);
});

// ============================================
// ======= 5/ Enter and the substitutes =======
// ============================================

check('a rule on a line break presses Enter, or the key the layout breaks lines with', () => {
	const rows = { KeyO: base(ACUTE) };
	const dead = { acute: { '\n': TARGET } };
	assert.deepEqual(loadOf(rows, dead), pressedBy('rr', 'rp'));
	assert.deepEqual(loadOf({ ...rows, KeyF: base('\n') }, dead), pressedBy('rr', 'li'));
	// Enter is a base-level press: a Shift way of the same length loses to it
	// only once both lie outside the block as often.
	const both = { ...rows, Digit5: at(SHIFT, 'z') };
	assert.deepEqual(loadOf(both, { acute: { z: TARGET, '\n': TARGET } }), pressedBy('rr', 'rp'));
});

check('a typographic mark a layout lacks is typed as its plain one', () => {
	const rows = { KeyO: base(ONE_DEAD_KEY), KeyE: base('e'), KeyF: base("'") };
	assert.deepEqual(loadOf(rows, {}, '’'), pressedBy('li'));
	assert.deepEqual(loadOf(rows, { '1dk': { e: '"' } }, '“'), pressedBy('rr', 'lm'));
	assert.equal(unsupported(rows, {}, '“'), 100);
});

check('a typographic mark on its own key is typed there', () => {
	const rows = { KeyF: base("'"), KeyJ: at(ALTGR, '’') };
	assert.deepEqual(loadOf(rows, {}, '’'), pressedBy('ri'));
});
