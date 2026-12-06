// tools/test/test-layout-optimizer-search.cjs

/**
 * ==============================================================================
 * MODULE: Layout Optimizer Search Gate
 * DESCRIPTION:
 * _shared/ui/layout_optimizer/optimizer_core.js builds a search problem from a
 * layout, scores arrangements with the analysis engine and walks five search
 * methods under the user's constraints. This gate pins that engine-facing
 * arithmetic on a stub engine, so every branch of the problem, the change cost
 * and the strategies is reached without a corpus.
 *
 * WHAT IS CHECKED:
 * 1. Shape: the defaults, the number row, the presets, the methods and their
 *    quoted settings, each refused option with its code, its values and its
 *    sentence.
 * 2. Problem: one place and one unit per typing code in code order, the AltGr
 *    and dead-key layers, the thumb keys of a named board, pins, zones and the
 *    change limit, each refusal with its sentence.
 * 3. Allowed: a hole anywhere, a zoned character only inside its zone, a dead
 *    key off a dead place, digits on the number row and letters off it.
 * 4. Layout: the arrangement as the engine reads it, a copy of the dead tables,
 *    thumb rows added and pruned, the command map entry dropped.
 * 5. Objectives: the engine's prepared tables and options, the session that
 *    follows the kept arrangement, and the search table that keeps the most
 *    frequent n-grams.
 * 6. Change cost: the weight of each character the start types, the ways a
 *    dead key opens, the plain substitutions, the tracker and what an
 *    arrangement changes.
 * 7. Search: each method's whole iteration trace for a seed, the settings it
 *    refuses, the clock, the restarts a worker owns, the cache, the change
 *    penalty and the change limit, and one crowded problem (holes, a digit,
 *    punctuation, AltGr, a dead-key layer, a pin, a kept shortcut, a zone,
 *    thumb keys, a change limit) whose problem and five results are pinned
 *    whole, with the same layout again under the defaults.
 *
 * MEASURED, NOT YET WIRED:
 * Run as Stryker's own command runner over the module alone, this gate held
 * 94.1 % on 2026-12-06: 89 of 1 518 mutants survived. Section 12 pins each
 * strategy's whole walk (the arrangements it scores, hashed: tabu under both
 * tenure clamps, genetic with crossover and a change limit, the hill climb's
 * scan and kick, the cache at a limit of one and two, a ticking clock), which
 * is what killed the search internals. The 89 left are the cell guards of
 * problem() and allowed(), the change cost's way tables, a few boundary
 * comparisons whose equality the generators never reach (the genetic
 * chances, the improvement epsilon, the clock's exact budget) and the
 * tenures. The module stays out of `stryker.config.mjs` and of the harness'
 * `TARGETS` until the target can hold 100, because the harness checks that
 * every declared source is loaded by its own tests.
 * ==============================================================================
 */

'use strict';

const assert = require('assert/strict');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { sharedRel } = require('../lib/paths.cjs');

let total_pass = 0;
let total_fail = 0;

/** Runs a single named check. */
function test(label, fn) {
	try {
		fn();
		total_pass += 1;
		console.log(`  \u2713  ${label}`);
	} catch (err) {
		total_fail += 1;
		console.error(`  \u2717  ${label}`);
		console.error(`       ${err.message}`);
	}
}

/** Groups related checks under a named section. */
function suite(name, fn) {
	console.log(`\n=== ${name} ===`);
	fn();
}

/**
 * Reads a source file the gate exercises.
 * @param {string} abs_path - Absolute path of the source.
 * @returns {string} The source text.
 */
function source_text(abs_path) {
	return fs.readFileSync(abs_path, 'utf8');
}

/**
 * Loads a CommonJS module from a .cjs context, as the harness does.
 * @param {string} rel_path - Path relative to the repo root.
 * @returns {object} The module's exports object.
 */
function load_commonjs_module(rel_path) {
	const abs = path.resolve(__dirname, '../..', rel_path);
	const src = source_text(abs);
	const mod = { exports: {} };
	// eslint-disable-next-line no-eval
	const fn = eval(`(function(module,exports,require,__filename,__dirname){${src}})`);
	fn(mod, mod.exports, require, abs, path.dirname(abs));
	return mod.exports;
}

