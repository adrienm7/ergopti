// packages/analysis/analyzer/tests/common/unit/planner/session.test.cjs

/**
 * ==============================================================================
 * MODULE: The Incremental Plan Against a Plan From Nothing
 * DESCRIPTION:
 * A score session plans each trial from the current plan and decides again only
 * what a changed character can reach. the layout analysis document
 * promises the result of a plan made from nothing, so every trial of these
 * seeded walks over tiny layouts, whose characters have several ways, is held
 * to a separate analysis of the same layout.
 *
 * WHAT IS CHECKED:
 * 1. Score: a trial's total is the score of the layout measured alone, after
 *    trials that are committed, dropped, or committed late.
 * 2. Report: a trial's typing paths and chords are those of the layout measured
 *    alone, count for count.
 * 3. Kinds: the walks go through the incremental plan (« context »), and the
 *    session counts exactly the characters whose ways changed.
 * 4. Sets of characters with a choice: a trial that changes the set does not
 *    cost the current plan its place, up to PARTITIONS_KEPT sets.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { at, engineOf, layoutOf } = require('../lib/analysis_planner_reference.cjs');
const { copyRows, filledPlaces, seeded } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('planner: session');
const { engine } = loadAnalysis();

// Relative gap allowed between two orders of the same float sums.
const FLOAT_TOLERANCE = 1e-9;
const SESSIONS = 7;
// The sets of characters with several ways a corpus keeps its n-grams sorted by.
const PARTITIONS_KEPT = 64;
const TRIALS = 12;
// Fewer incremental plans than this would prove little.
const LEAST_CONTEXT_WALKS = 40;

const KEYBOARD = 'ortho';
const CODES = (
	'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK ' +
	'KeyL Semicolon KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash'
).split(' ');
const LETTERS = Array.from('abcdefgh');
const LEVELS = 4;

// ===========================
// ======= 1/ Helpers ========
// ===========================

/** Whether two numbers are the same, to rounding. */
const near = (a, b) => Math.abs(a - b) <= FLOAT_TOLERANCE * Math.max(1, Math.abs(b));

// Any text QWERTY costs points on: a total does not read the reference, but
// score() refuses a result without one.
const BASIS = engine.analyse(
	engine.libraryLayouts().find((layout) => layout.id === engine.referenceLayout()),
	engine.ngramsFromText('minimum decade')
).referenceBasis;

/** A layout's score and typing report, measured alone by a new plan. */
function measuredAlone(layout, ngrams) {
	const result = engine.measure(layout, ngrams, { keyboard: KEYBOARD });
	return {
		total: engine.score({ ...result, referenceBasis: BASIS }).total,
		typing: result.typing
	};
}

/** Asserts a trial reads as its layout measured alone, and gives that total. */
function sameAsAlone(trial, layout, ngrams, what) {
	const alone = measuredAlone(layout, ngrams);
	assert.ok(near(trial.total, alone.total), `${what}: ${trial.total}, alone ${alone.total}`);
	const { paths, chords, alternatives } = trial.typing();
	assert.deepEqual(chords, alone.typing.chords, `${what}: chords`);
	assert.equal(alternatives, alone.typing.alternatives, `${what}: alternatives`);
	const byKeys = (rows) =>
		new Map(rows.map(({ kind, steps, count }) => [JSON.stringify([kind, steps]), count]));
	assert.deepEqual(
		Object.keys(paths).sort(),
		Object.keys(alone.typing.paths).sort(),
		`${what}: characters reported`
	);
	for (const [char, rows] of Object.entries(paths)) {
		const [mine, theirs] = [byKeys(rows), byKeys(alone.typing.paths[char])];
		for (const id of new Set([...mine.keys(), ...theirs.keys()]))
			assert.ok(
				near(mine.get(id) || 0, theirs.get(id) || 0),
				`${what}: ${char} by ${id}: ${mine.get(id)}, alone ${theirs.get(id)}`
			);
	}
	return alone.total;
}

/** The corpus characters, and the outputs of two characters used, whose ways differ. */
function changedTokens(before, after, ngrams) {
	const read = (layout) => {
		const { ways, chords } = engine.typingPlan(layout, ngrams, { keyboard: KEYBOARD });
		const signature = (token) =>
			JSON.stringify(
				(ways.get(token) || []).map((way) => [way.keys, way.shift, way.altgr, way.dead])
			);
		return { signature, chords };
	};
	const [was, now] = [read(before), read(after)];
	return Object.keys(ngrams.chars)
		.concat(now.chords)
		.filter((token) => was.signature(token) !== now.signature(token));
}

// ==============================
// ======= 2/ Seeded walks ======
// ==============================

/** A seeded layout: every letter on the base level, extra ways on the others. */
function randomLayout(random, id) {
	const rows = { Space: [' ', null, null, null] };
	for (const code of CODES) rows[code] = Array(LEVELS).fill(null);
	const place = (cell, level) => {
		for (;;) {
			const row = rows[CODES[Math.floor(random() * CODES.length)]];
			if (row[level] !== null) continue;
			row[level] = cell;
			return;
		}
	};
	for (const letter of LETTERS) place(letter, 0);
	for (const letter of LETTERS.slice(0, 5)) place(letter, Math.floor(random() * LEVELS));
	place({ dead: 'ring' }, 0);
	place('ab', random() < 0.5 ? 0 : 2);
	// c is also the ring's own sign: a way closed by the space bar.
	return {
		id,
		name: id,
		rows,
		dead: { ring: { ' ': random() < 0.7 ? 'c' : '°', d: 'e', f: 'g' } }
	};
}

