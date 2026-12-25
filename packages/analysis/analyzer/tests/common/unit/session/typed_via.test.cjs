// packages/analysis/analyzer/tests/common/unit/session/typed_via.test.cjs

/**
 * ==============================================================================
 * MODULE: Typing Plan And « Typed Via » Rows
 * DESCRIPTION:
 * How a layout types a corpus, as a caller reads it: the plan (typingPlan) and
 * the rows the pages show for the characters with a choice (typingRows,
 * {analyzer}/layout-analysis.md, « API »). The rows are written from
 * small hand-made reports, so each label is worked out from the layout alone.
 *
 * WHAT IS CHECKED:
 * 1. typingPlan: the board, the ways, the chords and the choice between two
 *    ways, with the keyboard, profile and typing options.
 * 2. typingRows: which characters have a row, their order, their shares and
 *    the limit.
 * 3. Labels: the held modifiers, the space, a dead key by its accent, an
 *    empty or missing key by its code, a repeat key, a layout's own levels.
 * 4. A page that did not load the key legend is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('session: typed_via');
const { engine } = loadAnalysis();

/** Rows of four levels from code → its first cells. */
const rowsOf = (keys) =>
	Object.fromEntries(
		Object.entries(keys).map(([code, cells]) => [
			code,
			Array.from({ length: 4 }, (_, level) => (level < cells.length ? cells[level] : null))
		])
	);

// =============================
// ======= 1/ typingPlan =======
// =============================

// « x » on both index fingers' home keys, « r » and « u » above them.
const TWICE = {
	id: 'twice',
	rows: rowsOf({ KeyF: ['x'], KeyJ: ['x'], KeyR: ['r'], KeyU: ['u'] })
};
const TWICE_TEXT = engine.ngramsFromText('rx ux');

check('a plan names its board, every way, and the way chosen in a context', () => {
	const plan = engine.typingPlan(TWICE, TWICE_TEXT);
	const key = (code) => plan.board.index.get(code);
	assert.equal(plan.board.id, 'iso');
	assert.deepEqual(plan.chords, []);
	assert.deepEqual(
		plan.ways.get('x').map((way) => way.keys),
		[[key('KeyF')], [key('KeyJ')]]
	);
	// After « r » the left index would jump a row: the other hand types « x ».
	assert.equal(plan.choose('r', 'x', null), 1);
	assert.equal(plan.choose('u', 'x', null), 0);
	// One way: nothing to choose.
	assert.equal(plan.choose('x', 'r', null), 0);
});

check('a plan without any choice gives the one way', () => {
	const layout = { id: 'once', rows: rowsOf({ KeyF: ['f'], KeyJ: ['j'] }) };
	const plan = engine.typingPlan(layout, engine.ngramsFromText('fj'), {});
	assert.equal(plan.choose('f', 'j', null), 0);
	assert.equal(plan.ways.get('j').length, 1);
});

check('a plan follows the keyboard, the profile and the typing asked', () => {
	const ansi = engine.typingPlan(TWICE, TWICE_TEXT, { keyboard: 'ansi' });
	assert.equal(ansi.board.id, 'ansi');
	const profile = { fingers: { KeyR: 'lm' } };
	const moved = engine.typingPlan(TWICE, TWICE_TEXT, { profile });
	const MIDDLE = 2;
	assert.equal(moved.board.finger[moved.board.index.get('KeyR')], MIDDLE);
	// The fixed path types every character its cheapest way alone.
	const fixed = engine.typingPlan(TWICE, TWICE_TEXT, { typing: 'fixed' });
	assert.equal(fixed.choose('r', 'x', null), 0);
});

check('a plan names the texts one key types when they save a press', () => {
	// Two taps of the left index, two rows apart, or one press of the right one.
	const layout = {
		id: 'chord',
		rows: rowsOf({ KeyR: ['a'], KeyV: ['b'], KeyJ: ['ab'] })
	};
	const plan = engine.typingPlan(layout, engine.ngramsFromText('ab ab'));
	assert.deepEqual(plan.chords, ['ab']);
	assert.deepEqual(plan.ways.get('ab')[0].keys, [plan.board.index.get('KeyJ')]);
});

// =============================
// ======= 2/ typingRows =======
// =============================

/** A way of a report: its kind, steps « code level », and count. */
const way = (kind, steps, count) => ({
	kind,
	steps: steps.split(', ').map((step) => step.split(' ')),
	count
});
/** The part of an analysis typingRows reads. */
const report = (paths, chords = {}) => ({ typing: { paths, chords } });
const LETTERS = { id: 'letters', rows: rowsOf({ KeyA: ['a', 'A'], KeyS: ['s'], KeyD: ['d'] }) };

check('a row for each character with a choice or a text of its own, the busiest first', () => {
	const result = report(
		{
			b: [way('direct', 'KeyS base', 1), way('direct', 'KeyD base', 1)],
			// Never typed; typed one way; typed one way as a text.
			never: [way('direct', 'KeyS base', 0), way('direct', 'KeyD base', 0)],
			one: [way('direct', 'KeyS base', 50)],
			ab: [way('chord', 'KeyD base', 4)],
			c: [way('direct', 'KeyS base', 6), way('altgr', 'KeyA altgr', 2)],
			a: [way('direct', 'KeyA base', 2), way('direct', 'KeyD base', 0)]
		},
		{ ab: 4 }
	);
	const rows = engine.typingRows(result, LETTERS);
	// « a » and « b » are typed as often: the first in the alphabet leads.
	assert.deepEqual(
		rows.map(({ char, count }) => [char, count]),
		[
			['c', 8],
			['ab', 4],
			['a', 2],
			['b', 2]
		]
	);
	assert.deepEqual(rows[0].ways, [
		{ kind: 'direct', keys: 's', share: 75 },
		{ kind: 'altgr', keys: 'AltGr+a', share: 25 }
	]);
	assert.deepEqual(rows[1].ways, [{ kind: 'chord', keys: 'd', share: 100 }]);
	assert.deepEqual(engine.typingRows(result, LETTERS, 2), rows.slice(0, 2));
	assert.deepEqual(engine.typingRows(result, LETTERS, 0), []);
	assert.deepEqual(engine.typingRows(result, LETTERS, 9), rows);
});

