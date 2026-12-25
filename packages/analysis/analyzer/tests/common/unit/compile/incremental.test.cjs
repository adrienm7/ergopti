// packages/analysis/analyzer/tests/common/unit/compile/incremental.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Compile, Changed Cells
 * DESCRIPTION:
 * scoreSession() compiles each trial from the current layout and must give,
 * list for list, the ways a whole compile gives. The ways a trial gives when
 * cells change are pinned here by hand, with how the trial says it compiled
 * ('none', 'incremental' or 'whole').
 *
 * WHAT IS CHECKED:
 * 1. Cells: the changed characters, texts and dead keys take their new ways
 *    and those that do not change keep theirs, added and removed keys
 *    included.
 * 2. No change: equal cells and rules in other objects compile nothing.
 * 3. Substitutes, distinct characters and the accent rule.
 * 4. Repeat and magic keys, compiled whole.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const {
	dead,
	layoutOf,
	waysOf,
	plainWay,
	readable,
	trialRunner
} = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('compile: incremental');
const { engine } = loadAnalysis({
	change(data) {
		data.model.substitutions = { '—': '-', '─': '—', '…': '...', '½': '1/2' };
	}
});
const ISO = engine.keyboard('iso');
const [A, S, D, F] = ['KeyA', 'KeyS', 'KeyD', 'KeyF'].map((code) => ISO.index.get(code));
const CORPUS = engine.ngramsFromText('sad fee add safe deaf');
const tried = trialRunner(engine, CORPUS);

// =========================
// ======= 1/ Cells =======
// =========================

check('two characters that swap keys swap their ways, the others keep theirs', () => {
	const compiled = tried(
		layoutOf({ KeyA: ['a', 'A'], KeyS: ['s', 'S'], KeyD: ['d', 'a'] }),
		layoutOf({ KeyA: ['s', 'A'], KeyS: ['a', 'S'], KeyD: ['d', 'a'] })
	);
	assert.deepEqual(waysOf(compiled, 'a'), [`${S} 0`, `${D} 1`]);
	assert.deepEqual(waysOf(compiled, 's'), [`${A} 0`]);
	assert.deepEqual(waysOf(compiled, 'A'), [`${A} 1`]);
	assert.deepEqual(waysOf(compiled, 'd'), [`${D} 0`]);
	assert.equal(compiled.distinct, 5);
});

check('a character taken off its last key is typed no more, a new one is', () => {
	const compiled = tried(
		layoutOf({ KeyA: ['a'], KeyS: ['s', null, 's'] }),
		layoutOf({ KeyA: ['f'], KeyS: ['s', null, null] })
	);
	assert.deepEqual([...compiled.ways.keys()].sort(), ['f', 's']);
	assert.deepEqual([...compiled.best.keys()].sort(), ['f', 's']);
	assert.deepEqual(waysOf(compiled, 's'), [`${S} 0`]);
});

check('a key added or removed changes the ways of its characters alone', () => {
	const two = layoutOf({ KeyA: ['a', 'A'], KeyS: ['s', 'a'] });
	const one = layoutOf({ KeyA: ['a', 'A'] });
	const added = tried(one, two);
	assert.deepEqual(waysOf(added, 'a'), [`${A} 0`, `${S} 1`]);
	assert.deepEqual(waysOf(added, 's'), [`${S} 0`]);
	const removed = tried(two, one);
	assert.deepEqual(waysOf(removed, 'a'), [`${A} 0`]);
	assert.equal(removed.ways.has('s'), false);
	assert.equal(removed.ways.has('A'), true);
});

check('a key the board lacks changes nothing, added, changed or removed', () => {
	const cells = (extra) => layoutOf({ KeyA: ['a'], KeyS: ['s'], ...extra });
	for (const [from, to] of [
		[{}, { IntlYen: ['a'] }],
		[{ IntlYen: ['a'] }, { IntlYen: ['s'] }],
		[{ IntlYen: ['a'] }, {}]
	])
		assert.deepEqual(waysOf(tried(cells(from), cells(to), 'none'), 'a'), [`${A} 0`]);
});

