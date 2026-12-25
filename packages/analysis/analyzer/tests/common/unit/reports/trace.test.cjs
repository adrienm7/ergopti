// packages/analysis/analyzer/tests/common/unit/reports/trace.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Text Trace Gate
 * DESCRIPTION:
 * traceText() types a text keystroke by keystroke: each character's way, then
 * every key pair and triple of the stream with their events. This gate holds it
 * to traces worked by hand on tiny layouts.
 *
 * WHAT IS CHECKED:
 * 1. Each kind of way (direct, Shift, AltGr, dead key, substitution, repeat,
 *    magic, untyped), its steps, held modifiers and key indexes.
 * 2. The stream is cut by line breaks, tabs and untyped characters.
 * 3. The way of a character written on two keys follows its neighbours.
 * 4. Counts, the text limit and the keyboard option.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const { engine } = loadAnalysis();
const check = createChecks('reports: trace');

// =============================
// ======= 1/ Fixtures =========
// =============================

/** A row of the four default levels. */
const row = (base, shift = null, altgr = null, shiftAltgr = null) => [
	base,
	shift,
	altgr,
	shiftAltgr
];

const LAYOUT = {
	id: 'tiny',
	rows: {
		KeyA: row('a', 'A'),
		KeyE: row('e'),
		BracketLeft: row({ dead: 'circumflex' }),
		KeyO: row('o', null, 'œ', 'Œ'),
		Quote: row("'"),
		Space: row(' ', ' ')
	},
	dead: { circumflex: { e: 'ê' } }
};

/** The characters of a trace as « char:kind:codes ». */
const summary = (trace) =>
	trace.chars.map((c) => `${c.char}:${c.kind}:${c.steps.map((s) => s[0]).join('+')}`);

// ==================================
// ======= 2/ A whole trace =========
// ==================================

const TEXT = 'Aê œ\nŒ’z';
const trace = engine.traceText(LAYOUT, TEXT);

check('trace: each character with its way, level and held modifiers', () => {
	assert.equal(trace.keyboard, 'iso');
	assert.deepEqual(trace.chars, [
		{ char: 'A', kind: 'shift', steps: [['KeyA', 'shift', 1]], held: ['Shift'], keys: [0] },
		{
			char: 'ê',
			kind: 'dead',
			steps: [
				['BracketLeft', 'base', 0],
				['KeyE', 'base', 0]
			],
			held: [],
			keys: [1, 2]
		},
		{ char: ' ', kind: 'direct', steps: [['Space', 'base', 0]], held: [], keys: [3] },
		{ char: 'œ', kind: 'altgr', steps: [['KeyO', 'altgr', 2]], held: ['AltGr'], keys: [4] },
		{ char: '\n', kind: null, steps: [], held: [], keys: [] },
		{
			char: 'Œ',
			kind: 'altgr',
			steps: [['KeyO', 'shift_altgr', 3]],
			held: ['Shift', 'AltGr'],
			keys: [5]
		},
		{ char: '’', kind: 'substitution', steps: [['Quote', 'base', 0]], held: [], keys: [6] },
		{ char: 'z', kind: null, steps: [], held: [], keys: [] }
	]);
	assert.equal(trace.unsupported, 1);
});

check('trace: the stream of presses with finger and character', () => {
	assert.deepEqual(trace.keys, [
		{ code: 'KeyA', finger: 'lp', char: 0 },
		{ code: 'BracketLeft', finger: 'rp', char: 1 },
		{ code: 'KeyE', finger: 'lm', char: 1 },
		{ code: 'Space', finger: 'lt', char: 2 },
		{ code: 'KeyO', finger: 'rr', char: 3 },
		{ code: 'KeyO', finger: 'rr', char: 5 },
		{ code: 'Quote', finger: 'rp', char: 6 }
	]);
});

check('trace: pairs and triples, none across the line break, space not counted', () => {
	assert.deepEqual(trace.pairs, [
		{ keys: [0, 1], events: ['hand_change'] },
		{ keys: [1, 2], events: ['hand_change'] },
		{ keys: [2, 3], events: [] },
		{ keys: [3, 4], events: [] },
		// Ring then pinky, lateral outer key, one row below: a row jump out.
		{ keys: [5, 6], events: ['lsb', 'pinky_ring', 'row_jump', 'roll_out'] }
	]);
	assert.deepEqual(trace.triples, [
		{ keys: [0, 1, 2], events: ['alternation'] },
		{ keys: [1, 2, 3], events: [] },
		{ keys: [2, 3, 4], events: [] }
	]);
	assert.equal(trace.bigrams, 3);
	assert.equal(trace.trigrams, 1);
});

check('trace: counts of every event', () => {
	const expected = {};
	for (const name of engine.TRACE_PAIR_EVENTS.concat(engine.TRACE_TRIPLE_EVENTS))
		expected[name] = 0;
	Object.assign(expected, {
		lsb: 1,
		pinky_ring: 1,
		row_jump: 1,
		roll_out: 1,
		hand_change: 2,
		alternation: 1
	});
	assert.deepEqual(trace.counts, expected);
});

check('trace: a tab cuts like a line break, a break counts as no unsupported', () => {
	const cut = engine.traceText(LAYOUT, 'a\te\ra');
	assert.deepEqual(
		cut.chars.map((c) => c.kind),
		['direct', null, 'direct', null, 'direct']
	);
	assert.equal(cut.unsupported, 0);
	assert.deepEqual(cut.pairs, []);
});

// ==================================================
// ======= 3/ Neighbours, repeat and magic keys =====
// ==================================================

// « x » is on both index fingers; r is on the left one, u on the right one.
const TWICE = {
	id: 'twice',
	rows: { KeyR: row('r'), KeyU: row('u'), KeyF: row('x'), KeyJ: row('x') }
};
const codesOf = (text, options) =>
	engine.traceText(TWICE, text, options).keys.map((key) => key.code);