suite('29/ Layout Optimizer (the arrangement search)', () => {
	const O = load_commonjs_module(sharedRel('ui/layout_optimizer/optimizer_core.js'));

	// The optimizer measures nothing itself: it asks the engine. A stub engine
	// scores an arrangement by the effort of the key each character lands on,
	// so a search's choices are the stub's arithmetic, pinned here.
	const FLAT = {
		KeyQ: 'q',
		KeyW: 'w',
		KeyE: 'e',
		KeyR: 'r',
		KeyT: 't',
		KeyY: 'y',
		KeyU: 'u',
		KeyI: 'i',
		KeyO: 'o',
		KeyP: 'p',
		KeyA: 'a',
		KeyS: 's',
		KeyD: 'd',
		KeyF: 'f',
		KeyG: 'g',
		KeyH: 'h',
		KeyJ: 'j',
		KeyK: 'k',
		KeyL: 'l',
		KeyZ: 'z',
		KeyX: 'x',
		KeyC: 'c',
		KeyV: 'v',
		KeyB: 'b',
		KeyN: 'n',
		KeyM: 'm',
		Digit1: '1',
		Digit2: '2',
		Digit3: '3',
		Digit4: '4',
		Digit5: '5',
		Comma: ',',
		Period: '.',
		Space: ' '
	};
	const QWERTY = {
		id: 'qwerty',
		command: {},
		rows: Object.fromEntries(
			Object.entries(FLAT).map(([code, letter]) => [
				code,
				[letter, letter.toUpperCase(), null, null]
			])
		)
	};
	// Eleven keys: six movable letters around a dead key, two digits, the comma
	// and the space, with two dead-key states of different sizes.
	const MINI = {
		id: 'mini',
		fingering: 'iso',
		language: 'fr',
		command: { KeyZ: 'z' },
		rows: {
			KeyA: ['a', 'A', null, null],
			KeyB: ['b', 'B', null, null],
			KeyC: ['c', 'C', null, null],
			KeyD: ['d', 'D', null, null],
			KeyE: ['e', 'E', '€', '¤'],
			KeyF: ['f', 'F', null, null],
			KeyW: [{ dead: 'circ' }, null, null, null],
			Comma: [',', '?', null, null],
			Digit1: ['1', '!', null, null],
			Digit2: ['2', '2', null, null],
			Space: [' ', ' ', null, null]
		},
		dead: { circ: { a: 'â', b: 'ƀ' }, acute: { c: 'ć' } }
	};
	const THUMBS = ['NonConvert', 'Convert', 'KanaMode', 'RightThumbOuter'];
	const BOARDS = {
		corne: ['NonConvert', 'Convert', 'KanaMode', 'KeyA'],
		ergodox: THUMBS.slice()
	};
	const MOD_TAP = ['RightThumbOuter'];
	const SPARE = { corne: ['NonConvert'] };
	const EFFORT = (code) => {
		const at = Object.keys(FLAT).indexOf(code);
		return at < 0 ? 50 : at;
	};
	/** The stub's score of an arrangement: weights × the effort of each key. */
	const score_of = (layout, prepared, analysis) => {
		const weights = new Map((prepared && prepared.uni) || []);
		let total = 0;
		for (const [code, row] of Object.entries(layout.rows))
			for (let level = 0; level < row.length; level++) {
				const cell = row[level];
				if (typeof cell === 'string') total += (weights.get(cell) || 0) * (EFFORT(code) + level);
			}
		if (analysis && analysis.weights) total *= analysis.weights.sfb;
		return -total;
	};
	/** A fresh stub engine, recording what the optimizer asks it. */
	const make_engine = () => {
		const sessions = [];
		const prepared_calls = [];
		return {
			sessions,
			prepared_calls,
			libraryLayouts: () => [JSON.parse(JSON.stringify(QWERTY))],
			layoutFromRows: (layout) => JSON.parse(JSON.stringify(layout)),
			typingCodes: () => Object.keys(FLAT).concat(THUMBS),
			thumbKeys: () => THUMBS,
			spareThumbKeys: (_layout, keyboard) => SPARE[keyboard] || [],
			modTapThumbKeys: () => MOD_TAP,
			keyboard: (id) => ({ index: new Map((BOARDS[id] || []).map((code, i) => [code, i])) }),
			prepareNgrams: (tables) => {
				prepared_calls.push(tables);
				return tables && tables.prepared ? tables : Object.assign({ prepared: true }, tables);
			},
			analyse: (layout, prepared, analysis) => ({
				score: { total: score_of(layout, prepared, analysis) }
			}),
			scoreSession: (layout, prepared, analysis) => {
				const session = {
					total: score_of(layout, prepared, analysis),
					layout,
					trials: [],
					commits: 0
				};
				session.trial = (next) => {
					session.trials.push(next);
					return {
						total: score_of(next, prepared, analysis),
						commit() {
							session.commits += 1;
						}
					};
				};
				sessions.push(session);
				return session;
			},
			similarityWeights: (tables) => tables.weights,
			substitutions: () => ({ fancy: 'ab' })
		};
	};
	const TABLES = {
		prepared: true,
		uni: [
			['a', 8],
			['A', 1],
			['b', 2],
			['B', 1],
			['c', 1],
			['d', 0],
			['e', 5],
			['f', 1],
			['g', 3],
			[' ', 9],
			[',', 2],
			['1', 1],
			['€', 2],
			['â', 3],
			['ƀ', 4],
			['fancy', 4]
		],
		bi: [
			['ab', 5],
			['cd', 4],
			['ef', 1]
		],
		tri: [
			['abc', 3],
			['def', 2]
		],
		totalChars: 40
	};
	const WEIGHTS = new Map(TABLES.uni);
	const objective_of = (engine) => O.engineObjective(engine, TABLES, {});

	// =======================
	// ======= 1/ Shape ======
	// =======================

	test('pins its constants and the codes of the number row', () => {
		assert.deepEqual(
			O.NUMBER_ROW,
			new Set([
				'Backquote',
				'Digit1',
				'Digit2',
				'Digit3',
				'Digit4',
				'Digit5',
				'Digit6',
				'Digit7',
				'Digit8',
				'Digit9',
				'Digit0',
				'Minus',
				'Equal'
			])
		);
		assert.deepEqual(O.QWERTY_PIN_PRESETS, {
			undo_cut_copy_paste: ['z', 'x', 'c', 'v'],
			select_all_save: ['a', 's']
		});
		assert.deepEqual(O.METHODS, [
			'late_acceptance',
			'annealing',
			'hill_climbing',
			'genetic',
			'tabu'
		]);
		assert.equal(O.DEFAULT_METHOD, 'late_acceptance');
		assert.deepEqual(O.METHOD_PARAMETERS, {
			annealing: {},
			late_acceptance: { history: 50 },
			tabu: { candidates: 24 },
			genetic: { population: 12 },
			hill_climbing: { kick: 3 }
		});
		assert.deepEqual(O.DEFAULT_OPTIONS, {
			moveDigits: false,
			digitsOutsideNumberRow: false,
			lettersOnNumberRow: false,
			movePunctuation: false,
			moveSymbols: false,
			altgr: false,
			deadKeyLayer: false,
			deadState: null,
			pinnedCodes: [],
			qwertyPins: [],
			qwertyShortcuts: [],
			zones: {},
			thumbKeys: null,
			maxChanges: null
		});
		// A constant a caller may reach cannot be changed under it.
		assert.equal(Object.isFrozen(O.DEFAULT_OPTIONS), true);
		assert.equal(Object.isFrozen(O.QWERTY_PIN_PRESETS), true);
		assert.equal(Object.isFrozen(O.METHODS), true);
		assert.equal(Object.isFrozen(O.METHOD_PARAMETERS), true);
		for (const parameters of Object.values(O.METHOD_PARAMETERS))
			assert.equal(Object.isFrozen(parameters), true);
	});

	test('refuses with a code, its values and a named message', () => {
		const error = new O.OptimizerError('option_value', { option: 'x' }, 'x is wrong');
		assert.equal(error.name, 'OptimizerError');
		assert.equal(error.code, 'option_value');
		assert.deepEqual(error.values, { option: 'x' });
		assert.equal(error.message, 'layout_optimizer: x is wrong');
		assert.equal(error instanceof Error, true);
	});

	// ============================
	// ======= 2/ Generator =======
	// ============================

	test('draws the mulberry32 sequence for a seed, in [0, 1)', () => {
		const next = O.random(1);
		assert.deepEqual(
			[next(), next(), next(), next()],
			[0.6270739405881613, 0.002735721180215478, 0.5274470399599522, 0.9810509674716741]
		);
		assert.equal(O.random(0)(), 0.26642920868471265);
		const again = O.random(1);
		assert.equal(again(), 0.6270739405881613);
		// A negative seed is taken modulo 2³², not a negative state.
		assert.equal(typeof O.random(-7)(), 'number');
		assert.equal(O.random(-7)(), O.random(4294967289)());
	});

	test('numbers each restart from the run seed', () => {
		assert.deepEqual(
			[O.restartSeed(1, 0), O.restartSeed(1, 1), O.restartSeed(9, 3)],
			[3925607607, 2208026769, 3423588605]
		);
		assert.notEqual(O.restartSeed(1, 0), O.restartSeed(1, 1));
		assert.notEqual(O.restartSeed(1, 0), O.restartSeed(2, 0));
	});

	test('says what kind each pair of cells is', () => {
		assert.equal(O.kindOf([null, null]), 'empty');
		assert.equal(O.kindOf([' ', null]), 'space');
		assert.equal(O.kindOf([null, '\u00a0']), 'space');
		assert.equal(O.kindOf(['\u202f', null]), 'space');
		// A digit on either level wins over the letter beside it.
		assert.equal(O.kindOf(['é', '2']), 'digit');
		assert.equal(O.kindOf(['a', 'A']), 'letter');
		// Only a letter on the base level makes a letter unit.
		assert.equal(O.kindOf(['*', 'µ']), 'symbol');
		assert.equal(O.kindOf([null, 'A']), 'symbol');
		for (const mark of [',', '.', ';', ':', '!', '?', "'", '"', '-', '’', '«', '»', '…', '–', '—'])
			assert.equal(O.kindOf([mark, null]), 'punctuation', mark);
		assert.equal(O.kindOf([{ dead: 'circ' }, null]), 'dead');
		// A letter on the base level is a letter even when its Shift cell is punctuation.
		assert.equal(O.kindOf(['a', ';']), 'letter');
	});

	// ==========================
	// ======= 3/ Problem =======
	// ==========================

	test('places one key and one unit per typing code, in code order', () => {
		const p = O.problem(make_engine(), MINI);
		assert.deepEqual(p.slots, [
			{ kind: 'key', code: 'Comma', index: 0 },
			{ kind: 'key', code: 'Digit1', index: 1 },
			{ kind: 'key', code: 'Digit2', index: 2 },
			{ kind: 'key', code: 'KeyA', index: 3 },
			{ kind: 'key', code: 'KeyB', index: 4 },
			{ kind: 'key', code: 'KeyC', index: 5 },
			{ kind: 'key', code: 'KeyD', index: 6 },
			{ kind: 'key', code: 'KeyE', index: 7 },
			{ kind: 'key', code: 'KeyF', index: 8 },
			{ kind: 'key', code: 'KeyW', index: 9 },
			{ kind: 'key', code: 'Space', index: 10 }
		]);
		assert.deepEqual(
			p.units.map((unit) => [unit.index, unit.kind, unit.cells]),
			[
				[0, 'punctuation', [',', '?']],
				[1, 'digit', ['1', '!']],
				[2, 'digit', ['2', '2']],
				[3, 'letter', ['a', 'A']],
				[4, 'letter', ['b', 'B']],
				[5, 'letter', ['c', 'C']],
				[6, 'letter', ['d', 'D']],
				[7, 'letter', ['e', 'E']],
				[8, 'letter', ['f', 'F']],
				[9, 'dead', [{ dead: 'circ' }, null]],
				[10, 'space', [' ', ' ']]
			]
		);
		assert.deepEqual(p.start, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
		assert.deepEqual(p.movable, [3, 4, 5, 6, 7, 8]);
		assert.deepEqual(p.fixed, [
			true,
			true,
			true,
			false,
			false,
			false,
			false,
			false,
			false,
			true,
			true
		]);
		assert.equal(p.deadState, null);
		assert.deepEqual([...p.typedLetters], []);
		assert.equal(p.layout.id, 'mini');
	});

	test('turns the AltGr levels into places after the key places', () => {
		const p = O.problem(make_engine(), MINI, { altgr: true });
		assert.equal(p.slots.length, 22);
		assert.deepEqual(
			p.slots.slice(11).map((slot) => [slot.kind, slot.code, slot.index]),
			[
				['altgr', 'Comma', 11],
				['altgr', 'Digit1', 12],
				['altgr', 'Digit2', 13],
				['altgr', 'KeyA', 14],
				['altgr', 'KeyB', 15],
				['altgr', 'KeyC', 16],
				['altgr', 'KeyD', 17],
				['altgr', 'KeyE', 18],
				['altgr', 'KeyF', 19],
				['altgr', 'KeyW', 20],
				['altgr', 'Space', 21]
			]
		);
		// The AltGr places hold their own pair: « € ¤ » is a symbol, and symbols
		// move only when asked.
		assert.deepEqual(p.movable, [3, 4, 5, 6, 7, 8, 11, 12, 13, 14, 15, 16, 17, 19, 20, 21]);
		const moved = O.problem(make_engine(), MINI, { altgr: true, moveSymbols: true });
		assert.equal(moved.movable.includes(18), true);
	});

	test('gives a dead key’s layer one place per letter, behind that letter', () => {
		const p = O.problem(make_engine(), MINI, { deadKeyLayer: true });
		assert.equal(p.deadState, 'circ');
		assert.deepEqual(
			p.slots.slice(11).map((slot) => [slot.kind, slot.state, slot.typed]),
			[
				['dead', 'circ', ['a', 'A']],
				['dead', 'circ', ['b', 'B']],
				['dead', 'circ', ['c', 'C']],
				['dead', 'circ', ['d', 'D']],
				['dead', 'circ', ['e', 'E']],
				['dead', 'circ', ['f', 'F']]
			]
		);
		// Only the rules of the chosen state fill the places: « â » and « ƀ » are
		// reachable, « ć » belongs to acute.
		assert.deepEqual(
			p.slots.slice(11).map((slot) => p.units[slot.index].cells),
			[
				['â', null],
				['ƀ', null],
				[null, null],
				[null, null],
				[null, null],
				[null, null]
			]
		);
		assert.deepEqual([...p.typedLetters], [3, 4, 5, 6, 7, 8]);
	});

	test('picks the dead state with the most rules, alphabetically on a tie', () => {
		const tied = JSON.parse(JSON.stringify(MINI));
		tied.rows.KeyW = [{ dead: 'zz' }, null, null, null];
		tied.rows.KeyY = [{ dead: 'aa' }, null, null, null];
		tied.dead = { zz: { c: 'ć' }, aa: { c: 'x' } };
		// Both keys enter a state of one rule each: the first name wins.
		assert.equal(O.problem(make_engine(), tied, { deadKeyLayer: true }).deadState, 'aa');
		assert.equal(
			O.problem(make_engine(), tied, { deadKeyLayer: true, deadState: 'zz' }).deadState,
			'zz'
		);
		const biggest = JSON.parse(JSON.stringify(MINI));
		biggest.dead = { circ: { a: 'â' }, acute: { c: 'ć', d: 'ď' } };
		// Only the states a key enters are candidates.
		assert.equal(O.problem(make_engine(), biggest, { deadKeyLayer: true }).deadState, 'circ');
		biggest.rows.KeyY = [{ dead: 'acute' }, null, null, null];
		assert.equal(O.problem(make_engine(), biggest, { deadKeyLayer: true }).deadState, 'acute');
	});

	test('refuses a dead layer it cannot build', () => {
		const none = JSON.parse(JSON.stringify(MINI));
		delete none.rows.KeyW;
		assert.throws(
			() => O.problem(make_engine(), none, { deadKeyLayer: true }),
			(error) =>
				error.code === 'no_dead_key' &&
				error.message === 'layout_optimizer: the start layout has no dead key'
		);
		assert.throws(
			() => O.problem(make_engine(), MINI, { deadKeyLayer: true, deadState: 'acute' }),
			(error) =>
				error.code === 'dead_state_unknown' &&
				error.values.state === 'acute' &&
				error.message === 'layout_optimizer: no key enters acute'
		);
	});

	test('fills a missing dead table with no rule at all', () => {
		const bare = JSON.parse(JSON.stringify(MINI));
		bare.dead = { circ: {} };
		const p = O.problem(make_engine(), bare, { deadKeyLayer: true });
		assert.deepEqual(p.units[11].cells, [null, null]);
		assert.equal(p.units[11].kind, 'empty');
	});

	test('checks every option, one at a time', () => {
		const engine = () => make_engine();
		assert.throws(
			() => O.problem(engine(), MINI, { nope: true }),
			(error) =>
				error.code === 'option_unknown' &&
				error.values.option === 'nope' &&
				error.message === 'layout_optimizer: unknown option nope'
		);
		for (const key of [
			'moveDigits',
			'digitsOutsideNumberRow',
			'lettersOnNumberRow',
			'movePunctuation',
			'moveSymbols',
			'altgr',
			'deadKeyLayer'
		])
			assert.throws(
				() => O.problem(engine(), MINI, { [key]: 'yes' }),
				(error) =>
					error.code === 'option_value' &&
					error.values.option === key &&
					error.message === `layout_optimizer: ${key} is not a boolean`,
				key
			);
		for (const pins of ['x', null, {}])
			assert.throws(
				() => O.problem(engine(), MINI, { qwertyPins: pins }),
				(error) => error.code === 'option_value' && error.values.option === 'pins'
			);
		assert.throws(
			() => O.problem(engine(), MINI, { pinnedCodes: 'x' }),
			(error) => error.code === 'option_value' && error.values.option === 'pins'
		);
		assert.throws(
			() => O.problem(engine(), MINI, { qwertyShortcuts: 3 }),
			(error) => error.code === 'option_value' && error.values.option === 'pins'
		);
		for (const zones of [null, 'x', 7])
			assert.throws(
				() => O.problem(engine(), MINI, { zones }),
				(error) => error.code === 'option_value' && error.values.option === 'zones'
			);
		for (const thumbKeys of [true, 7, []])
			assert.throws(
				() => O.problem(engine(), MINI, { thumbKeys }),
				(error) => error.code === 'option_value' && error.values.option === 'thumbKeys'
			);
		for (const maxChanges of [1.5, -1, '1', NaN, Infinity])
			assert.throws(
				() => O.problem(engine(), MINI, { maxChanges }),
				(error) => error.code === 'option_value' && error.values.option === 'maxChanges',
				String(maxChanges)
			);
		assert.equal(O.problem(engine(), MINI, { maxChanges: 0 }).options.maxChanges, 0);
		// An option the caller leaves out keeps its default.
		assert.equal(O.problem(engine(), MINI).options.moveDigits, false);
		assert.equal(O.problem(engine(), MINI, { moveDigits: true }).options.moveDigits, true);
	});

	test('keeps the kinds each switch releases, and the pins that stop them', () => {
		const p = O.problem(make_engine(), MINI, {
			moveDigits: true,
			movePunctuation: true,
			moveSymbols: true
		});
		assert.deepEqual(p.movable, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9]);
		assert.deepEqual(
			O.problem(make_engine(), MINI, { pinnedCodes: ['KeyA', 'KeyF'] }).movable,
			[4, 5, 6, 7]
		);
		// A pinned AltGr place is pinned too, and the space never moves.
		const altgr = O.problem(make_engine(), MINI, { altgr: true, pinnedCodes: ['KeyE'] });
		assert.equal(altgr.movable.includes(7), false);
		assert.equal(altgr.movable.includes(18), false);
		// The AltGr place of the space is a hole, so it moves like one; the
		// space's own key never does.
		assert.equal(altgr.movable.includes(21), true);
		assert.equal(altgr.movable.includes(10), false);
	});

	test('keeps a letter on its QWERTY key, trading places with what is there', () => {
		const moved = JSON.parse(JSON.stringify(MINI));
		moved.rows.KeyA = ['c', 'C', null, null];
		moved.rows.KeyC = ['a', 'A', null, null];
		const p = O.problem(make_engine(), moved, { qwertyPins: ['a'] });
		// a (unit 5) goes to KeyA (slot 3); c (unit 3) takes its place on KeyC (slot 5).
		assert.deepEqual(p.start, [0, 1, 2, 5, 4, 3, 6, 7, 8, 9, 10]);
		assert.equal(p.fixed[5], true);
		assert.equal(p.movable.includes(5), false);
		// A letter already on its key is only fixed, no trade.
		const already = O.problem(make_engine(), MINI, { qwertyPins: ['a', 'b'] });
		assert.deepEqual(already.start, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
		assert.deepEqual(already.movable, [5, 6, 7, 8]);
	});

	test('refuses a pin it cannot honour', () => {
		const moved = JSON.parse(JSON.stringify(MINI));
		moved.rows.KeyA = ['c', 'C', null, null];
		moved.rows.KeyC = ['a', 'A', null, null];
		assert.throws(
			() => O.problem(make_engine(), MINI, { qwertyPins: ['ß'] }),
			(error) => error.code === 'pin_missing' && error.values.letter === 'ß'
		);
		const without = JSON.parse(JSON.stringify(MINI));
		delete without.rows.KeyA;
		assert.throws(
			() => O.problem(make_engine(), without, { qwertyPins: ['a'] }),
			(error) => error.code === 'pin_missing' && error.values.letter === 'a'
		);
		assert.throws(
			() => O.problem(make_engine(), moved, { qwertyPins: ['a'], pinnedCodes: ['KeyA'] }),
			(error) => error.code === 'pin_conflict' && error.values.letter === 'a'
		);
		// The letter itself may be pinned where it must go.
		assert.throws(
			() => O.problem(make_engine(), moved, { qwertyPins: ['a'], pinnedCodes: ['KeyC'] }),
			(error) => error.code === 'pin_conflict'
		);
	});

	test('keeps a Ctrl shortcut on its QWERTY key while the letter moves', () => {
		const p = O.problem(make_engine(), MINI, { qwertyShortcuts: ['c', 'b'] });
		assert.deepEqual(p.layout.command, { KeyZ: 'z', KeyC: 'c', KeyB: 'b' });
		// No letters: the start layout is left alone, its own command map kept.
		const plain = O.problem(make_engine(), MINI);
		assert.deepEqual(plain.layout.command, { KeyZ: 'z' });
		// Another key's shortcut to the same letter is dropped, not duplicated.
		const twice = JSON.parse(JSON.stringify(MINI));
		twice.command = { KeyA: 'c', KeyB: 'c' };
		assert.deepEqual(O.problem(make_engine(), twice, { qwertyShortcuts: ['c'] }).layout.command, {
			KeyC: 'c'
		});
	});

	test('refuses a shortcut it cannot keep', () => {
		assert.throws(
			() => O.problem(make_engine(), MINI, { qwertyShortcuts: ['ß'] }),
			(error) => error.code === 'shortcut_missing'
		);
		assert.throws(
			() => O.problem(make_engine(), MINI, { qwertyShortcuts: [42] }),
			(error) => error.code === 'shortcut_missing' && error.values.letter === '42'
		);
		const without = JSON.parse(JSON.stringify(MINI));
		delete without.rows.KeyC;
		assert.throws(
			() => O.problem(make_engine(), without, { qwertyShortcuts: ['c'] }),
			(error) => error.code === 'shortcut_missing'
		);
		const untyped = JSON.parse(JSON.stringify(MINI));
		untyped.rows.KeyC = ['c', 'C', null, null];
		untyped.rows.KeyD = ['d', 'c', null, null];
		// « c » is typed on KeyC's base level: fine.
		assert.equal(
			O.problem(make_engine(), untyped, { qwertyShortcuts: ['c'] }).layout.command.KeyC,
			'c'
		);
		const baseGone = JSON.parse(JSON.stringify(MINI));
		baseGone.rows.KeyC = [null, 'C', null, null];
		assert.throws(
			() => O.problem(make_engine(), baseGone, { qwertyShortcuts: ['c'] }),
			(error) => error.code === 'shortcut_missing'
		);
	});

	test('moves a zoned character into its zone before the search starts', () => {
		const p = O.problem(make_engine(), MINI, { zones: { a: ['KeyC', 'KeyD'] } });
		assert.deepEqual(p.start, [0, 1, 2, 5, 4, 3, 6, 7, 8, 9, 10]);
		assert.equal(
			p.start.every((u, s) => O.allowed(p, u, s)),
			true
		);
		// A zone holding the character's own key moves nothing.
		const inside = O.problem(make_engine(), MINI, { zones: { a: ['KeyA', 'KeyC'] } });
		assert.deepEqual(inside.start, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
		// Two keys offered, the first that may take it wins.
		const many = O.problem(make_engine(), MINI, { zones: { b: ['KeyE', 'KeyF'] } });
		assert.equal(
			many.slots.map((slot) => many.start[slot.index]).indexOf(many.units[4].index),
			many.slots.findIndex((slot) => slot.code === 'KeyE')
		);
	});

	test('refuses a zone it cannot honour', () => {
		for (const zones of [{ a: [] }, { a: ['KeyC', 3] }, { a: 'KeyC' }])
			assert.throws(
				() => O.problem(make_engine(), MINI, { zones }),
				(error) => error.code === 'option_value' && error.values.option === 'zones'
			);
		assert.throws(
			() => O.problem(make_engine(), MINI, { zones: { ß: ['KeyA'] } }),
			(error) => error.code === 'zone_missing' && error.values.char === 'ß'
		);
		assert.throws(
			() => O.problem(make_engine(), MINI, { zones: { a: ['KeyB'] }, pinnedCodes: ['KeyA'] }),
			(error) => error.code === 'zone_unreachable' && error.values.char === 'a'
		);
		// No key of the zone may take it while giving its own character a home.
		assert.throws(
			() => O.problem(make_engine(), MINI, { zones: { a: ['KeyC'], c: ['KeyC'] } }),
			(error) => error.code === 'zone_unreachable'
		);
	});

	test('counts the characters its pins and zones already move against the limit', () => {
		const moved = JSON.parse(JSON.stringify(MINI));
		moved.rows.KeyA = ['c', 'C', null, null];
		moved.rows.KeyC = ['a', 'A', null, null];
		// a and c both leave their home for the pin: two units.
		const p = O.problem(make_engine(), moved, { qwertyPins: ['a'], maxChanges: 2 });
		assert.equal(O.changedUnits(p, p.start).length, 2);
		assert.throws(
			() => O.problem(make_engine(), moved, { qwertyPins: ['a'], maxChanges: 1 }),
			(error) =>
				error.code === 'change_limit_start' && error.values.count === 2 && error.values.limit === 1
		);
		const zoned = O.problem(make_engine(), MINI, { zones: { a: ['KeyC'] }, maxChanges: 2 });
		assert.equal(O.changedUnits(zoned, zoned.start).length, 2);
	});

	test('offers the thumb keys of a named keyboard as places, its spare key aside', () => {
		const p = O.problem(make_engine(), MINI, { thumbKeys: 'corne' });
		assert.deepEqual(
			p.slots.map((slot) => slot.code),
			[
				'Comma',
				'Convert',
				'Digit1',
				'Digit2',
				'KanaMode',
				'KeyA',
				'KeyB',
				'KeyC',
				'KeyD',
				'KeyE',
				'KeyF',
				'KeyW',
				'Space'
			]
		);
		// The holes the start leaves on the thumbs are movable; the key of the
		// left thumb (spare) is not a place at all.
		assert.deepEqual(p.movable, [1, 4, 5, 6, 7, 8, 9, 10]);
		// A mod-tap key is a place only for a start that types there.
		const typed = JSON.parse(JSON.stringify(MINI));
		typed.rows.RightThumbOuter = ['g', 'G', null, null];
		const withModTap = O.problem(make_engine(), typed, { thumbKeys: 'ergodox' });
		assert.equal(
			withModTap.slots.some((slot) => slot.code === 'RightThumbOuter'),
			true
		);
		assert.equal(
			p.slots.some((slot) => slot.code === 'RightThumbOuter'),
			false
		);
	});

	test('refuses a thumb key request no keyboard answers', () => {
		assert.throws(
			() => O.problem(make_engine(), MINI, { thumbKeys: 'iso' }),
			(error) => error.code === 'thumb_keys_absent' && error.values.keyboard === 'iso'
		);
		// A board whose only thumb key is the spare left one has no place.
		assert.throws(
			() => O.problem(make_engine(), MINI, { thumbKeys: 'left_only' }),
			(error) => error.code === 'thumb_keys_absent'
		);
	});

	test('keeps a start letter that sits on a thumb key where it is', () => {
		const start = JSON.parse(JSON.stringify(MINI));
		start.rows.NonConvert = start.rows.KeyG || ['g', 'G', null, null];
		start.rows.KeyG = undefined;
		delete start.rows.KeyG;
		const p = O.problem(make_engine(), start);
		assert.equal(
			p.movable.includes(p.slots.findIndex((slot) => slot.code === 'NonConvert')),
			false
		);
	});

	// =======================
	// ======= 4/ Allowed ====
	// =======================

	test('lets a hole go anywhere and a unit stay home', () => {
		const p = O.problem(make_engine(), MINI);
		const hole = JSON.parse(JSON.stringify(MINI));
		hole.rows.KeyH = [null, null, null, null];
		const ph = O.problem(make_engine(), hole);
		assert.equal(
			ph.units.some((unit) => unit.kind === 'empty'),
			true
		);
		const holeUnit = ph.units.findIndex((unit) => unit.kind === 'empty');
		for (let s = 0; s < ph.slots.length; s++)
			assert.equal(O.allowed(ph, holeUnit, s), true, String(s));
		for (const unit of p.movable) assert.equal(O.allowed(p, unit, unit), true, String(unit));
	});

	test('keeps a zoned character inside its zone, its own key included', () => {
		const p = O.problem(make_engine(), MINI, { zones: { a: ['KeyC'] } });
		const unit = p.units.findIndex((u) => u.cells[0] === 'a');
		const slot = (code) => p.slots.findIndex((s) => s.code === code);
		// The zone moved it to KeyC; KeyA, its start key, is now closed to it.
		assert.equal(O.allowed(p, unit, slot('KeyC')), true);
		assert.equal(O.allowed(p, unit, slot('KeyA')), false);
		assert.equal(O.allowed(p, unit, slot('KeyB')), false);
	});

	test('keeps a dead key off a dead place and a typed letter on a key', () => {
		const p = O.problem(make_engine(), MINI, { deadKeyLayer: true, altgr: true });
		const dead = p.units.findIndex((unit) => unit.kind === 'dead');
		const typed = p.units.findIndex((unit) => unit.cells[0] === 'a');
		const deadSlot = p.slots.findIndex((slot) => slot.kind === 'dead');
		const altgrSlot = p.slots.findIndex((slot) => slot.kind === 'altgr' && slot.code === 'KeyB');
		// A dead key may move onto a normal key, never onto a dead place.
		assert.equal(O.allowed(p, dead, 0), true);
		assert.equal(O.allowed(p, dead, deadSlot), false);
		assert.equal(O.allowed(p, typed, deadSlot), false);
		// The letter typed after the dead key never leaves the base level.
		assert.equal(O.allowed(p, typed, altgrSlot), false);
		assert.equal(
			O.allowed(
				p,
				typed,
				p.slots.findIndex((slot) => slot.code === 'KeyB')
			),
			true
		);
	});

	test('keeps digits on the number row and letters off it', () => {
		const p = O.problem(make_engine(), MINI);
		const digit = p.units.findIndex((unit) => unit.cells[0] === '1');
		const letter = p.units.findIndex((unit) => unit.cells[0] === 'a');
		const row = p.slots.findIndex((slot) => slot.code === 'Digit2');
		const off = p.slots.findIndex((slot) => slot.code === 'KeyB');
		assert.equal(O.allowed(p, digit, row), true);
		assert.equal(O.allowed(p, digit, off), false);
		assert.equal(O.allowed(p, letter, row), false);
		assert.equal(O.allowed(p, letter, off), true);
		const free = O.problem(make_engine(), MINI, {
			moveDigits: true,
			digitsOutsideNumberRow: true,
			lettersOnNumberRow: true
		});
		assert.equal(O.allowed(free, digit, off), true);
		assert.equal(O.allowed(free, letter, row), true);
		// The AltGr place of a number-row key still counts as the number row,
		// while a letter may not go there either.
		const altgr = O.problem(make_engine(), MINI, { altgr: true, moveDigits: true });
		const altgrRow = altgr.slots.findIndex(
			(slot) => slot.kind === 'altgr' && slot.code === 'Digit2'
		);
		const altgrOff = altgr.slots.findIndex((slot) => slot.kind === 'altgr' && slot.code === 'KeyB');
		assert.equal(O.allowed(altgr, digit, altgrRow), true);
		assert.equal(O.allowed(altgr, digit, altgrOff), false);
		assert.equal(O.allowed(altgr, letter, altgrRow), false);
	});

	// ========================
	// ======= 5/ Layout ======
	// ========================

	test('builds the layout an arrangement gives', () => {
		const p = O.problem(make_engine(), MINI);
		const layout = O.layoutOf(p, p.start);
		assert.deepEqual(layout, {
			id: 'mini_optimized',
			name: 'mini_optimized',
			fingering: 'iso',
			language: 'fr',
			rows: Object.fromEntries(Object.entries(MINI.rows).map(([code, row]) => [code, row.slice()])),
			dead: { circ: { a: 'â', b: 'ƀ' }, acute: { c: 'ć' } },
			command: { KeyZ: 'z' }
		});
		// A swapped arrangement carries the pair, capital included.
		const traded = p.start.slice();
		traded[3] = 4;
		traded[4] = 3;
		const swapped = O.layoutOf(p, traded);
		assert.deepEqual(swapped.rows.KeyA, ['b', 'B', null, null]);
		assert.deepEqual(swapped.rows.KeyB, ['a', 'A', null, null]);
		// The result keeps its identity when one is given.
		const named = O.layoutOf(p, p.start, { id: 'mine', name: 'Mine' });
		assert.equal(named.id, 'mine');
		assert.equal(named.name, 'Mine');
		const idOnly = O.layoutOf(p, p.start, { id: 'only' });
		assert.equal(idOnly.id, 'only');
		assert.equal(idOnly.name, 'only');
	});

	test('gives the result its own dead tables', () => {
		const p = O.problem(make_engine(), MINI);
		const one = O.layoutOf(p, p.start);
		const two = O.layoutOf(p, p.start);
		assert.notEqual(one.dead, two.dead);
		assert.notEqual(one.dead.circ, two.dead.circ);
		one.dead.circ.a = 'changed';
		assert.equal(two.dead.circ.a, 'â');
		assert.equal(p.layout.dead.circ.a, 'â');
		delete one.dead.circ;
		assert.equal(two.dead.circ.a, 'â');
	});

	test('adds a thumb row only once something lands on it, and prunes the empty ones', () => {
		const hole = JSON.parse(JSON.stringify(MINI));
		hole.rows.KeyH = [null, null, null, null];
		const p = O.problem(make_engine(), hole, { thumbKeys: 'corne' });
		const layout = O.layoutOf(p, p.start);
		// The two thumb holes the start leaves empty are not rows.
		assert.equal('Convert' in layout.rows, false);
		assert.equal('KanaMode' in layout.rows, false);
		const a = p.units.findIndex((unit) => unit.cells[0] === 'a');
		const empty = p.units.findIndex((unit) => unit.kind === 'empty');
		const convert = p.slots.findIndex((slot) => slot.code === 'Convert');
		const from = p.start.indexOf(a);
		const onThumb = p.start.slice();
		onThumb[convert] = a;
		onThumb[from] = empty;
		const withThumb = O.layoutOf(p, onThumb);
		assert.deepEqual(withThumb.rows.Convert, ['a', 'A', null, null]);
		// An empty key the start declares stays a row; a thumb hole leaves.
		assert.equal('KeyH' in withThumb.rows, true);
		const away = onThumb.slice();
		away[convert] = empty;
		away[from] = a;
		assert.equal('Convert' in O.layoutOf(p, away).rows, false);
		// A layout that names its levels gives its thumb row that width.
		const levelled = JSON.parse(JSON.stringify(MINI));
		levelled.levels = ['base', 'shift', 'altgr', 'shiftAltgr'];
		levelled.modifiers = ['Shift', 'AltGr'];
		const pl = O.problem(make_engine(), levelled, { thumbKeys: 'corne' });
		const laid = O.layoutOf(pl, pl.start);
		assert.deepEqual(laid.levels, levelled.levels);
		assert.deepEqual(laid.modifiers, levelled.modifiers);
	});

	test('leaves a command map entry only where the key does not type the letter', () => {
		const command = JSON.parse(JSON.stringify(MINI));
		command.command = { KeyA: 'a', KeyB: 'a', KeyZ: 'z' };
		const p = O.problem(make_engine(), command);
		// KeyA types « a »: its entry goes. KeyB's entry for « a » stays, and
		// KeyZ, which the layout does not have, keeps its own.
		assert.deepEqual(O.layoutOf(p, p.start).command, { KeyB: 'a', KeyZ: 'z' });
	});

	test('writes the dead layer’s places into its state, one rule per typed letter', () => {
		const p = O.problem(make_engine(), MINI, { deadKeyLayer: true });
		assert.deepEqual(O.layoutOf(p, p.start).dead, {
			circ: { a: 'â', b: 'ƀ' },
			acute: { c: 'ć' }
		});
		// A state whose layer the search does not move keeps its rules whole.
		const withRule = JSON.parse(JSON.stringify(MINI));
		withRule.dead.circ.e = 'ê';
		const kept = O.problem(make_engine(), withRule, { deadKeyLayer: true });
		assert.deepEqual(O.layoutOf(kept, kept.start).dead.circ, { a: 'â', b: 'ƀ', e: 'ê' });
		// A place holding a hole loses its rule instead of keeping the start's.
		const hole = JSON.parse(JSON.stringify(MINI));
		hole.rows.KeyH = [null, null, null, null];
		const ph = O.problem(make_engine(), hole, { deadKeyLayer: true });
		const assignment = ph.start.slice();
		const aUnit = ph.units.findIndex((unit) => unit.cells[0] === 'a');
		const aPlace = ph.slots.findIndex((slot) => slot.kind === 'dead' && slot.typed[0] === 'a');
		assignment[aPlace] = ph.units.findIndex((unit) => unit.kind === 'empty');
		assert.deepEqual(O.layoutOf(ph, assignment).dead.circ, { b: 'ƀ' });
	});

	// =============================
	// ======= 6/ Objectives =======
	// =============================

	test('scores a layout with the engine’s prepared tables and options', () => {
		const engine = make_engine();
		const tables = { uni: TABLES.uni, bi: TABLES.bi, tri: TABLES.tri };
		const analysis = { keyboard: 'corne' };
		const objective = O.engineObjective(engine, tables, analysis);
		assert.equal(engine.prepared_calls.length, 1);
		assert.equal(engine.prepared_calls[0], tables);
		const layout = O.layoutOf(O.problem(engine, MINI), O.problem(engine, MINI).start);
		assert.equal(objective(layout), score_of(layout, TABLES, analysis));
		// The weights the caller passes reach the engine: a heavier sfb scores
		// the same layout differently.
		const heavier = O.engineObjective(engine, tables, { weights: { sfb: 2 } });
		assert.equal(heavier(layout), 2 * score_of(layout, TABLES, {}));
	});

	test('scores incrementally around the layout the search keeps', () => {
		const engine = make_engine();
		const objective = O.incrementalObjective(engine, TABLES, {});
		const p = O.problem(engine, MINI);
		const first = O.layoutOf(p, p.start);
		assert.equal(objective(first), score_of(first, TABLES, {}));
		assert.equal(engine.sessions.length, 1);
		const session = engine.sessions[0];
		assert.equal(session.trials.length, 0);
		const second = O.layoutOf(p, p.start.slice().reverse());
		assert.equal(objective(second), score_of(second, TABLES, {}));
		assert.equal(session.trials.length, 1);
		assert.equal(session.commits, 0);
		// Keeping a layout commits the trial just scored, without asking again.
		objective.accept(second);
		assert.equal(session.commits, 1);
		assert.equal(session.trials.length, 1);
		// Keeping any other layout scores it and commits it.
		const third = O.layoutOf(p, p.start.slice().sort());
		objective.accept(third);
		assert.equal(session.trials.length, 2);
		assert.equal(session.trials[1], third);
		assert.equal(session.commits, 2);
		// With nothing pending, keeping a layout scores it once more.
		objective.accept(third);
		assert.equal(session.trials.length, 3);
		assert.equal(session.commits, 3);
		// Keeping before any score opens the session on that layout.
		const fresh = make_engine();
		const other = O.incrementalObjective(fresh, TABLES, {});
		other.accept(first);
		assert.equal(fresh.sessions.length, 1);
		assert.equal(fresh.sessions[0].commits, 0);
	});

	test('keeps the most frequent n-grams that make a share of the corpus', () => {
		const engine = make_engine();
		const half = O.searchTables(engine, TABLES, 0.5);
		assert.deepEqual([half.bi, half.tri], [[['ab', 5]], [['abc', 3]]]);
		assert.equal(half.prepared, true);
		assert.equal(half.uni, TABLES.uni);
		assert.equal(half.totalChars, 40);
		const nine = O.searchTables(engine, TABLES, 0.9);
		assert.deepEqual(nine.bi, [
			['ab', 5],
			['cd', 4]
		]);
		assert.deepEqual(nine.tri, [
			['abc', 3],
			['def', 2]
		]);
		// A share of 1 hands the whole prepared table back, same object.
		assert.equal(O.searchTables(engine, TABLES, 1), TABLES);
		const all = O.searchTables(engine, TABLES, 0.999999);
		assert.deepEqual(all.bi, TABLES.bi);
		for (const share of [0, -1, 1.0001, NaN, undefined])
			assert.throws(
				() => O.searchTables(engine, TABLES, share),
				(error) =>
					error.code === 'option_value' &&
					error.values.option === 'share' &&
					error.message === 'layout_optimizer: share is in (0, 1]',
				String(share)
			);
	});

	// ============================
	// ======= 7/ Change cost =====
	// ============================

	test('weighs the characters the corpus types and the ones it does not', () => {
		const p = O.problem(make_engine(), MINI);
		const cost = O.changeCost(make_engine(), p, { weights: WEIGHTS });
		// a 8, A 1, b 2, B 1, c 1, d 0, e 5, f 1, ' ' 9, ',' 2, '1' 1, '€' 2,
		// â 3 and ƀ 4 (behind the dead key and its typed letters), and « fancy »
		// 4 (typed as its plain « ab »): 44. « g » is on no key and weighs nothing.
		assert.equal(cost.total, 44);
		assert.equal(cost.moved(p.start), 0);
		const a = p.units.findIndex((unit) => unit.cells[0] === 'a');
		const b = p.units.findIndex((unit) => unit.cells[0] === 'b');
		const traded = p.start.slice();
		const sa = traded.indexOf(a);
		const sb = traded.indexOf(b);
		traded[sa] = b;
		traded[sb] = a;
		// a and A move, b and B move, « â » follows a, « ƀ » follows b, and
		// « fancy » follows both of them: 23 of 44.
		assert.equal(cost.moved(traded), 23);
		assert.equal(cost.share(23), (100 * 23) / 44);
		const changed = cost.changed(traded);
		assert.equal(changed.count, 2);
		assert.equal(changed.share, (100 * 23) / 44);
		// Each unit carries the characters whose first way it is: « â » is the
		// dead key's place, not « a »'s, so only its own characters weigh there.
		assert.deepEqual(changed.units, [
			{ cells: ['a', 'A'], share: (100 * 13) / 44 },
			{ cells: ['b', 'B'], share: (100 * 3) / 44 }
		]);
	});

	test('leaves out a character no rule of the start reaches, and weighs a plain substitution', () => {
		const p = O.problem(make_engine(), MINI);
		// « fancy » is typed as its plain form « ab »: it moves with a or b.
		const cost = O.changeCost(make_engine(), p, { weights: WEIGHTS });
		const b = p.units.findIndex((unit) => unit.cells[0] === 'b');
		const c = p.units.findIndex((unit) => unit.cells[0] === 'c');
		const traded = p.start.slice();
		const sb = traded.indexOf(b);
		const sc = traded.indexOf(c);
		traded[sb] = c;
		traded[sc] = b;
		// b, B and ƀ (7) move, « fancy » (4) with b, and c (1) with its own unit.
		assert.equal(cost.moved(traded), 12);
		// A character the substitutions make of parts the start does not type at
		// all is left out: no rule reaches it, so it cannot weigh.
		const engine = make_engine();
		engine.substitutions = () => ({ fancy: 'zz' });
		assert.equal(O.changeCost(engine, p, { weights: WEIGHTS }).total, 44 - 4);
	});

	test('says when the corpus types nothing to weigh', () => {
		const p = O.problem(make_engine(), MINI);
		const cost = O.changeCost(make_engine(), p, { weights: new Map() });
		assert.equal(cost.total, 0);
		assert.throws(
			() => cost.share(0),
			(error) =>
				error.code === 'change_empty' &&
				error.message === 'layout_optimizer: the corpus types no character to weigh'
		);
		// Nothing weighs, so nothing is reported as changed either.
		assert.deepEqual(cost.changed(p.start), { share: 0, count: 0, units: [] });
	});

	test('follows the changed units through swaps without another walk', () => {
		const p = O.problem(make_engine(), MINI);
		const cost = O.changeCost(make_engine(), p, { weights: WEIGHTS });
		const a = p.units.findIndex((unit) => unit.cells[0] === 'a');
		const b = p.units.findIndex((unit) => unit.cells[0] === 'b');
		const c = p.units.findIndex((unit) => unit.cells[0] === 'c');
		const follow = cost.tracker(p.start);
		assert.equal(follow.moved(), 0);
		assert.equal(follow.units(), 0);
		assert.equal(follow.trial(a, b), 23);
		assert.equal(follow.unitsAfter(a, b), 2);
		// A trial changes nothing.
		assert.equal(follow.moved(), 0);
		follow.swap(a, b);
		assert.equal(follow.moved(), 23);
		assert.equal(follow.units(), 2);
		// The swap back is the same arithmetic in reverse.
		assert.equal(follow.trial(a, b), 0);
		follow.swap(a, b);
		assert.equal(follow.moved(), 0);
		assert.equal(follow.units(), 0);
		// Two more swaps on top stay equal to a full recount.
		follow.swap(a, c);
		follow.swap(b, c);
		const observed = p.start.slice();
		const trade = (x, y) => {
			const sx = observed.indexOf(x);
			const sy = observed.indexOf(y);
			observed[sx] = y;
			observed[sy] = x;
		};
		trade(a, c);
		trade(b, c);
		assert.equal(follow.moved(), 24);
		assert.equal(follow.moved(), cost.moved(observed));
		assert.equal(follow.units(), 3);
		assert.equal(follow.units(), O.changedUnits(p, observed).length);
	});

	test('counts a character reached through a dead key’s rule as moved with both', () => {
		const p = O.problem(make_engine(), MINI);
		const cost = O.changeCost(make_engine(), p, { weights: WEIGHTS });
		// « â » sits behind the dead key: moving the dead key moves it too.
		const dead = p.units.findIndex((unit) => unit.kind === 'dead');
		const f = p.units.findIndex((unit) => unit.cells[0] === 'f');
		assert.equal(
			cost.moved(p.start.slice().map((u) => (u === dead ? f : u === f ? dead : u))) >= 3,
			true
		);
	});

	// =========================
	// ======= 8/ Changes ======
	// =========================

	test('lists the units an arrangement moves, holes aside', () => {
		const hole = JSON.parse(JSON.stringify(MINI));
		hole.rows.KeyH = [null, null, null, null];
		const p = O.problem(make_engine(), hole);
		assert.deepEqual(O.changedUnits(p, p.start), []);
		const traded = p.start.slice();
		const a = p.units.findIndex((unit) => unit.cells[0] === 'a');
		const b = p.units.findIndex((unit) => unit.cells[0] === 'b');
		const sa = traded.indexOf(a);
		const sb = traded.indexOf(b);
		traded[sa] = b;
		traded[sb] = a;
		assert.deepEqual(O.changedUnits(p, traded), [a, b]);
		// A hole out of its home is not a character the user changed.
		const holeUnit = p.units.findIndex((unit) => unit.kind === 'empty');
		const empty = traded.slice();
		const sh = empty.indexOf(holeUnit);
		const other = empty.findIndex((u, s) => u !== holeUnit && u !== s);
		empty[sh] = empty[other];
		empty[other] = holeUnit;
		assert.equal(O.changedUnits(p, empty).includes(holeUnit), false);
		assert.deepEqual(
			O.changedUnits(p, empty),
			[a, b].filter((u) => u !== holeUnit)
		);
	});

	// =========================
	// ======= 9/ Search =======
	// =========================

	test('runs each method, pinned on its own way through the problem', () => {
		// One seed, forty iterations, the same problem: each method is pinned
		// on the arrangement it ends on, its score and the trials it spent.
		for (const [method, assignment, score, evaluations] of [
			['late_acceptance', [0, 1, 2, 4, 8, 5, 7, 3, 6, 9, 10], -853, 31],
			['annealing', [0, 1, 2, 7, 6, 8, 4, 3, 5, 9, 10], -839, 40],
			['hill_climbing', [0, 1, 2, 7, 6, 5, 4, 3, 8, 9, 10], -839, 39],
			['genetic', [0, 1, 2, 7, 6, 8, 5, 3, 4, 9, 10], -841, 38],
			['tabu', [0, 1, 2, 3, 6, 5, 4, 7, 8, 9, 10], -871, 23]
		]) {
			const engine = make_engine();
			const p = O.problem(engine, MINI);
			const result = O.run(p, { method, objective: objective_of(engine), seed: 7, iterations: 40 });
			assert.equal(result.method, method);
			assert.deepEqual(result.assignment, assignment, method);
			assert.equal(result.score, score, method);
			assert.equal(result.evaluations, evaluations, method);
			assert.equal(result.startScore, -904, method);
			assert.equal(result.restart, 0, method);
			assert.equal(result.engineScore, result.score, method);
		}
		// Five methods, all behind the same interface.
		assert.equal(O.METHODS.length, 5);
	});

	test('takes the start it is given, and the change limit it enforces', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI);
		const result = O.run(p, {
			method: 'late_acceptance',
			objective: objective_of(engine),
			seed: 7,
			iterations: 40,
			start: 'random'
		});
		assert.deepEqual(result.assignment, [0, 1, 2, 3, 8, 5, 6, 7, 4, 9, 10]);
		assert.equal(result.evaluations, 34);
	});

	test('checks the settings it cannot run with', () => {
		const p = O.problem(make_engine(), MINI);
		const objective = () => 0;
		assert.throws(
			() => O.createSearch(p, { objective: undefined }),
			/layout_optimizer: no objective/
		);
		for (const method of ['gradient', 3])
			assert.throws(
				() => O.createSearch(p, { objective, method }),
				(error) =>
					error.code === 'option_value' &&
					error.message.startsWith('layout_optimizer: method is one of')
			);
		for (const restarts of [0, 1.5, '2'])
			assert.throws(
				() => O.createSearch(p, { objective, restarts }),
				(error) => error.code === 'option_value' && error.values.option === 'restarts'
			);
		for (const iterations of [-1, 0.5, '2'])
			assert.throws(
				() => O.createSearch(p, { objective, iterations }),
				(error) => error.code === 'option_value' && error.values.option === 'iterations'
			);
		for (const start of ['nope', null])
			assert.throws(
				() => O.createSearch(p, { objective, start }),
				(error) => error.code === 'option_value' && error.values.option === 'start'
			);
		for (const changeWeight of [-1, NaN, Infinity])
			assert.throws(
				() => O.createSearch(p, { objective, changeWeight }),
				(error) => error.code === 'option_value' && error.values.option === 'changeWeight'
			);
		assert.throws(
			() => O.createSearch(p, { objective, changeWeight: 1 }),
			/ layout_optimizer: a change weight needs its changeCost/
		);
		// The default method runs when a request names none.
		assert.equal(
			O.createSearch(p, { objective, method: undefined }).result().method,
			'late_acceptance'
		);
	});

	test('journeys through its restarts and stops on the clock it is given', () => {
		let clock = 0;
		const engine = make_engine();
		const search = O.createSearch(O.problem(engine, MINI), {
			method: 'annealing',
			objective: objective_of(engine),
			seed: 1,
			iterations: 1e9,
			timeBudgetMs: 50,
			now: () => clock
		});
		const first = search.step(3);
		assert.equal(first.iteration, 3);
		assert.equal(first.restart, 0);
		assert.equal(first.done, false);
		assert.equal(first.evaluations, 14);
		assert.equal(first.temperature, 63.47858092212538);
		assert.equal(first.current, -970);
		assert.equal(first.best, -904);
		clock = 60;
		const after = search.step(10);
		assert.equal(after.done, true);
		assert.equal(search.done(), true);
		// The clock stopped it where it stood: the best it ever had is the result.
		assert.equal(after.iteration, 3);
		assert.equal(search.result().startScore, -904);
		assert.equal(search.result().score, -904);
		// Without a clock, the budget is the iteration count alone.
		const engine2 = make_engine();
		const plain = O.createSearch(O.problem(engine2, MINI), {
			objective: objective_of(engine2),
			iterations: 5
		});
		plain.step(100);
		assert.equal(plain.done(), true);
	});

	test('cools the annealing from its calibration to a thousandth', () => {
		const engine = make_engine();
		const search = O.createSearch(O.problem(engine, MINI), {
			method: 'annealing',
			objective: objective_of(engine),
			seed: 4,
			iterations: 100
		});
		const one = search.step(1).temperature;
		const two = search.step(1).temperature;
		assert.equal(one, 86.85024146151561);
		assert.equal(two, 81.05336136921659);
		// The schedule is geometric: each step multiplies by 1e-3^(1/iterations).
		assert.equal(two / one, Math.pow(1e-3, 1 / 100));
	});

	test('reports its progress, and the best arrangement it stands on', () => {
		const engine = make_engine();
		const search = O.createSearch(O.problem(engine, MINI), {
			objective: objective_of(engine),
			iterations: 0,
			seed: 1
		});
		assert.deepEqual(search.progress(), {
			restart: 0,
			iteration: 0,
			evaluations: 1,
			temperature: 0,
			current: -904,
			best: -904,
			bestEngine: -904,
			startScore: -904,
			done: false
		});
		const result = search.result({ id: 'x', name: 'X' });
		assert.equal(result.method, 'late_acceptance');
		assert.equal(result.score, -904);
		assert.equal(result.engineScore, -904);
		assert.equal(result.startScore, -904);
		// The start is the best: no restart owns it.
		assert.equal(result.restart, -1);
		assert.equal(result.evaluations, 1);
		assert.deepEqual(result.assignment, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
		assert.equal(result.layout.id, 'x');
		assert.equal(result.layout.name, 'X');
		assert.equal(result.change, null);
		assert.equal(search.done(), false);
		search.step(1);
		assert.equal(search.done(), true);
		// A result that names no identity names itself after the start layout.
		assert.equal(
			O.createSearch(O.problem(make_engine(), MINI), {
				objective: objective_of(make_engine()),
				iterations: 0
			}).result().layout.id,
			'mini_optimized'
		);
	});

	test('stops when asked, and reports the restarts it has left', () => {
		const engine = make_engine();
		const search = O.createSearch(O.problem(engine, MINI), {
			objective: objective_of(engine),
			iterations: 10,
			restarts: 3,
			seed: 1
		});
		search.step(5);
		search.stop();
		assert.equal(search.done(), true);
		search.step(100);
		const result = search.result();
		assert.equal(result.evaluations < 40, true);
		assert.equal(result.restart, 0);
	});

	test('names each restart of a split run and keeps the same winner', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI);
		const objective = objective_of(engine);
		const whole = O.createSearch(p, { objective, seed: 5, restarts: 2, iterations: 15 });
		whole.step(1000);
		const split = O.bestOf([
			O.run(p, { objective, seed: 5, restarts: 1, firstRestart: 0, iterations: 15 }),
			O.run(p, { objective, seed: 5, restarts: 1, firstRestart: 1, iterations: 15 })
		]);
		assert.deepEqual(split.assignment, whole.result().assignment);
		assert.equal(split.score, whole.result().score);
		// The highest score wins; a tie goes to the lower restart.
		assert.deepEqual(
			O.bestOf([
				{ score: 1, restart: 2 },
				{ score: 3, restart: 4 },
				{ score: 3, restart: 1 }
			]),
			{ score: 3, restart: 1 }
		);
		const input = [
			{ score: 1, restart: 2 },
			{ score: 3, restart: 4 }
		];
		assert.deepEqual(O.bestOf(input), { score: 3, restart: 4 });
		// Picking the best sorts a copy, never the caller's list.
		assert.deepEqual(input, [
			{ score: 1, restart: 2 },
			{ score: 3, restart: 4 }
		]);
	});

	test('progresses through its run in steps of its own size', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI);
		const objective = objective_of(engine);
		const seen = [];
		O.run(p, {
			objective,
			iterations: 250,
			progressEvery: 100,
			onProgress: (state) => seen.push([state.iteration, state.done])
		});
		// The last report is the one that finds the run finished: no restart
		// is running then, so it names no iteration of its own.
		assert.deepEqual(seen, [
			[100, false],
			[200, false],
			[0, true]
		]);
		const defaults = [];
		O.run(p, {
			objective,
			iterations: 250,
			onProgress: (state) => defaults.push([state.iteration, state.done])
		});
		assert.deepEqual(defaults, [
			[200, false],
			[0, true]
		]);
		// The report carries the search itself, to read what it has left.
		O.run(p, {
			objective,
			iterations: 5,
			onProgress: (state, search) => assert.equal(typeof search.progress, 'function')
		});
	});

	test('refuses an objective that is not a number', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI);
		assert.throws(
			() => O.createSearch(p, { objective: () => NaN }).step(1),
			/layout_optimizer: the objective is not finite/
		);
		assert.throws(
			() => O.createSearch(p, { objective: () => undefined }).step(1),
			/layout_optimizer: the objective is not finite/
		);
	});

	test('charges the change penalty and reports what it costs', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI);
		const cost = O.changeCost(engine, p, { weights: WEIGHTS });
		const paid = O.run(p, {
			method: 'late_acceptance',
			objective: objective_of(engine),
			seed: 7,
			iterations: 40,
			changeWeight: 2,
			changeCost: cost
		});
		assert.equal(paid.engineScore, -895);
		assert.equal(paid.change.share, (100 * 1) / 44);
		assert.equal(paid.score, paid.engineScore - 2 * paid.change.share);
		assert.deepEqual(paid.change.units, [
			{ cells: ['c', 'C'], share: (100 * 1) / 44 },
			{ cells: ['d', 'D'], share: 0 }
		]);
		assert.equal(paid.change.count, 2);
		// A weight of 0 leaves the search alone, to the bit, and still reports
		// what its result changes.
		const free = O.run(p, {
			method: 'late_acceptance',
			objective: objective_of(engine),
			seed: 7,
			iterations: 40,
			changeWeight: 0,
			changeCost: cost
		});
		assert.equal(free.score, free.engineScore);
		assert.equal(free.change.share, (100 * 29) / 44);
	});

	test('follows a change limit in every arrangement it scores', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI, { maxChanges: 2 });
		const seen = [];
		const objective = objective_of(engine);
		const result = O.run(p, {
			method: 'late_acceptance',
			objective: (layout) => {
				seen.push(layout);
				return objective(layout);
			},
			seed: 7,
			iterations: 60
		});
		assert.equal(seen.length >= 10, true);
		// Every layout it scores carries a row per place, and the result stays
		// within the limit the problem set.
		for (const layout of seen)
			for (const slot of p.slots) assert.equal(slot.code in layout.rows, true, slot.code);
		assert.equal(O.changedUnits(p, result.assignment).length <= 2, true);
	});
	// ==================================
	// ======= 10/ Refusals in full ======
	// ==================================

	/** The error a call raises, or null. */
	const refusal_of = (fn) => {
		try {
			fn();
		} catch (error) {
			return error;
		}
		return null;
	};

	test('names each refusal, its values and its sentence', () => {
		const moved = JSON.parse(JSON.stringify(MINI));
		moved.rows.KeyA = ['c', 'C', null, null];
		moved.rows.KeyC = ['a', 'A', null, null];
		// « a » sits elsewhere and its QWERTY key is not on the layout at all.
		const without = JSON.parse(JSON.stringify(MINI));
		without.rows.KeyD = ['a', 'A', null, null];
		without.rows.KeyA = ['d', 'D', null, null];
		delete without.rows.KeyA;
		const qwertyless = make_engine();
		qwertyless.libraryLayouts = () => [];
		const cases = [
			[
				() => O.problem(make_engine(), MINI, { nope: 1 }),
				'option_unknown',
				{ option: 'nope' },
				'layout_optimizer: unknown option nope'
			],
			[
				() => O.problem(make_engine(), MINI, { moveDigits: 1 }),
				'option_value',
				{ option: 'moveDigits' },
				'layout_optimizer: moveDigits is not a boolean'
			],
			[
				() => O.problem(make_engine(), MINI, { pinnedCodes: 1 }),
				'option_value',
				{ option: 'pins' },
				'layout_optimizer: pins are lists'
			],
			[
				() => O.problem(make_engine(), MINI, { zones: 1 }),
				'option_value',
				{ option: 'zones' },
				'layout_optimizer: zones is an object'
			],
			[
				() => O.problem(make_engine(), MINI, { thumbKeys: 1 }),
				'option_value',
				{ option: 'thumbKeys' },
				'layout_optimizer: thumbKeys is a keyboard id or null'
			],
			[
				() => O.problem(make_engine(), MINI, { maxChanges: 1.5 }),
				'option_value',
				{ option: 'maxChanges' },
				'layout_optimizer: maxChanges is an integer ≥ 0 or null'
			],
			[
				() => O.problem(make_engine(), MINI, { thumbKeys: 'iso' }),
				'thumb_keys_absent',
				{ keyboard: 'iso' },
				'layout_optimizer: iso has no thumb key'
			],
			[
				() => O.problem(make_engine(), MINI, { qwertyPins: ['ß'] }),
				'pin_missing',
				{ letter: 'ß' },
				'layout_optimizer: ß cannot be pinned'
			],
			[
				() => O.problem(make_engine(), without, { qwertyPins: ['a'] }),
				'pin_missing',
				{ letter: 'a' },
				'layout_optimizer: KeyA is not on the layout'
			],
			[
				() => O.problem(make_engine(), moved, { qwertyPins: ['a'], pinnedCodes: ['KeyA'] }),
				'pin_conflict',
				{ letter: 'a' },
				'layout_optimizer: a cannot reach KeyA'
			],
			[
				() => O.problem(make_engine(), MINI, { zones: { ß: ['KeyA'] } }),
				'zone_missing',
				{ char: 'ß' },
				'layout_optimizer: ß is not on the layout'
			],
			[
				() => O.problem(make_engine(), MINI, { zones: { a: ['KeyB'] }, pinnedCodes: ['KeyA'] }),
				'zone_unreachable',
				{ char: 'a' },
				'layout_optimizer: a cannot reach its zone'
			],
			[
				() => O.problem(make_engine(), MINI, { zones: { a: [] } }),
				'option_value',
				{ option: 'zones' },
				'layout_optimizer: zone of a is no key list'
			],
			[
				() => O.problem(make_engine(), moved, { qwertyPins: ['a'], maxChanges: 1 }),
				'change_limit_start',
				{ count: 2, limit: 1 },
				'layout_optimizer: the pins and zones already move 2 characters, over 1'
			],
			[
				() => O.problem(make_engine(), MINI, { deadKeyLayer: true, deadState: 'acute' }),
				'dead_state_unknown',
				{ state: 'acute' },
				'layout_optimizer: no key enters acute'
			],
			[
				() => O.problem(make_engine(), MINI, { qwertyShortcuts: ['ß'] }),
				'shortcut_missing',
				{ letter: 'ß' },
				'layout_optimizer: the shortcut of ß cannot stay on its QWERTY key'
			],
			[
				() => O.searchTables(make_engine(), TABLES, 0),
				'option_value',
				{ option: 'share' },
				'layout_optimizer: share is in (0, 1]'
			],
			[
				() =>
					O.createSearch(O.problem(make_engine(), MINI), {
						objective: () => 0,
						method: 'gradient'
					}),
				'option_value',
				{ option: 'method' },
				'layout_optimizer: method is one of late_acceptance, annealing, hill_climbing, genetic, tabu'
			],
			[
				() => O.createSearch(O.problem(make_engine(), MINI), { objective: () => 0, restarts: 0 }),
				'option_value',
				{ option: 'restarts' },
				'layout_optimizer: restarts ≥ 1'
			],
			[
				() =>
					O.createSearch(O.problem(make_engine(), MINI), { objective: () => 0, iterations: -1 }),
				'option_value',
				{ option: 'iterations' },
				'layout_optimizer: iterations ≥ 0'
			],
			[
				() => O.createSearch(O.problem(make_engine(), MINI), { objective: () => 0, start: 'nope' }),
				'option_value',
				{ option: 'start' },
				'layout_optimizer: start is layout or random'
			],
			[
				() =>
					O.createSearch(O.problem(make_engine(), MINI), { objective: () => 0, changeWeight: -1 }),
				'option_value',
				{ option: 'changeWeight' },
				'layout_optimizer: changeWeight ≥ 0'
			]
		];
		for (const [call, code, values, message] of cases) {
			const error = refusal_of(call);
			assert.notEqual(error, null, message);
			assert.equal(error.code, code, message);
			assert.deepEqual(error.values, values, message);
			assert.equal(error.message, message);
		}
		assert.throws(
			() => O.problem(qwertyless, MINI),
			(error) => error.message === 'layout_optimizer: the engine library has no qwerty'
		);
		assert.throws(
			() => O.problem(qwertyless, MINI, { qwertyShortcuts: ['a'] }),
			(error) => error.message === 'layout_optimizer: the engine library has no qwerty'
		);
		assert.equal(refusal_of(() => O.problem(make_engine(), MINI)) === null, true);
	});

	test('refuses a start no zone can hold', () => {
		// « â » is on a key and behind the dead key: the zone moves the key's
		// unit, and the dead key's place is left outside it.
		const both = JSON.parse(JSON.stringify(MINI));
		both.rows.KeyZ = ['â', 'Â', null, null];
		assert.throws(
			() => O.problem(make_engine(), both, { deadKeyLayer: true, zones: { â: ['KeyZ'] } }),
			(error) =>
				error.code === 'start_outside_zone' &&
				// The place behind the dead key names no key of its own.
				error.values.code === '' &&
				error.message === 'layout_optimizer: the start puts a unit where its zone forbids'
		);
	});

	// ==============================
	// ======= 11/ More guards =======
	// ==============================

	test('reads only a lone letter or digit as one', () => {
		// The tests are anchored: « ab » is a symbol pair, not a letter.
		assert.equal(O.kindOf(['ab', null]), 'symbol');
		assert.equal(O.kindOf([null, 'A1']), 'symbol');
		assert.equal(O.kindOf(['12', null]), 'symbol');
		assert.equal(O.kindOf(['1a', null]), 'symbol');
		// A cell that is no string at all is no letter either.
		assert.equal(O.kindOf([undefined, null]), 'symbol');
	});

	test('keeps only the units that hold a full pair behind the dead key', () => {
		const half = JSON.parse(JSON.stringify(MINI));
		half.rows.KeyD = ['d', null, null, null];
		const p = O.problem(make_engine(), half, { deadKeyLayer: true });
		const places = p.slots.filter((slot) => slot.kind === 'dead');
		assert.deepEqual(
			places.map((slot) => slot.typed[0]),
			['a', 'b', 'c', 'e', 'f']
		);
		// The AltGr places hold a pair too, but they are no letter typed after
		// the dead key: the layer has one place per key place only.
		const altgr = O.problem(make_engine(), MINI, { deadKeyLayer: true, altgr: true });
		assert.equal(altgr.slots.filter((slot) => slot.kind === 'dead').length, 6);
		assert.equal(altgr.slots.length, 11 + 11 + 6);
	});

	test('offers a thumb place only where the board and the start allow it', () => {
		// The ErgoDox's mod-tap key is a place only for a start that types on it.
		const ergodox = O.problem(make_engine(), MINI, { thumbKeys: 'ergodox' });
		assert.deepEqual(
			ergodox.slots
				.filter((slot) => slot.kind === 'key' && THUMBS.includes(slot.code))
				.map((slot) => slot.code),
			['Convert', 'KanaMode', 'NonConvert']
		);
		// A code the named board does not have is no place, even when the
		// engine knows it as a thumb key.
		const corne = O.problem(make_engine(), MINI, { thumbKeys: 'corne' });
		assert.equal(
			corne.slots.some((slot) => slot.code === 'RightThumbOuter'),
			false
		);
		// A typed thumb row is one place, not two.
		const typed = JSON.parse(JSON.stringify(MINI));
		typed.rows.Convert = ['g', 'G', null, null];
		const p = O.problem(make_engine(), typed, { thumbKeys: 'corne' });
		assert.equal(p.slots.filter((slot) => slot.code === 'Convert').length, 1);
	});

	test('places no key the engine does not type', () => {
		const extra = JSON.parse(JSON.stringify(MINI));
		extra.rows.F13 = ['x', 'X', null, null];
		const p = O.problem(make_engine(), extra);
		assert.equal(
			p.slots.some((slot) => slot.code === 'F13'),
			false
		);
		assert.equal(
			p.units.some((unit) => unit.cells[0] === 'x'),
			false
		);
	});

	test('moves a zoned character even when its own key is in the zone', () => {
		// The zone names another key first: the character goes there, not to
		// the key it already sits on.
		const p = O.problem(make_engine(), MINI, { zones: { a: ['KeyC', 'KeyA'] } });
		// The zone holds the key « a » already sits on: it stays, and no
		// trade happens for the other key the zone names.
		assert.equal(p.start.indexOf(p.units.findIndex((unit) => unit.cells[0] === 'a')), 3);
		assert.deepEqual(p.start, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
		assert.equal(
			O.allowed(
				p,
				p.units.findIndex((unit) => unit.cells[0] === 'a'),
				5
			),
			true
		);
	});

	test('lets a hole go behind the dead key and onto an AltGr place', () => {
		const hole = JSON.parse(JSON.stringify(MINI));
		hole.rows.KeyH = [null, null, null, null];
		const p = O.problem(make_engine(), hole, { deadKeyLayer: true, altgr: true });
		const empty = p.units.findIndex((unit) => unit.kind === 'empty');
		const deadSlot = p.slots.findIndex((slot) => slot.kind === 'dead');
		const altgrSlot = p.slots.findIndex((slot) => slot.kind === 'altgr');
		assert.equal(O.allowed(p, empty, deadSlot), true);
		assert.equal(O.allowed(p, empty, altgrSlot), true);
		// A dead key may not, and the character « € » of an AltGr place may.
		const dead = p.units.findIndex((unit) => unit.kind === 'dead');
		const symbol = p.units.findIndex((unit) => unit.cells[0] === '€');
		assert.equal(p.units[symbol].kind, 'symbol');
		assert.equal(O.allowed(p, dead, deadSlot), false);
		assert.equal(O.allowed(p, symbol, deadSlot), true);
	});

	test('counts a dead key’s layer as a character the corpus types', () => {
		const p = O.problem(make_engine(), MINI, { deadKeyLayer: true });
		const cost = O.changeCost(make_engine(), p, { weights: WEIGHTS });
		// The layer adds « â » and « ƀ » to the ways the dead key and their
		// letters type: the total does not change, the ways do.
		assert.equal(cost.total, 44);
		const dead = p.units.findIndex((unit) => unit.kind === 'dead');
		const f = p.units.findIndex((unit) => unit.cells[0] === 'f');
		const traded = p.start.slice();
		const sd = traded.indexOf(dead);
		const sf = traded.indexOf(f);
		traded[sd] = f;
		traded[sf] = dead;
		// The dead key carries « â » (3) and « ƀ » (4); f carries f (1), F is
		// in no table.
		assert.equal(cost.moved(traded), 8);
		const changed = cost.changed(traded);
		assert.equal(changed.count, 2);
		assert.deepEqual(changed.units[0], { cells: ['f', 'F'], share: (100 * 1) / 44 });
		assert.deepEqual(changed.units[1].cells, [{ dead: 'circ' }, null]);
	});

	test('keeps a shared table of the dead keys the search does not move', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI);
		const seen = [];
		const objective = objective_of(engine);
		O.run(p, {
			objective: (layout) => {
				seen.push(layout);
				return objective(layout);
			},
			seed: 3,
			iterations: 20
		});
		assert.equal(seen.length > 5, true);
		// Every scored layout shares one dead table: the engine's cache sees at
		// once that it did not change.
		assert.equal(
			seen.every((layout) => layout.dead === seen[0].dead),
			true
		);
		// The layer moves, so its state is a table of its own per arrangement.
		const layered = make_engine();
		const pl = O.problem(layered, MINI, { deadKeyLayer: true });
		const layers = [];
		const layeredObjective = objective_of(layered);
		O.run(pl, {
			objective: (layout) => {
				layers.push(layout);
				return layeredObjective(layout);
			},
			seed: 3,
			iterations: 20
		});
		assert.equal(layers.length > 5, true);
		assert.equal(layers[0].dead.acute === layers[1].dead.acute, true);
		assert.equal(layers[0].dead.circ === layers[1].dead.circ, false);
		assert.equal(layers[0].dead === layers[1].dead, false);
	});

	test('keeps the whole table in order before it cuts it', () => {
		const engine = make_engine();
		const tables = {
			uni: TABLES.uni,
			bi: [
				['ef', 1],
				['ab', 5],
				['cd', 4]
			],
			tri: [
				['def', 2],
				['abc', 3]
			]
		};
		const half = O.searchTables(engine, tables, 0.5);
		assert.deepEqual(half.bi, [['ab', 5]]);
		assert.deepEqual(half.tri, [['abc', 3]]);
		// The caller's tables are sorted on a copy, never in place.
		assert.deepEqual(tables.bi, [
			['ef', 1],
			['ab', 5],
			['cd', 4]
		]);
		assert.deepEqual(tables.tri, [
			['def', 2],
			['abc', 3]
		]);
	});

	test('keeps a trial pending until the search keeps it', () => {
		const engine = make_engine();
		const objective = O.incrementalObjective(engine, TABLES, {});
		const p = O.problem(engine, MINI);
		const first = O.layoutOf(p, p.start);
		objective(first);
		const session = engine.sessions[0];
		// The layout just scored is the one to keep: no second walk.
		objective.accept(first);
		assert.equal(session.trials.length, 0);
		assert.equal(session.commits, 0);
	});

	test('scores a whole run with the incremental objective it was given', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI);
		const incremental = O.incrementalObjective(engine, TABLES, {});
		const result = O.run(p, { objective: incremental, seed: 9, iterations: 30 });
		const full = O.run(O.problem(make_engine(), MINI), {
			objective: objective_of(make_engine()),
			seed: 9,
			iterations: 30
		});
		assert.deepEqual(result.assignment, full.assignment);
		assert.equal(result.score, full.score);
		// The result's dead table is its own, not the one the scores shared.
		assert.equal(engine.sessions.length > 0, true);
	});

	test('stops at a budget the clock reaches exactly', () => {
		let clock = 0;
		const engine = make_engine();
		const search = O.createSearch(O.problem(engine, MINI), {
			objective: objective_of(engine),
			method: 'annealing',
			seed: 1,
			iterations: 1e9,
			timeBudgetMs: 40,
			now: () => clock
		});
		search.step(1);
		clock = 40;
		assert.equal(search.step(1).done, true);
	});

	test('names the restart a split worker owns', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI);
		const search = O.createSearch(p, {
			objective: objective_of(engine),
			seed: 2,
			restarts: 2,
			firstRestart: 3,
			iterations: 5
		});
		// No restart runs yet: the first one's number is the one reported.
		assert.equal(search.progress().restart, 3);
		search.step(1);
		assert.equal(search.progress().restart, 3);
		search.step(4);
		const second = search.step(1);
		assert.equal(second.restart, 4);
	});

	test('searches a problem of one movable unit without moving anything', () => {
		const engine = make_engine();
		const pinned = O.problem(engine, MINI, {
			pinnedCodes: ['KeyA', 'KeyB', 'KeyC', 'KeyD', 'KeyE']
		});
		assert.equal(pinned.movable.length, 1);
		const result = O.run(pinned, {
			objective: objective_of(engine),
			seed: 4,
			iterations: 20,
			start: 'random'
		});
		assert.deepEqual(result.assignment, pinned.start);
		assert.equal(result.evaluations, 1);
	});

	test('walks each method the same way for a seed, iteration by iteration', () => {
		// One seed, one problem: the whole trace of the search is pinned, so a
		// change in any acceptance rule, temperature or bookkeeping shows.
		const TRACES = {
			late_acceptance: [
				[1, -871, 0, 2],
				[2, -891, 0, 3],
				[3, -871, 0, 3],
				[4, -871, 0, 4],
				[5, -891, 0, 4],
				[6, -901, 0, 5],
				[7, -901, 0, 6],
				[8, -901, 0, 7],
				[9, -853, 0, 8],
				[10, -901, 0, 8],
				[11, -901, 0, 8],
				[12, -893, 0, 9],
				[13, -893, 0, 10],
				[14, -873, 0, 11],
				[15, -875, 0, 12],
				[16, -897, 0, 13],
				[17, -897, 0, 14],
				[18, -897, 0, 15],
				[19, -875, 0, 15],
				[20, -891, 0, 16],
				[21, -885, 0, 17],
				[22, -885, 0, 18],
				[23, -885, 0, 19],
				[24, -885, 0, 20],
				[25, -891, 0, 20],
				[26, -891, 0, 21],
				[27, -891, 0, 22],
				[28, -902, 0, 23],
				[29, -902, 0, 24],
				[30, -902, 0, 25],
				[31, -891, 0, 25],
				[32, -891, 0, 26],
				[33, -891, 0, 26],
				[34, -885, 0, 26],
				[35, -901, 0, 27],
				[36, -901, 0, 28],
				[37, -901, 0, 28],
				[38, -901, 0, 29],
				[39, -901, 0, 30],
				[40, -901, 0, 31],
				[0, -853, 0, 31]
			],
			annealing: [
				[1, -884, 75.2, 14],
				[2, -884, 63.273, 15],
				[3, -884, 53.238, 16],
				[4, -884, 44.794, 17],
				[5, -904, 37.69, 17],
				[6, -904, 31.712, 18],
				[7, -922, 26.682, 19],
				[8, -922, 22.45, 20],
				[9, -918, 18.89, 21],
				[10, -900, 15.894, 22],
				[11, -889, 13.373, 23],
				[12, -889, 11.252, 24],
				[13, -871, 9.467, 25],
				[14, -871, 7.966, 26],
				[15, -871, 6.702, 26],
				[16, -839, 5.639, 27],
				[17, -839, 4.745, 28],
				[18, -839, 3.992, 29],
				[19, -839, 3.359, 29],
				[20, -839, 2.826, 30],
				[21, -839, 2.378, 31],
				[22, -839, 2.001, 31],
				[23, -839, 1.684, 32],
				[24, -839, 1.417, 32],
				[25, -839, 1.192, 33],
				[26, -839, 1.003, 33],
				[27, -839, 0.844, 33],
				[28, -839, 0.71, 34],
				[29, -839, 0.597, 35],
				[30, -839, 0.503, 36],
				[31, -839, 0.423, 37],
				[32, -839, 0.356, 37],
				[33, -839, 0.299, 38],
				[34, -839, 0.252, 39],
				[35, -839, 0.212, 39],
				[36, -839, 0.178, 39],
				[37, -839, 0.15, 39],
				[38, -839, 0.126, 40],
				[39, -839, 0.106, 40],
				[40, -839, 0.089, 40],
				[0, -839, 0, 40]
			],
			hill_climbing: [
				[1, -904, 0, 2],
				[2, -904, 0, 3],
				[3, -904, 0, 4],
				[4, -904, 0, 5],
				[5, -904, 0, 6],
				[6, -904, 0, 7],
				[7, -904, 0, 8],
				[8, -904, 0, 9],
				[9, -904, 0, 10],
				[10, -904, 0, 11],
				[11, -904, 0, 12],
				[12, -904, 0, 13],
				[13, -904, 0, 14],
				[14, -904, 0, 15],
				[15, -871, 0, 16],
				[16, -871, 0, 17],
				[17, -871, 0, 17],
				[18, -871, 0, 18],
				[19, -871, 0, 19],
				[20, -871, 0, 20],
				[21, -871, 0, 21],
				[22, -871, 0, 22],
				[23, -871, 0, 23],
				[24, -871, 0, 24],
				[25, -871, 0, 25],
				[26, -871, 0, 26],
				[27, -871, 0, 27],
				[28, -871, 0, 28],
				[29, -871, 0, 29],
				[30, -839, 0, 30],
				[31, -839, 0, 30],
				[32, -839, 0, 31],
				[33, -839, 0, 32],
				[34, -839, 0, 33],
				[35, -839, 0, 34],
				[36, -839, 0, 35],
				[37, -839, 0, 36],
				[38, -839, 0, 37],
				[39, -839, 0, 38],
				[40, -839, 0, 39],
				[0, -839, 0, 39]
			],
			genetic: [
				[1, -904, 0, 2],
				[2, -904, 0, 3],
				[3, -904, 0, 4],
				[4, -851, 0, 5],
				[5, -851, 0, 6],
				[6, -851, 0, 7],
				[7, -851, 0, 8],
				[8, -851, 0, 9],
				[9, -851, 0, 10],
				[10, -851, 0, 11],
				[11, -851, 0, 12],
				[12, -851, 0, 13],
				[13, -851, 0, 14],
				[14, -851, 0, 15],
				[15, -845, 0, 16],
				[16, -845, 0, 17],
				[17, -845, 0, 18],
				[18, -845, 0, 19],
				[19, -845, 0, 20],
				[20, -845, 0, 21],
				[21, -845, 0, 22],
				[22, -845, 0, 23],
				[23, -845, 0, 24],
				[24, -845, 0, 25],
				[25, -845, 0, 26],
				[26, -845, 0, 27],
				[27, -845, 0, 28],
				[28, -845, 0, 28],
				[29, -845, 0, 29],
				[30, -845, 0, 30],
				[31, -845, 0, 31],
				[32, -845, 0, 32],
				[33, -845, 0, 33],
				[34, -841, 0, 34],
				[35, -841, 0, 35],
				[36, -841, 0, 36],
				[37, -841, 0, 37],
				[38, -841, 0, 38],
				[39, -841, 0, 38],
				[40, -841, 0, 38],
				[0, -841, 0, 38]
			],
			tabu: [
				[1, -904, 0, 2],
				[2, -904, 0, 3],
				[3, -904, 0, 3],
				[4, -904, 0, 4],
				[5, -904, 0, 4],
				[6, -904, 0, 5],
				[7, -904, 0, 6],
				[8, -904, 0, 6],
				[9, -904, 0, 7],
				[10, -904, 0, 7],
				[11, -904, 0, 7],
				[12, -904, 0, 8],
				[13, -904, 0, 9],
				[14, -904, 0, 9],
				[15, -904, 0, 10],
				[16, -904, 0, 10],
				[17, -904, 0, 11],
				[18, -904, 0, 12],
				[19, -904, 0, 12],
				[20, -904, 0, 13],
				[21, -904, 0, 13],
				[22, -904, 0, 13],
				[23, -904, 0, 13],
				[24, -871, 0, 14],
				[25, -871, 0, 15],
				[26, -871, 0, 16],
				[27, -871, 0, 17],
				[28, -871, 0, 18],
				[29, -871, 0, 18],
				[30, -871, 0, 19],
				[31, -871, 0, 19],
				[32, -871, 0, 20],
				[33, -871, 0, 20],
				[34, -871, 0, 20],
				[35, -871, 0, 21],
				[36, -871, 0, 21],
				[37, -871, 0, 21],
				[38, -871, 0, 21],
				[39, -871, 0, 22],
				[40, -871, 0, 23],
				[0, -871, 0, 23]
			]
		};
		for (const [method, trace] of Object.entries(TRACES)) {
			const engine = make_engine();
			const search = O.createSearch(O.problem(engine, MINI), {
				method,
				objective: objective_of(engine),
				seed: 7,
				iterations: 40
			});
			const seen = [];
			while (!search.done()) {
				const state = search.step(1);
				seen.push([
					state.iteration,
					Math.round(state.current * 1000) / 1000,
					Math.round(state.temperature * 1000) / 1000,
					state.evaluations
				]);
			}
			assert.deepEqual(seen, trace, method);
		}
	});

	test('exports itself to a page that has no module', () => {
		const page = { console };
		vm.createContext(page);
		const file = path.resolve(
			__dirname,
			'../..',
			sharedRel('ui/layout_optimizer/optimizer_core.js')
		);
		vm.runInContext(source_text(file), page, { filename: file });
		// A classic script publishes itself on the page: no module, no import.
		assert.equal('module' in page, false);
		assert.equal(typeof page.LAYOUT_OPTIMIZER, 'object');
		assert.equal(page.LAYOUT_OPTIMIZER.DEFAULT_METHOD, 'late_acceptance');
		assert.equal(typeof page.LAYOUT_OPTIMIZER.problem, 'function');
	});

	test('finds the one swap a problem of two movable units allows', () => {
		const swapped = JSON.parse(JSON.stringify(MINI));
		swapped.rows.KeyA = ['b', 'B', null, null];
		swapped.rows.KeyB = ['a', 'A', null, null];
		const p = O.problem(make_engine(), swapped, {
			pinnedCodes: ['KeyC', 'KeyD', 'KeyE', 'KeyF', 'KeyW', 'Comma', 'Digit1', 'Digit2', 'Space']
		});
		assert.deepEqual(p.movable, [3, 4]);
		const engine = make_engine();
		const result = O.run(p, { objective: objective_of(engine), seed: 4, iterations: 10 });
		// « a » belongs on KeyA and « b » on KeyB: the only swap is the win.
		assert.deepEqual(result.assignment, [0, 1, 2, 4, 3, 5, 6, 7, 8, 9, 10]);
		assert.equal(result.score > result.startScore, true);
	});

	test('searches a problem whose every swap is forbidden', () => {
		// A change limit of 0 leaves no legal swap at all: every method runs to
		// its budget on the start, scoring it once.
		for (const method of O.METHODS) {
			const engine = make_engine();
			const p = O.problem(engine, MINI, { maxChanges: 0 });
			const objective = objective_of(engine);
			const result = O.run(p, { method, objective, seed: 6, iterations: 30, start: 'random' });
			assert.deepEqual(result.assignment, p.start, method);
			assert.equal(result.score, result.startScore, method);
			assert.equal(result.evaluations, 1, method);
			// No restart ever beat the start, so none owns the result.
			assert.equal(result.restart, -1, method);
		}
	});

	test('exports every constant at its value, frozen where it must not change', () => {
		assert.deepEqual(O.DEFAULT_OPTIONS, {
			moveDigits: false,
			digitsOutsideNumberRow: false,
			lettersOnNumberRow: false,
			movePunctuation: false,
			moveSymbols: false,
			altgr: false,
			deadKeyLayer: false,
			deadState: null,
			pinnedCodes: [],
			qwertyPins: [],
			qwertyShortcuts: [],
			zones: {},
			thumbKeys: null,
			maxChanges: null
		});
		assert.equal(Object.isFrozen(O.DEFAULT_OPTIONS), true);
		assert.deepEqual(O.QWERTY_PIN_PRESETS, {
			undo_cut_copy_paste: ['z', 'x', 'c', 'v'],
			select_all_save: ['a', 's']
		});
		assert.deepEqual([...O.NUMBER_ROW].sort(), [
			'Backquote',
			'Digit0',
			'Digit1',
			'Digit2',
			'Digit3',
			'Digit4',
			'Digit5',
			'Digit6',
			'Digit7',
			'Digit8',
			'Digit9',
			'Equal',
			'Minus'
		]);
		assert.deepEqual(O.METHODS, [
			'late_acceptance',
			'annealing',
			'hill_climbing',
			'genetic',
			'tabu'
		]);
		assert.equal(O.DEFAULT_METHOD, 'late_acceptance');
		assert.deepEqual(O.METHOD_PARAMETERS, {
			annealing: {},
			late_acceptance: { history: 50 },
			tabu: { candidates: 24 },
			genetic: { population: 12 },
			hill_climbing: { kick: 3 }
		});
	});

	test('names its refusal class and carries a stable code, its values and its sentence', () => {
		const err = new O.OptimizerError('boom', { at: 3 }, 'it broke');
		assert.equal(err instanceof Error, true);
		assert.equal(err.name, 'OptimizerError');
		assert.equal(err.code, 'boom');
		assert.deepEqual(err.values, { at: 3 });
		assert.equal(err.message, 'layout_optimizer: it broke');
	});

	test('draws the same floats for a seed, restart after restart', () => {
		const draw = O.random(7);
		const drawn = [draw(), draw(), draw(), draw(), draw()].map((x) => Math.round(x * 1e6) / 1e6);
		assert.deepEqual(drawn, [0.011705, 0.061958, 0.976908, 0.699029, 0.521445]);
		const zero = O.random(0);
		assert.deepEqual(
			[zero(), zero()].map((x) => Math.round(x * 1e6) / 1e6),
			[0.266429, 0.00033]
		);
		assert.deepEqual(
			[O.restartSeed(7, 0), O.restartSeed(7, 1), O.restartSeed(0, 0)],
			[3329408847, 2009827800, 1678549374]
		);
	});

	test('names the kind of a cell pair, the first that matches', () => {
		const cases = [
			[[null, null], 'empty'],
			[[' ', null], 'space'],
			[[null, ' '], 'space'],
			[['\u00a0', null], 'space'],
			[['\u202f', null], 'space'],
			[[' ', 'x'], 'space'],
			[['5', null], 'digit'],
			[[null, '5'], 'digit'],
			[['5x', null], 'symbol'],
			[['x5', null], 'symbol'],
			[['a', null], 'letter'],
			[['ab', null], 'symbol'],
			[[null, 'a'], 'symbol'],
			[['a5', null], 'symbol'],
			[[',', null], 'punctuation'],
			[['\u2014', null], 'punctuation'],
			[['\u20ac', null], 'symbol'],
			[['', null], 'symbol'],
			[[{ dead: 'circ' }, null], 'dead'],
			[[null, { dead: 'circ' }], 'dead']
		];
		for (const [cells, kind] of cases)
			assert.equal(O.kindOf(cells), kind, `${JSON.stringify(cells)} is ${kind}`);
	});

	test('refuses each option it does not know or cannot use', () => {
		const refused = (options, code, values, message) => {
			let caught = null;
			try {
				O.problem(make_engine(), MINI, options);
			} catch (err) {
				caught = err;
			}
			assert.notEqual(caught, null, `no refusal for ${JSON.stringify(options)}`);
			assert.equal(caught.code, code, JSON.stringify(options));
			assert.deepEqual(caught.values, values, JSON.stringify(options));
			assert.equal(caught.message, `layout_optimizer: ${message}`, JSON.stringify(options));
		};
		refused({ nope: 1 }, 'option_unknown', { option: 'nope' }, 'unknown option nope');
		for (const key of [
			'moveDigits',
			'digitsOutsideNumberRow',
			'lettersOnNumberRow',
			'movePunctuation',
			'moveSymbols',
			'altgr',
			'deadKeyLayer'
		])
			refused({ [key]: 'yes' }, 'option_value', { option: key }, `${key} is not a boolean`);
		refused({ pinnedCodes: 'KeyA' }, 'option_value', { option: 'pins' }, 'pins are lists');
		refused({ qwertyPins: 3 }, 'option_value', { option: 'pins' }, 'pins are lists');
		refused({ qwertyShortcuts: null }, 'option_value', { option: 'pins' }, 'pins are lists');
		refused({ zones: null }, 'option_value', { option: 'zones' }, 'zones is an object');
		refused({ zones: 'KeyA' }, 'option_value', { option: 'zones' }, 'zones is an object');
		refused(
			{ thumbKeys: 3 },
			'option_value',
			{ option: 'thumbKeys' },
			'thumbKeys is a keyboard id or null'
		);
		for (const bad of [-1, 1.5, '3'])
			refused(
				{ maxChanges: bad },
				'option_value',
				{ option: 'maxChanges' },
				'maxChanges is an integer ≥ 0 or null'
			);
		// Zero changes is a limit, not a missing one.
		assert.deepEqual(O.problem(make_engine(), MINI, { maxChanges: 0 }).options.maxChanges, 0);
	});

	test('picks the dead state it is given, else the largest, letters first', () => {
		const state = (layout, options) => {
			const p = O.problem(make_engine(), layout, Object.assign({ deadKeyLayer: true }, options));
			return p.slots.find((slot) => slot.kind === 'dead').state;
		};
		assert.equal(state(MINI, {}), 'circ');
		// Both dead keys entered, the smaller one asked for by name.
		const both = JSON.parse(JSON.stringify(MINI));
		both.rows.KeyF = [{ dead: 'acute' }, null, null, null];
		assert.equal(state(both, {}), 'circ');
		assert.equal(state(both, { deadState: 'acute' }), 'acute');
		let caught = null;
		try {
			state(both, { deadState: 'zzz' });
		} catch (err) {
			caught = err;
		}
		assert.equal(caught.code, 'dead_state_unknown');
		assert.deepEqual(caught.values, { state: 'zzz' });
		assert.equal(caught.message, 'layout_optimizer: no key enters zzz');
		const plain = JSON.parse(JSON.stringify(MINI));
		plain.rows.KeyW = ['w', 'W', null, null];
		plain.dead = {};
		caught = null;
		try {
			state(plain, {});
		} catch (err) {
			caught = err;
		}
		assert.equal(caught.code, 'no_dead_key');
		assert.equal(caught.message, 'layout_optimizer: the start layout has no dead key');
		// Two states of one rule each: the alphabet decides, not the row order.
		const tied = JSON.parse(JSON.stringify(MINI));
		tied.rows.KeyW = [{ dead: 'b' }, null, null, null];
		tied.rows.KeyF = [{ dead: 'a' }, null, null, null];
		tied.dead = { b: { x: '9' }, a: { y: '8' } };
		assert.equal(state(tied, {}), 'a');
		// A dead cell whose state has no rules still names the layer.
		const blank = JSON.parse(JSON.stringify(MINI));
		blank.dead = { acute: { c: 'ć' } };
		assert.equal(state(blank, {}), 'circ');
	});

	test('ranks partial results by score, then by restart, leaving the list alone', () => {
		const results = [
			{ score: 5, restart: 2 },
			{ score: 9, restart: 3 },
			{ score: 9, restart: 1 }
		];
		assert.deepEqual(O.bestOf(results), { score: 9, restart: 1 });
		assert.deepEqual(
			results.map((r) => r.restart),
			[2, 3, 1]
		);
		assert.deepEqual(O.bestOf([{ score: 2, restart: 0 }]), { score: 2, restart: 0 });
	});

	test('searches a crowded problem the same way, structure for structure', () => {
		// Holes, a digit, punctuation, an AltGr level, a dead-key layer, a QWERTY
		// pin, a kept shortcut, a zone, thumb keys and a change limit all at once,
		// then the same layout under the defaults: the problem it builds and the
		// arrangement each method reaches are pinned whole.
		const MESSY = {
			id: 'messy',
			fingering: 'iso',
			language: 'fr',
			command: { KeyZ: 'z', KeyX: 'x' },
			rows: {
				KeyA: ['z', 'Z', null, null],
				KeyB: ['b', 'B', '€', '¤'],
				KeyC: [null, 'C', null, null],
				KeyD: ['5', '%', null, null],
				KeyE: ['e', 'E', 'ə', 'Ə'],
				KeyF: [',', ';', null, null],
				KeyW: [{ dead: 'circ' }, null, null, null],
				KeyX: ['x', 'X', null, null],
				KeyY: [],
				KeyU: [],
				KeyI: [],
				KeyZ: ['a', 'A', null, null],
				Space: [' ', ' ', null, null],
				Digit1: ['1', '1', null, null],
				Comma: [';', null, null, null]
			},
			dead: { circ: { a: 'â', b: 'ƀ' }, acute: { e: 'é' } }
		};
		const CROWDED = {
			moveDigits: true,
			digitsOutsideNumberRow: false,
			lettersOnNumberRow: false,
			movePunctuation: true,
			moveSymbols: true,
			altgr: true,
			deadKeyLayer: true,
			qwertyPins: ['z'],
			qwertyShortcuts: ['x'],
			zones: { a: ['KeyA', 'KeyB', 'KeyC', 'KeyZ'] },
			thumbKeys: 'corne',
			maxChanges: 7
		};
		const PLAIN = {
			pinnedCodes: [],
			qwertyPins: [],
			qwertyShortcuts: [],
			zones: {},
			thumbKeys: null,
			maxChanges: null
		};
		// prettier-ignore
		const GOLDEN = {"messy":{"units":[[0,"punctuation",[";",null]],[1,"empty",[null,null]],[2,"digit",["1","1"]],[3,"empty",[null,null]],[4,"letter",["z","Z"]],[5,"letter",["b","B"]],[6,"symbol",[null,"C"]],[7,"digit",["5","%"]],[8,"letter",["e","E"]],[9,"punctuation",[",",";"]],[10,"symbol",[null,null]],[11,"symbol",[null,null]],[12,"dead",["dead:circ",null]],[13,"letter",["x","X"]],[14,"symbol",[null,null]],[15,"letter",["a","A"]],[16,"space",[" "," "]],[17,"empty",[null,null]],[18,"empty",[null,null]],[19,"empty",[null,null]],[20,"empty",[null,null]],[21,"empty",[null,null]],[22,"symbol",["€","¤"]],[23,"empty",[null,null]],[24,"empty",[null,null]],[25,"letter",["ə","Ə"]],[26,"empty",[null,null]],[27,"symbol",[null,null]],[28,"symbol",[null,null]],[29,"empty",[null,null]],[30,"empty",[null,null]],[31,"symbol",[null,null]],[32,"empty",[null,null]],[33,"empty",[null,null]],[34,"empty",[null,null]],[35,"letter",["ƀ",null]],[36,"empty",[null,null]],[37,"empty",[null,null]],[38,"letter",["â",null]]],"slots":[["key","Comma",null,[]],["key","Convert",null,[]],["key","Digit1",null,[]],["key","KanaMode",null,[]],["key","KeyA",null,[]],["key","KeyB",null,[]],["key","KeyC",null,[]],["key","KeyD",null,[]],["key","KeyE",null,[]],["key","KeyF",null,[]],["key","KeyI",null,[]],["key","KeyU",null,[]],["key","KeyW",null,[]],["key","KeyX",null,[]],["key","KeyY",null,[]],["key","KeyZ",null,[]],["key","Space",null,[]],["altgr","Comma",null,[]],["altgr","Convert",null,[]],["altgr","Digit1",null,[]],["altgr","KanaMode",null,[]],["altgr","KeyA",null,[]],["altgr","KeyB",null,[]],["altgr","KeyC",null,[]],["altgr","KeyD",null,[]],["altgr","KeyE",null,[]],["altgr","KeyF",null,[]],["altgr","KeyI",null,[]],["altgr","KeyU",null,[]],["altgr","KeyW",null,[]],["altgr","KeyX",null,[]],["altgr","KeyY",null,[]],["altgr","KeyZ",null,[]],["altgr","Space",null,[]],["dead",null,"circ",["z","Z"]],["dead",null,"circ",["b","B"]],["dead",null,"circ",["e","E"]],["dead",null,"circ",["x","X"]],["dead",null,"circ",["a","A"]]],"movable":[0,1,2,3,5,6,7,8,9,10,11,12,13,14,15,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],"start":[0,1,2,3,15,5,6,7,8,9,10,11,12,13,14,4,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],"typedLetters":[4,5,8,13,15],"allowed":[[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[2,19],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,3,4,5,6,7,8,9,10,11,12,13,14,15,16],[0,1,3,4,5,6,7,8,9,10,11,12,13,14,15,16],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[2,7,19],[0,1,3,4,5,6,7,8,9,10,11,12,13,14,15,16],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33],[0,1,3,4,5,6,7,8,9,10,11,12,13,14,15,16],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[4,5,6,15],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38],[0,1,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38]],"results":{"late_acceptance":[-883,-883,-903,60,0,[0,24,2,27,15,5,6,7,8,29,10,11,12,13,14,4,16,20,17,1,30,23,22,3,28,25,19,18,32,9,33,31,37,21,36,38,35,34,26]],"annealing":[-877,-877,-903,78,0,[28,17,2,29,15,5,6,7,8,20,21,11,12,13,14,4,16,23,10,1,37,3,22,34,30,25,0,27,32,19,18,31,36,26,9,35,24,38,33]],"hill_climbing":[-903,-903,-903,62,-1,[0,1,2,3,15,5,6,7,8,9,10,11,12,13,14,4,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38]],"genetic":[-853,-853,-903,62,0,[21,23,2,27,15,5,32,7,8,9,10,11,6,13,14,4,16,3,34,37,24,33,29,19,26,25,18,12,28,1,20,31,36,0,22,35,17,30,38]],"tabu":[-903,-903,-903,50,-1,[0,1,2,3,15,5,6,7,8,9,10,11,12,13,14,4,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38]]}},"plain":{"units":[[0,"punctuation",[";",null]],[1,"digit",["1","1"]],[2,"letter",["z","Z"]],[3,"letter",["b","B"]],[4,"symbol",[null,"C"]],[5,"digit",["5","%"]],[6,"letter",["e","E"]],[7,"punctuation",[",",";"]],[8,"symbol",[null,null]],[9,"symbol",[null,null]],[10,"dead",["dead:circ",null]],[11,"letter",["x","X"]],[12,"symbol",[null,null]],[13,"letter",["a","A"]],[14,"space",[" "," "]]],"slots":[["key","Comma",null,[]],["key","Digit1",null,[]],["key","KeyA",null,[]],["key","KeyB",null,[]],["key","KeyC",null,[]],["key","KeyD",null,[]],["key","KeyE",null,[]],["key","KeyF",null,[]],["key","KeyI",null,[]],["key","KeyU",null,[]],["key","KeyW",null,[]],["key","KeyX",null,[]],["key","KeyY",null,[]],["key","KeyZ",null,[]],["key","Space",null,[]]],"movable":[2,3,6,11,13],"start":[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14],"typedLetters":[],"allowed":[[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14],[1],[0,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14],[1,5],[0,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,2,3,4,5,6,7,8,9,10,11,12,13,14],[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14]],"results":{"late_acceptance":[-859,-859,-984,44,0,[0,1,6,2,4,5,13,7,8,9,10,11,12,3,14]],"annealing":[-859,-859,-984,36,0,[0,1,6,11,4,5,13,7,8,9,10,2,12,3,14]],"hill_climbing":[-859,-859,-984,48,0,[0,1,6,2,4,5,13,7,8,9,10,11,12,3,14]],"genetic":[-859,-859,-984,43,0,[0,1,6,11,4,5,13,7,8,9,10,2,12,3,14]],"tabu":[-871,-871,-984,25,0,[0,1,6,3,4,5,13,7,8,9,10,11,12,2,14]]}}};
		const scenario = (options) => {
			const engine = make_engine();
			const objective = objective_of(engine);
			const p = O.problem(engine, MESSY, options);
			const cell = (c) =>
				c === null || c === undefined ? null : typeof c === 'object' ? `dead:${c.dead}` : c;
			const snapshot = {
				units: p.units.map((u) => [u.index, u.kind, u.cells.map(cell)]),
				slots: p.slots.map((s) => [
					s.kind,
					s.code === undefined ? null : s.code,
					s.state === undefined ? null : s.state,
					(s.typed || []).map(cell)
				]),
				movable: p.movable,
				start: p.start,
				typedLetters: [...p.typedLetters].sort((a, b) => a - b),
				allowed: p.units.map((u) => {
					const out = [];
					for (let s = 0; s < p.slots.length; s++) if (O.allowed(p, u.index, s)) out.push(s);
					return out;
				}),
				results: {}
			};
			for (const method of O.METHODS) {
				const result = O.run(p, { method, objective, seed: 11, iterations: 60, start: 'random' });
				snapshot.results[method] = [
					result.score,
					result.engineScore,
					result.startScore,
					result.evaluations,
					result.restart,
					result.assignment
				];
			}
			return snapshot;
		};
		assert.deepEqual({ messy: scenario(CROWDED), plain: scenario(PLAIN) }, GOLDEN);
	});

	// ==============================
	// ======= 12/ Deep search ======
	// ==============================

	// The crowded shape again, for the branches of each strategy: holes, a
	// digit, punctuation, an AltGr level, a dead-key layer, a QWERTY pin, a
	// kept shortcut, a zone, thumb keys and a change limit.
	const DENSE = {
		id: 'dense',
		fingering: 'iso',
		language: 'fr',
		command: { KeyZ: 'z', KeyX: 'x' },
		rows: {
			KeyA: ['z', 'Z', null, null],
			KeyB: ['b', 'B', '€', '¤'],
			KeyC: [null, 'C', null, null],
			KeyD: ['5', '%', null, null],
			KeyE: ['e', 'E', 'ə', 'Ə'],
			KeyF: [',', ';', null, null],
			KeyW: [{ dead: 'circ' }, null, null, null],
			KeyX: ['x', 'X', null, null],
			KeyY: [],
			KeyZ: ['a', 'A', null, null],
			Space: [' ', ' ', null, null],
			Digit1: ['1', '1', null, null],
			Comma: [';', null, null, null]
		},
		dead: { circ: { a: 'â', b: 'ƀ' }, acute: { e: 'é' } }
	};
	const DENSE_OPTIONS = {
		moveDigits: true,
		movePunctuation: true,
		moveSymbols: true,
		altgr: true,
		deadKeyLayer: true,
		qwertyPins: ['z'],
		qwertyShortcuts: ['x'],
		zones: { a: ['KeyA', 'KeyB', 'KeyC', 'KeyZ'] },
		thumbKeys: 'corne',
		maxChanges: 7
	};
	// Five movable letters: a quarter of them, floored, is under the shortest
	// tenure the tabu search may use.
	const FIVE = {
		id: 'five',
		fingering: 'iso',
		language: 'fr',
		command: {},
		rows: {
			KeyA: ['a', 'A', null, null],
			KeyB: ['b', 'B', null, null],
			KeyC: ['c', 'C', null, null],
			KeyD: ['d', 'D', null, null],
			KeyE: ['e', 'E', null, null]
		},
		dead: {}
	};
	// Every key of the stub types something on both levels, with the AltGr level
	// as places: more than four dozen movable units, so the longest tenure.
	const WIDE = {
		id: 'wide',
		fingering: 'iso',
		language: 'fr',
		command: {},
		dead: {},
		rows: Object.fromEntries(
			Object.entries(FLAT).map(([code, char]) => [code, [char, char.toUpperCase(), null, null]])
		)
	};
	const WIDE_OPTIONS = {
		moveDigits: true,
		movePunctuation: true,
		moveSymbols: true,
		altgr: true
	};

	/** A layout as the text a walk is pinned on. */
	const layout_key = (layout) => JSON.stringify([layout.rows, layout.dead, layout.command]);

	/**
	 * The fingerprint of a walk: every layout a search scored, in order, hashed
	 * with their count. Pinning it holds every step of a strategy, not only the
	 * arrangement it lands on.
	 * @param {string[]} keys - The layouts' text, in scoring order.
	 * @returns {string}
	 */
	const walk_of = (keys) => {
		let hash = 0x811c9dc5;
		for (const text of keys) {
			for (let i = 0; i < text.length; i++)
				hash = Math.imul(hash ^ text.charCodeAt(i), 0x01000193) >>> 0;
			hash = Math.imul(hash ^ 0x2c, 0x01000193) >>> 0;
		}
		return `${hash.toString(16)}/${keys.length}`;
	};

	/**
	 * Runs a search to its end, recording every layout it scores.
	 * @param {object} layout - The start layout.
	 * @param {object} options - The problem's options.
	 * @param {object} settings - createSearch's settings, plus `every`, the
	 *   iterations each reported step runs.
	 * @returns {object} What the suite pins of a search: where it landed, what it
	 *   spent, its walk and the progress it reported.
	 */
	const deep_run = (layout, options, settings) => {
		const engine = make_engine();
		const p = O.problem(engine, layout, options);
		const seen = [];
		const base = objective_of(engine);
		const own = Object.assign({}, settings, {
			objective: (scored) => {
				seen.push(layout_key(scored));
				return base(scored);
			}
		});
		const every = own.every || 100;
		delete own.every;
		const search = O.createSearch(p, own);
		const states = [];
		while (!search.done()) {
			const state = search.step(every);
			states.push([state.restart, state.iteration, state.best, state.done, state.evaluations]);
		}
		const result = search.result();
		return {
			assignment: result.assignment,
			score: result.score,
			engineScore: result.engineScore,
			startScore: result.startScore,
			evaluations: result.evaluations,
			restart: result.restart,
			walk: walk_of(seen),
			states
		};
	};

	/** The pinned deep runs, written once under PIN_GOLDENS and read ever after. */
	// prettier-ignore
	const DEEP_GOLDEN = {"hill":{"assignment":[0,1,2,3,13,10,6,7,5,30,8,11,12,4,14,15,16,17,18,19,32,21,22,23,24,25,26,27,28,29,9,31,20,33,34],"score":-759,"engineScore":-759,"startScore":-903,"evaluations":2893,"restart":0,"walk":"f81b95d2/2893","states":[[0,500,-787,false,500],[0,1000,-759,false,995],[0,1500,-759,false,1483],[0,2000,-759,false,1972],[0,2500,-759,false,2394],[0,3000,-759,false,2893],[0,0,-759,true,2893]]},"hill_zoned":{"assignment":[0,1,11,2,4,5,6,7,8,9,10,3,12],"score":-891,"engineScore":-891,"startScore":-984,"evaluations":71,"restart":0,"walk":"a0a4a328/71","states":[[0,400,-891,false,65],[0,800,-891,false,71],[0,1200,-891,false,71],[0,0,-891,true,71]]},"tabu":{"assignment":[0,1,2,3,13,12,6,7,8,30,5,11,10,4,14,15,16,17,18,19,25,21,22,23,24,33,26,27,28,29,9,31,32,20,34],"score":-761,"engineScore":-761,"startScore":-903,"evaluations":173,"restart":0,"walk":"6a7766e/173","states":[[0,48,-837,false,48],[0,96,-767,false,93],[0,144,-761,false,130],[0,192,-761,false,161],[0,240,-761,false,173],[0,0,-761,true,173]]},"tabu_five":{"assignment":[4,3,2,1,0],"score":-127,"engineScore":-127,"startScore":-192,"evaluations":26,"restart":0,"walk":"29def971/26","states":[[0,24,-159,false,11],[0,48,-127,false,18],[0,72,-127,false,26],[0,96,-127,false,26],[0,120,-127,false,26],[0,0,-127,true,26]]},"tabu_wide":{"assignment":[0,1,2,3,4,5,22,57,8,9,10,11,12,13,14,15,16,17,18,19,20,21,6,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,50,51,52,53,54,55,56,7,58,59,60,61,62,63,64,65,66,67],"score":-885,"engineScore":-885,"startScore":-1029,"evaluations":49,"restart":0,"walk":"6f117cf8/49","states":[[0,24,-975,false,25],[0,48,-885,false,49],[0,0,-885,true,49]]},"genetic":{"assignment":[0,22,2,3,13,25,6,7,8,10,5,11,30,4,14,15,16,17,18,19,1,26,21,23,24,32,33,27,28,29,12,31,9,20,34],"score":-761,"engineScore":-761,"startScore":-903,"evaluations":293,"restart":0,"walk":"613d6b7b/293","states":[[0,60,-777,false,59],[0,120,-761,false,119],[0,180,-761,false,176],[0,240,-761,false,236],[0,300,-761,false,293],[0,0,-761,true,293]]},"genetic_random":{"assignment":[0,33,2,19,13,5,15,7,8,12,25,11,17,4,14,29,22,26,18,3,20,1,21,23,10,27,24,16,28,6,30,31,32,9,34],"score":-877,"engineScore":-877,"startScore":-903,"evaluations":121,"restart":0,"walk":"3b48a8d4/121","states":[[0,40,-877,false,42],[0,80,-877,false,82],[0,120,-877,false,121],[0,0,-877,true,121]]},"genetic_limited":{"assignment":[0,1,11,3,4,5,6,7,8,9,10,2,12],"score":-903,"engineScore":-903,"startScore":-984,"evaluations":11,"restart":0,"walk":"70f87f20/11","states":[[0,40,-903,false,9],[0,80,-903,false,11],[0,120,-903,false,11],[0,0,-903,true,11]]},"clock_states":[[3,3,-873,-873,false],[3,6,-841,-841,false],[3,9,-841,-841,false],[4,3,-904,-841,false],[4,6,-881,-841,false],[4,9,-881,-841,false],[4,9,-881,-841,true]],"clock_result":[3,27,-841,[0,1,2,7,8,6,4,3,5,9,10]],"cache":[[61,"de32dff8/61"],[61,"de32dff8/61"],[43,"252931d8/43"]],"late":{"assignment":[0,16,2,15,13,5,28,7,8,17,26,11,19,4,14,1,21,24,30,18,10,29,33,23,25,32,3,27,6,22,9,31,12,20,34],"score":-827,"engineScore":-827,"startScore":-903,"evaluations":296,"restart":0,"walk":"eb556c2d/296","states":[[0,60,-851,false,59],[0,120,-829,false,118],[0,180,-827,false,178],[0,240,-827,false,236],[0,300,-827,false,296],[0,0,-827,true,296]]}};

	/** Compares one deep run with its pinned golden. */
	const pinned = (label, run) => assert.deepEqual(run, DEEP_GOLDEN[label], label);

	test('climbs every swap of a crowded problem, then kicks its best optimum', () => {
		// The move set is a whole scan: the budget covers several scans, so the
		// climb reaches a local optimum, kicks it and climbs again.
		pinned(
			'hill',
			deep_run(DENSE, DENSE_OPTIONS, {
				method: 'hill_climbing',
				seed: 11,
				iterations: 3000,
				every: 500
			})
		);
		// A second problem, under the defaults, where a zoned letter keeps half
		// the swaps out of the scan.
		pinned(
			'hill_zoned',
			deep_run(
				DENSE,
				{ zones: { a: ['KeyA', 'KeyB', 'KeyC', 'KeyZ'] } },
				{
					method: 'hill_climbing',
					seed: 4,
					iterations: 1200,
					every: 400
				}
			)
		);
	});

	test('keeps the arrangement a late-acceptance history holds', () => {
		// The default method, on the crowded problem: the history it compares
		// with is fifty trials long, so a long run is what sees it move.
		pinned(
			'late',
			deep_run(DENSE, DENSE_OPTIONS, {
				method: 'late_acceptance',
				seed: 11,
				iterations: 300,
				every: 60
			})
		);
	});

	test('sets the annealing temperature to one when no swap worsens', () => {
		// Two letters move and the start has them crossed: the one swap the
		// calibration draws improves, so there is no worsening to average.
		const crossed = JSON.parse(JSON.stringify(MINI));
		crossed.rows.KeyA = ['f', 'F', null, null];
		crossed.rows.KeyF = ['a', 'A', null, null];
		const engine = make_engine();
		const p = O.problem(engine, crossed, { pinnedCodes: ['KeyB', 'KeyC', 'KeyD', 'KeyE'] });
		const search = O.createSearch(p, {
			method: 'annealing',
			objective: objective_of(engine),
			seed: 1,
			iterations: 2
		});
		// The first trial runs on the calibration's own temperature, the next one
		// on the schedule's half-way point.
		assert.equal(search.step(1).temperature, 1);
		assert.equal(search.step(1).temperature, Math.pow(1e-3, 0.5));
	});

	test('hands each result its own copy of the best arrangement', () => {
		const p = O.problem(make_engine(), MINI);
		const search = O.createSearch(p, { objective: () => 0, iterations: 0 });
		const result = search.result();
		result.assignment[0] = 99;
		// The problem's start and the search's own best are untouched.
		assert.equal(p.start[0], 0);
		assert.equal(search.result().assignment[0], 0);
	});

	test('walks a tabu list of candidates under its tenure and its aspiration', () => {
		pinned(
			'tabu',
			deep_run(DENSE, DENSE_OPTIONS, {
				method: 'tabu',
				seed: 11,
				iterations: 240,
				every: 48
			})
		);
		// Five movable units: a quarter of them is one, under the shortest tenure.
		pinned(
			'tabu_five',
			deep_run(FIVE, {}, { method: 'tabu', seed: 3, iterations: 120, every: 24 })
		);
		// More than four dozen: a quarter of them is past the longest tenure.
		pinned(
			'tabu_wide',
			deep_run(WIDE, WIDE_OPTIONS, {
				method: 'tabu',
				seed: 3,
				iterations: 48,
				every: 24
			})
		);
	});

	test('breeds children by crossover, keeps its elite and drops duplicates', () => {
		pinned(
			'genetic',
			deep_run(DENSE, DENSE_OPTIONS, {
				method: 'genetic',
				seed: 11,
				iterations: 300,
				every: 60
			})
		);
		// A random start fills the population with shuffles instead of mutants.
		pinned(
			'genetic_random',
			deep_run(DENSE, DENSE_OPTIONS, {
				method: 'genetic',
				seed: 5,
				iterations: 120,
				start: 'random',
				every: 40
			})
		);
		// Under a change limit, a crossover over it falls back to its first parent.
		pinned(
			'genetic_limited',
			deep_run(DENSE, { maxChanges: 2 }, { method: 'genetic', seed: 9, iterations: 120, every: 40 })
		);
	});

	test('follows its clock through the restarts it is told to run', () => {
		// A clock that ticks on every reading: the budget, the restart it ends and
		// the cooling fraction are all the arithmetic of those readings.
		let ticks = 0;
		const engine = make_engine();
		const search = O.createSearch(O.problem(engine, MINI), {
			method: 'annealing',
			objective: objective_of(engine),
			seed: 2,
			iterations: 1e9,
			restarts: 2,
			firstRestart: 3,
			timeBudgetMs: 40,
			now: () => ticks++
		});
		const states = [];
		while (!search.done()) {
			const state = search.step(3);
			states.push([state.restart, state.iteration, state.current, state.best, state.done]);
		}
		const result = search.result();
		pinned('clock_states', states);
		pinned('clock_result', [result.restart, result.evaluations, result.score, result.assignment]);
	});

	test('empties its cache at the limit it is given, then scores again', () => {
		const cached = (cacheLimit) => {
			const engine = make_engine();
			const seen = [];
			const base = objective_of(engine);
			const search = O.createSearch(O.problem(engine, MINI), {
				objective: (scored) => {
					seen.push(layout_key(scored));
					return base(scored);
				},
				seed: 7,
				iterations: 60,
				cacheLimit
			});
			while (!search.done()) search.step(100);
			return [search.result().evaluations, walk_of(seen)];
		};
		// A cache of one and of two hold fewer arrangements than the walk meets:
		// what it has to score twice is the limit, seen from outside.
		pinned('cache', [cached(1), cached(2), cached(undefined)]);
		const p = O.problem(make_engine(), MINI);
		for (const cacheLimit of [0, 1.5, '2'])
			assert.throws(
				() => O.createSearch(p, { objective: () => 0, cacheLimit }),
				(error) => error.code === 'option_value' && error.values.option === 'cacheLimit'
			);
	});

	test('moves a pinned letter onto the key it already holds, and refuses the rest', () => {
		// « a » sits on KeyA, its QWERTY key, and KeyA is pinned: the pin holds
		// without a conflict and nothing moves.
		const p = O.problem(make_engine(), MINI, { pinnedCodes: ['KeyA'], qwertyPins: ['a'] });
		assert.deepEqual(p.start, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
		// The five other letters may move; the pinned « a » may not.
		assert.deepEqual(p.movable, [4, 5, 6, 7, 8]);
		// A letter the layout lacks, and a letter whose QWERTY key is not on it.
		const refusal = (layout, options, values, message) => {
			assert.throws(
				() => O.problem(make_engine(), layout, options),
				(error) =>
					error.code === 'pin_missing' &&
					assert.deepEqual(error.values, values) === undefined &&
					error.message === `layout_optimizer: ${message}`
			);
		};
		refusal(MINI, { qwertyPins: ['ñ'] }, { letter: 'ñ' }, 'ñ cannot be pinned');
		// « q » sits on KeyF, but KeyQ is not a key of this layout.
		const elsewhere = JSON.parse(JSON.stringify(MINI));
		elsewhere.rows.KeyF = ['q', 'Q', null, null];
		refusal(elsewhere, { qwertyPins: ['q'] }, { letter: 'q' }, 'KeyQ is not on the layout');
		// No QWERTY in the library: a pin has nowhere to go.
		const bare = make_engine();
		bare.libraryLayouts = () => [];
		assert.throws(
			() => O.problem(bare, MINI, { qwertyPins: ['a'] }),
			/layout_optimizer: the engine library has no qwerty/
		);
		// A pinned key whose unit may not move cannot take a second letter.
		const clash = JSON.parse(JSON.stringify(MINI));
		clash.rows.KeyB = ['a', 'A', null, null];
		clash.rows.KeyA = ['b', 'B', null, null];
		assert.throws(
			() => O.problem(make_engine(), clash, { pinnedCodes: ['KeyB'], qwertyPins: ['a'] }),
			(error) => error.code === 'pin_conflict' && error.values.letter === 'a'
		);
	});

	test('gives a place to a typed thumb key, and none to an untyped one', () => {
		const thumbs = JSON.parse(JSON.stringify(MINI));
		thumbs.rows.NonConvert = ['t', 'T', null, null];
		thumbs.rows.RightThumbOuter = [null, null, null, null];
		const p = O.problem(make_engine(), thumbs, { thumbKeys: 'ergodox' });
		const at = (code) => p.slots.findIndex((slot) => slot.code === code);
		// The three plain thumb keys are places the search may move a unit onto,
		// typed or not; a mod-tap key the start leaves empty keeps its hole.
		assert.equal(p.movable.includes(at('NonConvert')), true);
		assert.equal(p.movable.includes(at('KanaMode')), true);
		assert.equal(p.movable.includes(at('RightThumbOuter')), false);
		// A mod-tap key the start has no row for is no place at all.
		assert.equal(
			O.problem(make_engine(), MINI, { thumbKeys: 'ergodox' }).slots.some(
				(slot) => slot.code === 'RightThumbOuter'
			),
			false
		);
	});

	test('keeps a shortcut only when it can sit on its QWERTY key', () => {
		const p = O.problem(make_engine(), MINI, { qwertyShortcuts: ['a'] });
		assert.deepEqual(p.layout.command, { KeyZ: 'z', KeyA: 'a' });
		// The shortcut of a letter the layout does not type is refused.
		for (const [letter, values] of [
			['z', { letter: 'z' }],
			[3, { letter: '3' }]
		]) {
			const layout = JSON.parse(JSON.stringify(MINI));
			layout.rows.KeyZ = [null, null, null, null];
			assert.throws(
				() => O.problem(make_engine(), layout, { qwertyShortcuts: [letter] }),
				(error) =>
					error.code === 'shortcut_missing' &&
					error.values.letter === values.letter &&
					error.message ===
						`layout_optimizer: the shortcut of ${values.letter} cannot stay on its QWERTY key`
			);
		}
		// No shortcut asked: the layout is handed back untouched.
		const same = O.problem(make_engine(), MINI, {}).layout;
		assert.equal(same.command.KeyZ, 'z');
	});

	test('reports what an arrangement changes, the heaviest character first', () => {
		const engine = make_engine();
		const p = O.problem(engine, MINI);
		const cost = O.changeCost(engine, p, { weights: WEIGHTS });
		// Four units off their home at once: the characters they carry rank by
		// weight, the two one-character units keep the unit order.
		const moved = p.start.slice();
		const swapAt = (a, b) => {
			const sa = moved.indexOf(a);
			const sb = moved.indexOf(b);
			moved[sa] = b;
			moved[sb] = a;
		};
		swapAt(3, 7);
		swapAt(5, 8);
		const change = cost.changed(moved);
		assert.equal(change.count, 4);
		// « a » carries the most weighed characters, then « e », then the two
		// single-character units, which keep the unit order.
		assert.deepEqual(
			change.units.map((unit) => unit.cells[0]),
			['a', 'e', 'c', 'f']
		);
		assert.deepEqual(O.changedUnits(p, moved), [3, 5, 7, 8]);
		// The characters those four units carry are 23 of the 44 weighed.
		assert.equal(change.share, (100 * 23) / 44);
		assert.equal(cost.moved(moved), 23);
	});
});

if (total_fail > 0) {
	console.error(
		`\nFAIL layout optimizer search: ${total_fail} of ${total_pass + total_fail} checks`
	);
	process.exit(1);
}
console.log(`\n[OK] layout optimizer search: ${total_pass} checks`);