check('a text cell that changes takes its new way and its characters', () => {
	const compiled = tried(
		layoutOf({ KeyA: ['a', 'où', null, 'ee'], KeyS: ['s'] }),
		layoutOf({ KeyA: ['a', 'xy', 'où', 'ee'], KeyS: ['s'] })
	);
	assert.deepEqual(waysOf(compiled, 'où'), [`${A} 2`]);
	assert.deepEqual(waysOf(compiled, 'xy'), [`${A} 1`]);
	assert.deepEqual(waysOf(compiled, 'ee'), [`${A} 3`]);
	assert.equal(compiled.texts.get('xy')[0].width, 2);
	// a, s, x, y, o, ù, e.
	assert.equal(compiled.distinct, 7);
	const removed = tried(
		layoutOf({ KeyA: ['a', 'où', null, 'ee'] }),
		layoutOf({ KeyA: ['a', '', null, 'ee'] })
	);
	assert.deepEqual([...removed.texts.keys()], ['ee']);
	assert.equal(removed.distinct, 2);
});

check('a character typed as an empty text before keeps its ways', () => {
	const compiled = tried(layoutOf({ KeyA: ['', 'a'] }), layoutOf({ KeyA: ['s', 'a'] }));
	assert.deepEqual([...compiled.ways.keys()].sort(), ['a', 's']);
	assert.equal(compiled.texts.size, 0);
});

check('a dead key that moves takes every character behind it along, texts too', () => {
	const table = {
		one: { e: 'é', s: 'ss', d: dead('two'), 'dead:lone': 'ł' },
		two: { e: 'è' },
		lone: { e: 'ë' }
	};
	const compiled = tried(
		layoutOf(
			{ KeyA: [dead('one'), dead('lone')], KeyS: ['s'], KeyD: ['d'], KeyF: ['e', 'f'] },
			table
		),
		layoutOf(
			{ KeyA: ['f', dead('lone')], KeyS: ['s'], KeyD: ['d'], KeyF: ['e', dead('one')] },
			table
		)
	);
	assert.deepEqual(waysOf(compiled, 'é'), [`${F}+${F} 1+0`]);
	assert.deepEqual(waysOf(compiled, 'ss'), [`${F}+${S} 1+0`]);
	assert.deepEqual(waysOf(compiled, 'è'), [`${F}+${D}+${F} 1+0+0`]);
	assert.deepEqual(waysOf(compiled, 'ł'), [`${F}+${A} 1+1`]);
	assert.deepEqual(waysOf(compiled, 'ë'), [`${A}+${F} 1+0`]);
	assert.deepEqual(waysOf(compiled, 'f'), [`${A} 0`]);
	const way = compiled.best.get('é');
	assert.deepEqual(plainWay(way), {
		keys: [F, F],
		layers: [1, 0],
		shift: 1,
		altgr: 0,
		held: [],
		dead: true,
		cost: 2.5,
		level: 'one/base',
		state: 'one'
	});
});

check('a composed way compiled again is filled in: holds, width, closing thumb', () => {
	const altgr = ISO.index.get('AltRight');
	const space = ISO.index.get('Space');
	const table = { hat: { ' ': '^', e: 'ee', a: 'â' } };
	const compiled = tried(
		layoutOf({ KeyA: ['a', null, dead('hat')], KeyS: [null, null, 'e'], Space: [' '] }, table),
		layoutOf(
			{ KeyA: ['a'], KeyD: [null, null, dead('hat')], KeyS: [null, null, 'e'], Space: [' '] },
			table
		)
	);
	assert.deepEqual(plainWay(compiled.best.get('^')), {
		keys: [D, space],
		layers: [2, 0],
		shift: 0,
		altgr: 1,
		held: [altgr],
		dead: true,
		cost: 2.5,
		level: 'hat/base',
		state: 'hat',
		terminated: true
	});
	assert.deepEqual(compiled.texts.get('ee').map(plainWay), [
		{
			keys: [D, S],
			layers: [2, 2],
			shift: 0,
			altgr: 2,
			held: [altgr, altgr],
			dead: true,
			cost: 3,
			level: 'hat/altgr',
			state: 'hat',
			width: 2
		}
	]);
	assert.equal('terminated' in compiled.best.get('â'), false);
	assert.equal('width' in compiled.best.get('â'), false);
});