check('trace: a character on two keys takes the one its neighbours allow', () => {
	// Alone, the first key by board order.
	assert.deepEqual(codesOf('x'), ['KeyF']);
	// After r (left), the right hand; before r, the right hand too.
	assert.deepEqual(codesOf('rx'), ['KeyR', 'KeyJ']);
	assert.deepEqual(codesOf('xr'), ['KeyJ', 'KeyR']);
	assert.deepEqual(codesOf('xu'), ['KeyF', 'KeyU']);
	// Neighbours across a break or an untyped character do not count.
	assert.deepEqual(codesOf('r\nx'), ['KeyR', 'KeyF']);
	assert.deepEqual(codesOf('rzx'), ['KeyR', 'KeyF']);
	assert.deepEqual(codesOf('x\nr'), ['KeyF', 'KeyR']);
	assert.deepEqual(codesOf('xzr'), ['KeyF', 'KeyR']);
});

check('trace: the typing mode and keyboard reach the measure', () => {
	assert.deepEqual(codesOf('rx', { typing: 'fixed' }), ['KeyR', 'KeyF']);
	assert.equal(engine.traceText(TWICE, 'x', { keyboard: 'ansi' }).keyboard, 'ansi');
});

/** A layout with a key K that types by context, x behind AltGr. */
function withContext(action, magic) {
	return {
		id: 'context',
		rows: {
			KeyA: row('a'),
			KeyS: row('s'),
			KeyD: row('d'),
			KeyF: row('f'),
			KeyR: row('r'),
			KeyO: row('o', null, 'x'),
			KeyK: row(null)
		},
		context: { KeyK: [action, null, null, null] },
		magic
	};
}

check('trace: a magic key types what follows the text of its stretch', () => {
	const layout = withContext(
		{ magic: 'm' },
		{ m: { rules: [{ after: 'af', types: 'r' }], fallback: '' } }
	);
	const kinds = (text) => summary(engine.traceText(layout, text)).at(-1);
	// The rule reads the last two characters only, however long the stretch.
	assert.equal(kinds('sdafr'), 'r:magic:KeyK');
	assert.equal(kinds('afr'), 'r:magic:KeyK');
	// A tab starts a new stretch: the rule's « a » is not before the « f ».
	assert.equal(kinds('a\tfr'), 'r:direct:KeyR');
	assert.equal(kinds('fr'), 'r:direct:KeyR');
});

check('trace: a repeat key types the character typed one or two places back', () => {
	const once = withContext({ repeat: 1 });
	assert.deepEqual(summary(engine.traceText(once, 'oxx')), [
		'o:direct:KeyO',
		'x:altgr:KeyO',
		'x:repeat:KeyK'
	]);
	assert.equal(summary(engine.traceText(once, 'x\nx')).at(-1), 'x:altgr:KeyO');
	const twice = withContext({ repeat: 2 });
	assert.equal(summary(engine.traceText(twice, 'xsx')).at(-1), 'x:repeat:KeyK');
	assert.equal(summary(engine.traceText(twice, 'sdxsx')).at(-1), 'x:repeat:KeyK');
});

check('trace: nothing is there to repeat at the start of a stretch', () => {
	const layout = withContext({ repeat: 1 });
	// « ! » ends the text a lost stretch could be replaced by.
	layout.rows.KeyD = row('d', null, '!');
	const kinds = (text) => engine.traceText(layout, text).chars.map((c) => c.kind);
	assert.deepEqual(kinds('!!'), ['altgr', 'repeat']);
	assert.deepEqual(kinds('!!\n!'), ['altgr', 'repeat', null, 'altgr']);
});

check('trace: the pairs of the last stretch are traced', () => {
	// Pinky home to middle top: a row jump inward.
	const last = engine.traceText(LAYOUT, 'ae');
	assert.deepEqual(last.pairs, [{ keys: [0, 1], events: ['row_jump', 'roll_in'] }]);
	assert.equal(last.bigrams, 1);
});

check('trace: a level of its own modifier is held by name', () => {
	const layout = {
		id: 'levels',
		rows: { KeyA: ['a', null, null, null, '1'] },
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'nav', hold: ['mod3'] },
			{ id: 'shift_nav', hold: ['mod3'], shift: true },
			{ id: 'sym', hold: ['mod4'] }
		],
		modifiers: {
			mod3: { label: 'Mod3', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] },
			mod4: { label: 'Mod4', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] }
		}
	};
	const [one] = engine.traceText(layout, '1').chars;
	assert.deepEqual(one.held, ['Mod4']);
	assert.deepEqual(one.steps, [['KeyA', 'sym', 4]]);
	assert.equal(one.kind, 'altgr');
});

// ==================================
// ======= 4/ The text ==============
// ==================================

check('trace: an empty text', () => {
	const empty = engine.traceText(LAYOUT, '');
	assert.deepEqual([empty.chars, empty.keys, empty.pairs, empty.triples], [[], [], [], []]);
});

check('trace: a text that is not a string or too long is refused', () => {
	for (const text of [undefined, 42, ['a']])
		assert.throws(() => engine.traceText(LAYOUT, text), {
			message: 'layout_analysis: traceText needs a text'
		});
	assert.equal(engine.TRACE_MAX_CHARS, 2000);
	// Code points, not UTF-16 units: an emoji is one.
	assert.equal(engine.traceText(LAYOUT, '😀'.repeat(2000)).chars.length, 2000);
	assert.throws(() => engine.traceText(LAYOUT, 'a'.repeat(2001)), {
		message: 'layout_analysis: traceText types at most 2000 characters'
	});
});
