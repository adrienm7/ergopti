// packages/analysis/analyzer/tests/common/unit/scoring/simplicity.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Simplicity Rules Test
 * DESCRIPTION:
 * The three simplicity rules (layout-analysis.md, « Coverage and simplicity
 * bonuses ») on layouts of a few keys, each share worked by hand, and the accent
 * rule kept up to date by a score session.
 *
 * WHAT IS CHECKED:
 * 1. pairs: right of, left of, one shared key, dead keys, several ways.
 * 2. digits: each step to the next key on the right, several ways.
 * 3. accents: which letters are measured and which are mnemonic.
 * 4. The mean of the rules that measure something.
 * 5. A session trial that moves a base letter counts its accents again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('scoring: simplicity');
// Without the typographic substitutes, a layout types its own characters alone;
// some are added: « < » and « > » as « x » and « y », « ë » as « é », « o » as « x ».
const { engine: E } = loadAnalysis({
	change(data) {
		data.model.substitutions = { '<': 'x', '>': 'y', ë: 'é', o: 'x' };
	}
});

// ===========================
// ======= 1/ Helpers ========
// ===========================

const CORPUS = E.ngramsFromText('e');

/** A cell list from the base level upwards. */
const cells = (base = null, shift = null, altgr = null, both = null) => [base, shift, altgr, both];

/** The simplicity of a few rows. */
const simplicity = (rows, dead) => E.measure({ id: 't', rows, dead }, CORPUS).simplicity;

// Dead keys on KeyD (state x) and KeyS (state y) for the behind-a-dead-key cases.
const DEAD_KEYS = { KeyD: cells({ dead: 'x' }) };

/** Asserts one rule's share and how many things it measured. */
const rule = (got, value, measured) => assert.deepStrictEqual(got, { value, measured });

// ==========================
// ======= 2/ Pairs =========
// ==========================

const PAIR_CASES = [
	['closing on the right', { KeyQ: cells('('), KeyW: cells(')') }, 100],
	['closing on the right, on Shift', { KeyQ: cells(null, '('), KeyW: cells(null, ')') }, 100],
	['closing on the left', { KeyQ: cells(')'), KeyW: cells('(') }, 50],
	['closing on the right, another level', { KeyQ: cells('('), KeyW: cells(null, ')') }, 0],
	['closing on the left, another level', { KeyQ: cells(null, ')'), KeyW: cells('(') }, 0],
	['one key, opening lower', { KeyQ: cells('(', ')') }, 50],
	['one key, opening higher', { KeyQ: cells(')', '(') }, 0],
	['two keys apart, same level', { KeyQ: cells('('), KeyE: cells(')') }, 0],
	['two keys apart, opening lower', { KeyQ: cells('('), KeyE: cells(null, ')') }, 0],
	['two rows', { KeyQ: cells('('), KeyS: cells(')') }, 0],
	// The ISO key sits left of Z whatever the order the keys are listed in.
	['the ISO key then Z', { IntlBackslash: cells('('), KeyZ: cells(')') }, 100],
	// Caps Lock is listed after the home row's keys and sits left of them.
	['Caps Lock then A', { CapsLock: cells('('), KeyA: cells(')') }, 100],
	// The last key of a row has nothing on its right, not even the first keys.
	['the end of a row and the first key', { Backslash: cells('('), Backquote: cells(')') }, 0],
	['the end of a row and the second key', { Backslash: cells('('), Digit1: cells(')') }, 0],
	// Of two copies of the closing sign, the better one counts.
	['a copy on each side', { KeyQ: cells(')'), KeyW: cells('('), KeyE: cells(')') }, 100],
	['a copy left and one far', { KeyQ: cells(')'), KeyW: cells('('), KeyR: cells(')') }, 50]
];

for (const [name, rows, value] of PAIR_CASES)
	check(`pairs: ${name}`, () => rule(simplicity(rows).pairs, value, 1));

check('pairs: two signs behind one dead key compare their last keys', () => {
	const dead = { x: { q: '(', w: ')' } };
	const rows = { ...DEAD_KEYS, KeyQ: cells('q'), KeyW: cells('w') };
	rule(simplicity(rows, dead).pairs, 100, 1);
});