/** The layout with two cells exchanged, sometimes with a dead-key rule changed. */
function neighbour(random, layout) {
	const rows = copyRows(layout.rows);
	const dead = { ring: { ...layout.dead.ring } };
	if (random() < 0.15) dead.ring.d = dead.ring.d === 'e' ? 'h' : 'e';
	else {
		const filled = filledPlaces(rows, CODES);
		const [from, level] = filled[Math.floor(random() * filled.length)];
		const to = CODES[Math.floor(random() * CODES.length)];
		[rows[from][level], rows[to][level]] = [rows[to][level], rows[from][level]];
	}
	return { ...layout, rows, dead };
}

/** Seeded lines of letters, « ab » often enough to be worth a key of its own. */
function randomText(random) {
	const lines = [];
	for (let i = 0; i < 14; i++) {
		let line = '';
		const length = 1 + Math.floor(random() * 9);
		for (let j = 0; j < length; j++) {
			const pick = random();
			if (pick < 0.1) line += ' ';
			else if (pick < 0.18) line += 'ab';
			else if (pick < 0.2) line += '?';
			else line += LETTERS[Math.floor(random() * LETTERS.length)];
		}
		lines.push(line);
	}
	return lines.join('\n');
}

let contextWalks = 0;
for (let seed = 1; seed <= SESSIONS; seed++)
	check(`seed ${seed}: every trial reads as its layout measured alone`, () => {
		const random = seeded(seed);
		const ngrams = engine.ngramsFromText(randomText(random));
		let current = randomLayout(random, `session-${seed}`);
		const session = engine.scoreSession(current, ngrams, { keyboard: KEYBOARD });
		let { total } = measuredAlone(current, ngrams);
		assert.ok(near(session.total, total), 'the first layout');
		let dropped = null;
		for (let i = 0; i < TRIALS; i++) {
			const what = `seed ${seed}, trial ${i}`;
			const layout = neighbour(random, current);
			const trial = session.trial(layout);
			const alone = sameAsAlone(trial, layout, ngrams, what);
			if (trial.walk === 'context') {
				contextWalks += 1;
				assert.equal(trial.changed, changedTokens(current, layout, ngrams).length, what);
			}
			const next = random();
			if (next < 0.5) {
				trial.commit();
				[current, total] = [layout, alone];
			} else if (next < 0.65 && dropped) {
				// A trial kept after later ones wrote over its plan.
				dropped.trial.commit();
				[current, total] = [dropped.layout, dropped.alone];
			}
			dropped = next < 0.5 ? null : { trial, layout, alone };
			assert.ok(near(session.total, total), `${what}: kept`);
		}
	});

check('the seeded walks plan from the plan before', () => {
	assert.ok(contextWalks >= LEAST_CONTEXT_WALKS, `only ${contextWalks} incremental plans`);
});

// =====================================
// ======= 3/ Characters of a choice ===
// =====================================

check('a character that gains a way is typed by it where it costs least', () => {
	// « x » after « k » is an SFB on KeyI. Shift costs 10 and a pinky's press of
	// 50, AltGr 10 and 20: the way gained is the last out of context.
	const engine = engineOf({ sfb: 1, pinky_load: 0.5 });
	const ngrams = engine.ngramsFromText('kx\nkx\nx');
	const options = { keyboard: KEYBOARD, weights: { modifier_usage: 0.1, altgr_usage: 0.2 } };
	const two = { KeyK: 'k', KeyI: 'x', KeyR: at(1, 'x') };
	const three = { ...two, KeyC: at(2, 'x') };
	const typed = (session, keys) => {
		const trial = session.trial(layoutOf(keys));
		assert.equal(trial.walk, 'context');
		return trial.typing().paths.x.map(({ steps, count }) => [steps[0][0], count]);
	};
	assert.deepEqual(typed(engine.scoreSession(layoutOf(two), ngrams, options), three), [
		['KeyI', 1],
		['KeyC', 2]
	]);
	assert.deepEqual(typed(engine.scoreSession(layoutOf(three), ngrams, options), two), [
		['KeyI', 1],
		['KeyR', 2]
	]);
});

check('the current plan is kept beside the sets the trials bring', () => {
	const engine = engineOf({ sfb: 1 });
	const letters = Array.from('abcdefg');
	/** The letters on the home and top rows, those of the set on Shift too. */
	const layoutWith = (set, moved) => {
		const keys = { [moved ? 'Slash' : 'KeyM']: 'h' };
		letters.forEach((letter, i) => {
			keys[CODES[i]] = letter;
			if (set & (1 << i)) keys[CODES[i + 10]] = at(1, letter);
		});
		return layoutOf(keys);
	};
	/** The walk of a small move once `others` sets were tried from the first. */
	const walkAfter = (others) => {
		const session = engine.scoreSession(layoutWith(1), engine.ngramsFromText(letters.join('')), {
			keyboard: KEYBOARD
		});
		for (let set = 2; set < 2 + others; set++) session.trial(layoutWith(set));
		return session.trial(layoutWith(1, true)).walk;
	};
	assert.equal(walkAfter(1), 'context');
	assert.equal(walkAfter(PARTITIONS_KEPT - 1), 'context');
	assert.equal(walkAfter(PARTITIONS_KEPT), 'whole');
});

check('the characters no key types are counted beside a choice', () => {
	const engine = engineOf({ sfb: 1 });
	const layout = layoutOf({ KeyK: 'k', KeyI: 'x', KeyR: at(1, 'x') });
	const { coverage } = engine.measure(layout, engine.ngramsFromText('kx?\n?x\n!'), {
		keyboard: KEYBOARD
	});
	assert.equal(coverage.unsupported, 3);
	assert.deepEqual(coverage.unsupportedChars, { '?': 2, '!': 1 });
});