check('a sequence closed by the right thumb is marked when compiled again', () => {
	const options = { keyboard: 'corne' };
	const table = { hat: { n: '^', e: 'ê' } };
	const rows = (first, second) => ({ KeyA: [first], KeyS: [second], KeyD: ['e'], Convert: ['n'] });
	const compiled = trialRunner(
		engine,
		CORPUS,
		options
	)(layoutOf(rows(dead('hat'), 's'), table), layoutOf(rows('s', dead('hat')), table));
	const { index } = engine.keyboard('corne');
	assert.deepEqual(compiled.best.get('^').keys, [index.get('KeyS'), index.get('Convert')]);
	assert.equal(compiled.best.get('^').terminated, true);
	assert.equal('terminated' in compiled.best.get('ê'), false);
});

// =============================
// ======= 2/ No change =======
// =============================

check('equal cells and rules in other objects compile nothing', () => {
	const build = () =>
		layoutOf(
			{ KeyA: ['a', dead('one'), null, 'où'], KeyS: ['e'] },
			{ one: { e: 'é', a: dead('two') }, two: { e: 'è' } }
		);
	const session = engine.scoreSession(build(), CORPUS, {});
	const trial = session.trial(build());
	assert.equal(trial.compile, 'none');
	assert.equal(trial.changed, 0);
	assert.equal(trial.total, session.total);
	assert.deepEqual(waysOf(trial.compiled, 'è'), [`${A}+${A}+${S} 1+0+0`]);
	const whole = engine.compileWays(engine.layoutFromRows(build()), ISO, null);
	assert.deepEqual(readable(trial.compiled), readable(whole));
});

check('an empty text in place of nothing compiles nothing', () => {
	const compiled = tried(layoutOf({ KeyA: ['a'] }), layoutOf({ KeyA: ['a', ''] }), 'none');
	assert.deepEqual([...compiled.ways.keys()], ['a']);
});

check('an empty key, an empty state and an absent one read alike', () => {
	const cells = { KeyA: ['a', dead('one')], KeyS: ['e'] };
	const table = { one: { e: 'é' } };
	const bare = layoutOf(cells, table);
	const padded = layoutOf({ ...cells, KeyD: [] }, { ...table, two: {} });
	assert.equal(tried(bare, padded, 'none').distinct, 3);
	assert.equal(tried(padded, bare, 'none').distinct, 3);
});

// =================================================
// ======= 3/ Substitutes, characters, accents =======
// =================================================

check('the substitutes follow their plain form, and leave with it', () => {
	const build = (cell, other) => layoutOf({ KeyA: [cell], KeyS: [other], KeyD: ['d'] });
	const moved = tried(build('-', 's'), build('s', '-'));
	for (const char of ['-', '—', '─']) assert.deepEqual(waysOf(moved, char), [`${S} 0`]);
	assert.equal(moved.best.get('—').substituted, true);
	assert.equal(moved.best.get('-').substituted, undefined);
	assert.equal(moved.distinct, 3);
	const gone = tried(build('-', 's'), build('a', 's'));
	assert.deepEqual([...gone.ways.keys()].sort(), ['a', 'd', 's']);
	assert.deepEqual([...gone.best.keys()].sort(), ['a', 'd', 's']);
	// A substitute the layout now types itself, and the reverse.
	const own = tried(build('-', 's'), build('-', '—'));
	assert.deepEqual(waysOf(own, '—'), [`${S} 0`]);
	assert.equal(own.best.get('—').substituted, undefined);
	assert.deepEqual(waysOf(own, '─'), [`${S} 0`]);
	const lost = tried(build('-', '—'), build('-', 's'));
	assert.equal(lost.best.get('—').substituted, true);
	assert.deepEqual(waysOf(lost, '─'), [`${A} 0`]);
});