/** The keys a layout writes for one way typed by these steps. */
function keysOf(layout, steps) {
	const ways = [way('direct', steps, 1), way('direct', 'KeyZ base', 1)];
	return engine.typingRows(report({ x: ways }), layout)[0].ways[0].keys;
}

check('a key is written with what it types, after its held modifiers', () => {
	assert.equal(keysOf(LETTERS, 'KeyA base'), 'a');
	assert.equal(keysOf(LETTERS, 'KeyA shift'), 'Shift+a');
	assert.equal(keysOf(LETTERS, 'KeyA altgr'), 'AltGr+a');
	assert.equal(keysOf(LETTERS, 'KeyA shift_altgr'), 'Shift+AltGr+a');
	assert.equal(keysOf(LETTERS, 'KeyA altgr, KeyS base'), 'AltGr+a s');
});

check('the space, a dead key and a key without a character are written as their key shows', () => {
	const layout = {
		id: 'signs',
		rows: rowsOf({
			Space: [' '],
			KeyQ: [{ dead: 'circumflex' }],
			KeyW: [{ dead: 'silent' }],
			KeyE: [{ dead: 'undefined_state' }],
			KeyR: [null, 'R'],
			KeyT: ['']
		}),
		// The terminator is a combining accent: its key shows the bare one.
		dead: { circumflex: { ' ': '\u0302', e: 'ê' }, silent: { e: 'ë' } }
	};
	assert.equal(keysOf(layout, 'Space base'), '␣');
	assert.equal(keysOf(layout, 'KeyQ base, Space base'), '^ ␣');
	// Nothing to show: the key's code.
	assert.equal(keysOf(layout, 'KeyW base'), 'KeyW');
	assert.equal(keysOf(layout, 'KeyE base'), 'KeyE');
	assert.equal(keysOf(layout, 'KeyR shift'), 'Shift+KeyR');
	assert.equal(keysOf(layout, 'KeyT base'), 'KeyT');
	assert.equal(keysOf(layout, 'KeyY base'), 'KeyY');
	assert.equal(
		keysOf({ id: 'bare', rows: rowsOf({ KeyQ: [{ dead: 'x' }] }) }, 'KeyQ base'),
		'KeyQ'
	);
	assert.equal(keysOf({ id: 'empty' }, 'KeyQ base'), 'KeyQ');
});

check('a repeat key is written with its own label on its level alone', () => {
	const layout = {
		id: 'repeat',
		rows: rowsOf({ KeyA: ['a'] }),
		context: { KeyA: [null, null, { repeat: 1 }, null] }
	};
	assert.equal(keysOf(layout, 'KeyA altgr'), 'AltGr+↻');
	assert.equal(keysOf(layout, 'KeyA shift'), 'Shift+a');
});

check('a layout with levels of its own writes the names of its modifiers', () => {
	const holding = (label, code) => ({ label, for_left_hand: [code], for_right_hand: [code] });
	const layout = {
		id: 'neo',
		levels: [
			{ id: 'plain' },
			{ id: 'capital', shift: true },
			{ id: 'signs', hold: ['mod3'] },
			{ id: 'greek', shift: true, hold: ['mod3'] },
			{ id: 'maths', hold: ['mod3', 'mod4'] }
		],
		modifiers: { mod3: holding('Mod3', 'CapsLock'), mod4: holding('Mod4', 'AltRight') },
		rows: { KeyA: ['a', 'A', '…', 'α', '∀'] },
		context: { KeyA: [null, null, null, null, null], KeyS: [null, null, null, null, { repeat: 2 }] }
	};
	assert.equal(keysOf(layout, 'KeyA plain'), 'a');
	assert.equal(keysOf(layout, 'KeyA capital'), 'Shift+a');
	assert.equal(keysOf(layout, 'KeyA signs'), 'Mod3+a');
	assert.equal(keysOf(layout, 'KeyA greek'), 'Shift+Mod3+a');
	assert.equal(keysOf(layout, 'KeyA maths'), 'Mod3+Mod4+a');
	assert.equal(keysOf(layout, 'KeyS maths'), 'Mod3+Mod4+↻²');
});

check('an analysis gives its rows', () => {
	const result = engine.measure(TWICE, TWICE_TEXT);
	// Once after « r » by the right hand, once after « u » by the left.
	assert.deepEqual(engine.typingRows(result, TWICE), [
		{
			char: 'x',
			count: 2,
			ways: [
				{ kind: 'direct', keys: 'x', share: 50 },
				{ kind: 'direct', keys: 'x', share: 50 }
			]
		}
	]);
});

check('a page without the key legend is refused', () => {
	const bare = loadAnalysis({ globals: { KEY_LEGEND: undefined } }).engine;
	assert.throws(() => bare.typingRows(report({}), LETTERS), {
		message: 'layout_analysis: typingRows needs the shared key legend (key_legend.js)'
	});
});
