// packages/analysis/analyzer/tests/common/unit/session/walks.test.cjs

/**
 * ==============================================================================
 * MODULE: Score Session, Walk By Walk
 * DESCRIPTION:
 * A score session answers for a layout a few cells away from its current one
 * by walking only what changed. {analyzer}/layout-analysis.md promises
 * the total a whole analysis gives, so seeded walks over tiny layouts hold
 * every trial, dropped or committed, to a separate measure of its layout, with
 * a weight on every scored metric so that no counter can drift unseen.
 *
 * WHAT IS CHECKED:
 * 1. Stream: layouts typing every character one way (levels, a dead key, a
 *    substitute, characters they cannot type) walk the changed characters'
 *    n-grams alone.
 * 2. Context: layouts with several ways per character walk the changed
 *    contexts alone.
 * 3. Whole: a trial that adds or removes a choice or a chord walks everything.
 * 4. The number of characters a trial reports as changed, read on two
 *    separate typing plans.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const {
	aloneWith,
	assertNear,
	copyRows,
	filledPlaces,
	seeded
} = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: walks');
const { engine } = loadAnalysis();

const TRIALS = 14;
const LEVELS = 4;
const CODES = (
	'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK ' +
	'KeyL Semicolon KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash Digit1 BracketLeft'
).split(' ');
// Typed by a cell of their own; the full stop also makes the « … » below.
const LETTERS = Array.from('abcdef.');

// ===========================
// ======= 1/ Helpers ========
// ===========================

// Every scored metric weighs something, each its own amount.
const WEIGHTS = Object.fromEntries(
	Object.entries(engine.METRICS)
		.filter(([, metric]) => metric.better !== 'none')
		.map(([id], i) => [id, 0.5 + Math.sqrt(i + 2)])
);
const OPTIONS = { keyboard: 'ortho', weights: WEIGHTS };

const alone = aloneWith(engine);
/** The total of a layout measured alone. */
const totalAlone = (layout, ngrams) => alone(layout, ngrams, OPTIONS);

/** What decides how a way is typed: its keys, held modifiers and dead key. */
const signature = (ways) =>
	JSON.stringify((ways || []).map((way) => [way.keys, way.shift, way.held, way.dead]));

/** How many corpus characters two layouts type differently, plus one when their chords differ. */
function changedCount(before, after, ngrams) {
	const [was, now] = [before, after].map((layout) => engine.typingPlan(layout, ngrams, OPTIONS));
	const characters = Object.keys(ngrams.chars).filter(
		(char) => signature(was.ways.get(char)) !== signature(now.ways.get(char))
	).length;
	const chords = (plan) =>
		JSON.stringify(plan.chords.map((chord) => [chord, signature(plan.ways.get(chord))]));
	return characters + (chords(was) === chords(now) ? 0 : 1);
}

/** Seeded lines of characters, doubled and tripled ones among them. */
function randomText(random, characters) {
	const lines = [];
	for (let i = 0; i < 9; i++) {
		let line = '';
		for (let j = 0; j < 8; j++) {
			const char = characters[Math.floor(random() * characters.length)];
			line += random() < 0.2 ? char.repeat(3) : char;
		}
		lines.push(line);
	}
	return lines.join('\n');
}

/** A layout of the letters on random free cells, then of the given extra cells. */
function randomLayout(random, extra, dead) {
	const rows = { Space: [' ', null, null, null] };
	for (const code of CODES) rows[code] = Array(LEVELS).fill(null);
	for (const cell of LETTERS.concat(extra)) {
		let row;
		let level;
		do {
			row = rows[CODES[Math.floor(random() * CODES.length)]];
			level = random() < 0.6 ? 0 : Math.floor(random() * LEVELS);
		} while (row[level] !== null);
		row[level] = cell;
	}
	return { id: 'walk', rows, dead };
}

/** The layout with two cells of two keys exchanged, one of them typing something. */
function swapped(random, layout) {
	const rows = copyRows(layout.rows);
	const filled = filledPlaces(rows, CODES);
	const [from, level] = filled[Math.floor(random() * filled.length)];
	const to = CODES[Math.floor(random() * CODES.length)];
	const other = random() < 0.3 ? Math.floor(random() * LEVELS) : level;
	[rows[from][level], rows[to][other]] = [rows[to][other], rows[from][level]];
	return { ...layout, rows };
}