check('pairs: a sign behind a dead key shares no level of its key', () => {
	// « ( » behind the dead key, « ) » on the same last key, lower or higher.
	const open = { x: { k: '(' } };
	for (const last of [cells('k', ')'), cells('k', null, null, ')')])
		rule(simplicity({ ...DEAD_KEYS, KeyK: last }, open).pairs, 0, 1);
	const close = { x: { k: ')' } };
	rule(simplicity({ ...DEAD_KEYS, KeyK: cells('k', '(') }, close).pairs, 0, 1);
	rule(simplicity({ ...DEAD_KEYS, KeyK: cells('(', 'k') }, { x: { k: ')' } }).pairs, 0, 1);
});

check('pairs: only the pairs typed by the layout itself are measured', () => {
	assert.equal(simplicity({ KeyQ: cells('(') }).pairs, null);
	assert.equal(simplicity({ KeyQ: cells(')') }).pairs, null);
	// « < » and « > » are only substitutes of « x » and « y » here.
	assert.equal(simplicity({ KeyQ: cells('x'), KeyW: cells('y') }).pairs, null);
	// One pair at 1 and one at ½.
	const two = { KeyQ: cells('('), KeyW: cells(')'), KeyS: cells(']'), KeyD: cells('[') };
	rule(simplicity(two).pairs, 75, 2);
});

// ==========================
// ======= 3/ Digits ========
// ==========================

const DIGIT_CASES = [
	['1 2 3 side by side', { Digit1: cells('1'), Digit2: cells('2'), Digit3: cells('3') }, 100, 2],
	['9 then 0', { KeyQ: cells('9'), KeyW: cells('0') }, 100, 1],
	['the next digit on the left', { KeyQ: cells('2'), KeyW: cells('1') }, 0, 1],
	['the next digit on another level', { KeyQ: cells('1'), KeyW: cells(null, '2') }, 0, 1],
	['one step in two', { KeyQ: cells('1'), KeyW: cells('2'), KeyT: cells('3') }, 50, 2],
	[
		'any way of each digit',
		{ KeyQ: cells('1'), KeyI: cells('1'), KeyW: cells('2'), KeyX: cells('2') },
		100,
		1
	]
];

for (const [name, rows, value, measured] of DIGIT_CASES)
	check(`digits: ${name}`, () => rule(simplicity(rows).digits, value, measured));

check('digits: a digit without its successor measures no step', () => {
	assert.equal(simplicity({ KeyQ: cells('1'), KeyW: cells('3') }).digits, null);
});

// ===========================
// ======= 4/ Accents ========
// ===========================

const accents = (rows, dead) => simplicity(rows, dead).accents;

check('accents: AltGr or a dead key then the base letter are mnemonic', () => {
	rule(accents({ KeyE: cells('e', null, 'é') }), 100, 1);
	rule(accents({ KeyE: cells('e'), KeyQ: cells('a', null, 'é') }), 0, 1);
	rule(accents({ ...DEAD_KEYS, KeyE: cells('e') }, { x: { e: 'ê' } }), 100, 1);
	// Two combining marks are still a letter.
	rule(accents({ KeyU: cells('u', null, 'ǘ') }), 100, 1);
});

check('accents: the upper case of the base letter counts too', () => {
	rule(accents({ KeyW: cells('E', null, 'é') }), 100, 1);
	rule(accents({ KeyE: cells('e', null, null, 'É') }), 100, 1);
});

check('accents: the base letter must be one key without AltGr', () => {
	// « e » only through AltGr on that key.
	rule(accents({ KeyE: cells(null, null, 'e', 'é') }), 0, 1);
	// « e » only behind the dead key: its first key is the dead key, not itself.
	rule(
		accents({ KeyD: cells({ dead: 'x' }, null, 'é'), KeyK: cells('k') }, { x: { k: 'e' } }),
		0,
		1
	);
});

check('accents: a substitute of the base letter is not its key', () => {
	// « é » on the key where « o » is only a substitute of « x ».
	rule(accents({ KeyE: cells('x', null, 'ó') }), 0, 1);
});