check('a substitute of three characters is made again when one of them moves', () => {
	const dots = tried(
		layoutOf({ KeyA: ['.'], KeyS: ['s'] }),
		layoutOf({ KeyA: ['s'], KeyS: [null, '.'] })
	);
	assert.deepEqual(waysOf(dots, '…'), [`${S}+${S}+${S} 1+1+1`]);
	assert.equal(dots.best.get('…').cost, 4.5);
	assert.equal(dots.best.get('…').level, 'shift');
});

check('a substitute whose plain form lost a character leaves', () => {
	const build = (last) => layoutOf({ KeyA: ['1'], KeyS: ['/'], KeyD: [last] });
	assert.deepEqual(waysOf(tried(build('d'), build('2')), '½'), [`${A}+${S}+${D} 0+0+0`]);
	assert.equal(tried(build('2'), build('d')).ways.has('½'), false);
});

check('the accent rule counts again the letters whose base letter moved', () => {
	// ê is A then D. With e on D it is mnemonic; with e on S it is not.
	const table = { hat: { d: 'ê', s: 'Ê' } };
	const build = (d, s) => layoutOf({ KeyA: [dead('hat')], KeyD: [d, 'd'], KeyS: [s, 's'] }, table);
	const shares = (layout) => engine.analyse(layout, CORPUS, {}).metrics.simplicity;
	const session = engine.scoreSession(build('e', 'a'), CORPUS, { weights: { simplicity: 1 } });
	const trial = session.trial(build('a', 'e'));
	assert.equal(trial.compile, 'incremental');
	// Shift+d ends ê on D, Shift+s ends Ê on S: one of the two is on e's key either way.
	assert.deepEqual(trial.compiled.accents, { accented: 2, mnemonic: 1 });
	assert.equal(shares(build('a', 'e')), 50);
	const none = session.trial(build('a', 'f'));
	assert.deepEqual(none.compiled.accents, { accented: 2, mnemonic: 0 });
	assert.equal(shares(build('a', 'f')), 0);
	none.commit();
	assert.deepEqual(session.trial(build('e', 'E')).compiled.accents, { accented: 2, mnemonic: 2 });
	// ê on a key of its own is measured no more.
	assert.deepEqual(session.trial(build('ê', 'E')).compiled.accents, { accented: 1, mnemonic: 1 });
});

// ===============================
// ======= 4/ Context keys =======
// ===============================

check('a layout with a repeat key, before or after, is compiled whole', () => {
	const plainLayout = layoutOf({ KeyA: ['a'], KeyS: ['s'] });
	const repeats = {
		...layoutOf({ KeyA: ['s'], KeyS: ['a'] }),
		context: { KeyD: [{ repeat: 1 }, null, null, null] }
	};
	assert.equal(tried(plainLayout, repeats, 'whole').context.keys.length, 1);
	assert.equal(tried(repeats, plainLayout, 'whole').context, null);
});

check('committed trials go on from the layout committed, a whole compile among them', () => {
	const build = (cells, more) =>
		layoutOf(
			Object.fromEntries(['KeyA', 'KeyS', 'KeyD'].map((code, i) => [code, [cells[i]]])),
			{},
			more
		);
	const repeats = { context: { KeyF: [{ repeat: 1 }, null, null, null] } };
	const steps = [
		build('asd'),
		build('sad'),
		build('das'),
		build('dsa', repeats),
		build('sda'),
		build('ads'),
		build('asd'),
		build('fsd'),
		build('sfd')
	];
	const session = engine.scoreSession(steps[0], CORPUS, {});
	const wholes = [];
	for (const layout of steps.slice(1)) {
		const trial = session.trial(layout);
		const whole = engine.compileWays(engine.layoutFromRows(layout), ISO, null);
		assert.deepEqual(readable(trial.compiled), readable(whole));
		if (trial.compile === 'whole') wholes.push([trial.compiled, readable(whole)]);
		trial.commit();
	}
	// Only a trial compiled in part lends its lists to the next one: what a
	// whole compile gave reads the same after the trials that started from it.
	assert.equal(wholes.length, 2);
	for (const [compiled, given] of wholes) assert.deepEqual(readable(compiled), given);
});