/**
 * Walks one session: each trial against its layout measured alone, half of
 * them committed, some committed after a later trial.
 * @param {function(): number} random - The session's generator.
 * @param {object} first - The first layout.
 * @param {object} ngrams - The corpus.
 * @param {function(object): object} next - A neighbour of a layout.
 * @param {string[]} kinds - Receives each trial's walk.
 */
function walkSession(random, first, ngrams, next, kinds) {
	let current = first;
	let kept = totalAlone(first, ngrams);
	let dropped = null;
	const session = engine.scoreSession(first, ngrams, OPTIONS);
	assertNear(session.total, kept, 'first layout');
	for (let i = 0; i < TRIALS; i++) {
		const layout = next(current);
		const trial = session.trial(layout);
		const expected = totalAlone(layout, ngrams);
		assertNear(trial.total, expected, `trial ${i} (${trial.walk})`);
		assert.equal(trial.changed, changedCount(current, layout, ngrams), `trial ${i}: changed`);
		kinds.push(trial.walk);
		const choice = random();
		if (choice < 0.5) {
			trial.commit();
			current = layout;
			kept = expected;
			dropped = null;
		} else if (choice < 0.65 && dropped !== null) {
			// A trial committed after a later one.
			dropped.trial.commit();
			current = dropped.layout;
			kept = dropped.expected;
			dropped = null;
		} else dropped = { trial, layout, expected };
		assertNear(session.total, kept, `after trial ${i}`);
	}
}

// =============================
// ======= 2/ One way each =====
// =============================

check('characters with one way each: the changed characters are walked', () => {
	const kinds = [];
	for (const seed of [1, 2, 3, 4]) {
		const random = seeded(seed);
		// « … » is typed as three full stops, « ? » not at all, « é » by the dead key.
		const ngrams = engine.ngramsFromText(randomText(random, Array.from('abcdefé.…? ')));
		const first = randomLayout(random, [{ dead: 'acute' }], { acute: { e: 'é' } });
		walkSession(random, first, ngrams, (layout) => swapped(random, layout), kinds);
	}
	assert.deepEqual([...new Set(kinds)], ['stream']);
});

// ===============================
// ======= 3/ Several ways =======
// ===============================

check('characters with several ways: the changed contexts are walked', () => {
	const kinds = [];
	for (const seed of [11, 12, 13]) {
		const random = seeded(seed);
		const ngrams = engine.ngramsFromText(randomText(random, Array.from('abcdefé.? ')));
		const first = randomLayout(random, ['a', 'b', 'e', 'é', { dead: 'acute' }], {
			acute: { e: 'é' }
		});
		walkSession(random, first, ngrams, (layout) => swapped(random, layout), kinds);
	}
	assert.ok(kinds.every((kind) => kind === 'context' || kind === 'whole'));
	const contexts = kinds.filter((kind) => kind === 'context').length;
	assert.ok(contexts > kinds.length / 2, `${contexts} contexts of ${kinds.length}`);
});

// ==================================
// ======= 4/ Choices and chords ====
// ==================================

check('a choice or a chord that comes and goes: walked whole', () => {
	const kinds = [];
	for (const seed of [21, 22, 23]) {
		const random = seeded(seed);
		const ngrams = engine.ngramsFromText(`${randomText(random, LETTERS)}\nababcdcdabcd`);
		const first = randomLayout(random, ['ab'], {});
		// Adds a second « a » or the text « cd », takes them off, or moves a cell.
		const next = (layout) => {
			const moved = swapped(random, layout);
			const pick = random();
			if (pick < 0.4) return moved;
			moved.rows.Digit1 = [null, null, null, pick < 0.6 ? 'a' : pick < 0.8 ? 'cd' : null];
			return moved;
		};
		walkSession(random, first, ngrams, next, kinds);
	}
	assert.ok(kinds.filter((kind) => kind === 'whole').length >= 10, kinds.join());
});