check('accents: only accented Latin letters off their own key are measured', () => {
	for (const rows of [
		// On a key of its own, base or Shift, even with an AltGr copy.
		{ KeyE: cells('é') },
		{ KeyE: cells('e', 'é') },
		{ KeyE: cells('e', null, 'é'), KeyQ: cells('é') },
		// Not a letter with marks: a plain letter, a sign, a Greek letter.
		{ KeyE: cells('e', null, 'z') },
		{ KeyE: cells('e', null, '≠') },
		{ KeyE: cells('e', null, 'ά') },
		// « ë » typed only as its substitute « é » (which has its own key).
		{ KeyQ: cells('é') }
	])
		assert.equal(accents(rows), null, JSON.stringify(rows));
});

// ============================
// ======= 5/ The mean ========
// ============================

check('simplicity is the mean of the rules that measure something', () => {
	// accents 100, pairs 50, digits 0.
	const rows = {
		KeyE: cells('e', null, 'é'),
		KeyU: cells(')'),
		KeyI: cells('('),
		KeyC: cells('2'),
		KeyV: cells('1')
	};
	const result = E.measure({ id: 't', rows }, CORPUS);
	assert.deepStrictEqual(result.simplicity, {
		accents: { value: 100, measured: 1 },
		pairs: { value: 50, measured: 1 },
		digits: { value: 0, measured: 1 }
	});
	assert.equal(result.metrics.simplicity, 50);
	const none = E.measure({ id: 't', rows: { KeyE: cells('e') } }, CORPUS);
	assert.deepStrictEqual(none.simplicity, { accents: null, pairs: null, digits: null });
	assert.equal(none.metrics.simplicity, 0);
});

// ==========================================
// ======= 6/ In a score session ============
// ==========================================

// Every weight but simplicity's at 0: a session's total is the metric itself.
const ONLY_SIMPLICITY = {
	...Object.fromEntries(Object.keys(E.defaultWeights()).map((id) => [id, 0])),
	simplicity: 1
};

/** A session trial's total and a full analysis's simplicity, on the same text. */
function trialAndFull(before, after) {
	const corpus = E.prepareNgrams(E.ngramsFromText('eEéèz'));
	const options = { typing: 'fixed', weights: ONLY_SIMPLICITY };
	const session = E.scoreSession({ id: 't', rows: before }, corpus, options);
	const trial = session.trial({ id: 't', rows: after });
	assert.equal(trial.compile, 'incremental');
	const full = E.measure({ id: 't', rows: after }, corpus, options);
	return [trial.total, full.metrics.simplicity];
}

const QWERTY_ROW = { KeyQ: cells('z') };

check('session: moving « e » takes the mnemonic from every accent of e', () => {
	const before = { ...QWERTY_ROW, KeyE: cells('e', null, 'é', 'è'), KeyR: cells('r') };
	const after = { ...QWERTY_ROW, KeyE: cells('r', null, 'é', 'è'), KeyR: cells('e') };
	const [trial, full] = trialAndFull(before, after);
	assert.equal(full, 0);
	assert.equal(trial, 0);
});

check('session: moving « E » counts the accents of e again', () => {
	const before = { ...QWERTY_ROW, KeyW: cells('E', null, 'é'), KeyT: cells('t') };
	const after = { ...QWERTY_ROW, KeyW: cells('t', null, 'é'), KeyT: cells('E') };
	const [trial, full] = trialAndFull(before, after);
	assert.equal(full, 0);
	assert.equal(trial, 0);
});

check('session: an accent that leaves the layout is no longer measured', () => {
	const before = { KeyE: cells('e', null, 'é'), KeyQ: cells('a', null, 'è') };
	const after = { KeyE: cells('e'), KeyQ: cells('a', null, 'è') };
	const [trial, full] = trialAndFull(before, after);
	assert.equal(full, 0);
	assert.equal(trial, 0);
});

check('session: an accent that comes back is measured again', () => {
	const before = { KeyE: cells('e', null, 'z') };
	const after = { KeyE: cells('e', null, 'é') };
	const [trial, full] = trialAndFull(before, after);
	assert.equal(full, 100);
	assert.equal(trial, 100);
});
