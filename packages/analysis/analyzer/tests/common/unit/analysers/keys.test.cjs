// packages/analysis/analyzer/tests/common/unit/analysers/keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Which Key And Finger KLA's Family Types With
 * DESCRIPTION:
 * A one-character text is one press from the home key and one return, so the
 * distance KLA gives is twice the straight line between two of its key
 * centres: each check names the key and the finger's home by hand.
 *
 * WHAT IS CHECKED:
 * 1. KLA's board, angle fingering and the custom finger model.
 * 2. Which key types a character: first key, lowest level, Enter and Tab,
 *    typographic fallbacks, modifiers no finger can reach.
 * 3. KLAnext's own fingering of some layouts.
 * 4. The analysers that read the whole text get its line breaks back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: keys');
const { engine, scores } = loadAnalysis();

// ================================
// ======= 1/ One press ===========
// ================================

const CM_PER_PX = 1.9 / 50;
const OVERHEAD_PX = 0.8 / CM_PER_PX;

/** A layout of the given cells, padded to four levels. */
function layoutOf(cells, extra = {}) {
	const rows = {};
	for (const [code, row] of Object.entries(cells))
		rows[code] = [0, 1, 2, 3].map((i) => (row[i] === undefined ? null : row[i]));
	return { id: 'keys', rows, ...extra };
}

/** KLA's result for a text. */
const kla = (layout, text, options) =>
	scores.score('kla', layout, engine.ngramsFromText(text), options);

/** The pixels KLA's fingers move for a text of one character. */
function moved(layout, char, options) {
	const result = kla(layout, char, options);
	return (result.parts.distance_cm_per_press * result.presses) / CM_PER_PX;
}

function near(actual, expected, what) {
	assert.ok(Math.abs(actual - expected) < 1e-4, `${what}: ${actual} is not ${expected}`);
}

/** There and back between two key centres. */
const roundTrip = (dx, dy) => 2 * Math.hypot(dx, dy);

check('ansi takes the standard board, the others the european one', () => {
	// Backslash from Semicolon (564.5, 125.5): at (714.5, 75.5) on the standard
	// board, at (664.5, 125.5) on the european one.
	const layout = layoutOf({ Backslash: ['\\'] });
	near(moved(layout, '\\', { keyboard: 'ansi' }), roundTrip(150, 50), 'ansi');
	near(moved(layout, '\\', { keyboard: 'iso' }), roundTrip(100, 0), 'iso');
});

check('the angle mod of a layout or of the board moves the bottom left hand', () => {
	const cells = { KeyZ: ['z'] };
	// KeyZ (135.5, 175.5) from the pinky's KeyA (114.5, 125.5), then from the
	// ring's KeyS (164.5, 125.5).
	near(moved(layoutOf(cells), 'z'), roundTrip(21, 50), 'standard');
	near(moved(layoutOf(cells), 'z', { keyboard: 'iso_angle' }), roundTrip(29, 50), 'angle board');
	const angle = layoutOf(cells, { fingering: 'angle' });
	near(moved(angle, 'z'), roundTrip(29, 50), 'angle layout');
	// The standard board's KeyZ is at (141.5, 175.5).
	near(moved(angle, 'z', { keyboard: 'ansi' }), roundTrip(23, 50), 'angle on ansi');
});

check('custom mode takes the model finger and home key, official mode neither', () => {
	const layout = layoutOf({ KeyQ: ['q'], KeyG: ['g'] });
	const profile = { fingers: { KeyQ: 'li' }, home: { li: 'KeyG' } };
	// Official: the pinky from KeyA; custom: the index from KeyG (314.5, 125.5).
	near(moved(layout, 'q', { profile }), roundTrip(13, 50), 'official');
	const custom = { profile, fingering: 'custom' };
	near(moved(layout, 'q', custom), roundTrip(213, 50), 'custom');
	near(moved(layout, 'g', custom), 0, 'custom home');
});

check('custom mode keeps KLA fingering for a key the model has not', () => {
	// Backspace (700.5 or 701.5, 25.5) is no key of the engine's board: the
	// right pinky from Semicolon.
	const layout = layoutOf({ Backspace: ['x'] });
	const options = { fingering: 'custom' };
	near(moved(layout, 'x', options), roundTrip(137, 100), 'backspace');
});

check('custom mode keeps KLA home for a home key KLA has not', () => {
	// The Japanese board's Ro key is not on KLA's keyboard.
	const layout = layoutOf({ Semicolon: [';'] });
	const profile = { home: { rp: 'IntlRo' } };
	near(moved(layout, ';', { keyboard: 'jis', profile, fingering: 'custom' }), 0, 'ro');
});

check('custom mode takes the angle board of an angle layout', () => {
	const layout = layoutOf({ KeyZ: ['z'] }, { fingering: 'angle' });
	near(moved(layout, 'z', { fingering: 'custom' }), roundTrip(29, 50), 'angle');
});

// ===================================
// ======= 2/ Which key types ========
// ===================================

check('a character on two keys takes the first of KLA matrix order', () => {
	// Backquote (25.5, 25.5) comes before KeyA, whatever the layout says.
	const layout = layoutOf({ KeyA: ['a'], Backquote: ['a'] });
	near(moved(layout, 'a'), roundTrip(89, 100), 'first key');
});

check('a key types its lowest level first', () => {
	const layout = layoutOf({ KeyA: ['a', 'a'] });
	assert.equal(kla(layout, 'a').presses, 1);
});

check('AltGr levels are typed, with AltGr and with Shift', () => {
	const layout = layoutOf({ KeyE: ['e', 'E', '€', '¢'] });
	assert.equal(kla(layout, '€').presses, 2);
	assert.equal(kla(layout, '¢').presses, 3);
});

check('cells that are no single character type nothing', () => {
	const layout = layoutOf({ KeyA: ['ab', { dead: 'x' }, null, 'é'] });
	assert.equal(kla(layout, 'é').presses, 3);
	assert.equal(kla(layout, 'ab').presses, 0);
});

check('a text of a character no key types costs nothing', () => {
	const result = kla(layoutOf({ KeyA: ['a'] }), 'zzz');
	assert.equal(result.presses, 0);
	assert.equal(result.parts.distance_cm_per_press, 0);
});

check('a cell of two code points is no character for cmini either', () => {
	// « İ » lowers to « i » and a combining dot: a cell holding both is not one key.
	const layout = layoutOf({ KeyF: ['i̇'], KeyJ: ['j'], KeyA: ['a'] });
	const table = { chars: {}, bigrams: {}, trigrams: { İja: 1 } };
	assert.equal(scores.score('cmini', layout, table).parts.unknown, 100);
});

check('Enter and Tab are KLA keys unless the layout types them elsewhere', () => {
	const bare = layoutOf({ KeyA: ['a'] });
	// Enter (721, 100.5) from Semicolon, Tab (38.5, 75.5) from KeyA.
	near(moved(bare, '\n'), roundTrip(156.5, 25), 'Enter');
	near(moved(bare, '\t'), roundTrip(76, 50), 'Tab');
	// KeyH and KeyG are one key from the index homes.
	const own = layoutOf({ KeyH: ['\n'], KeyG: ['\t'] });
	near(moved(own, '\n'), roundTrip(50, 0), 'own Enter');
	near(moved(own, '\t'), roundTrip(50, 0), 'own Tab');
});

check('typographic characters fall back to their plain key', () => {
	const plain = layoutOf({ Quote: ["'", '"'], Minus: ['-'] });
	for (const [fancy, presses] of [
		['’', 1],
		['“', 2],
		['”', 2],
		['–', 1]
	])
		assert.equal(kla(plain, fancy).presses, presses, fancy);
	const own = layoutOf({ Quote: ["'"], KeyA: ['’'] });
	near(moved(own, '’'), 0, 'own key');
	assert.equal(kla(layoutOf({ KeyA: ['a'] }), '’').presses, 0);
});

check('a modifier under the key own finger leaves the character untyped', () => {
	// The model gives the right Shift to the left pinky, which holds KeyA.
	const layout = layoutOf({ KeyA: ['a', 'A'], KeyJ: ['j', 'J'], AltRight: [null, null, 'x'] });
	const options = { profile: { fingers: { ShiftRight: 'lp' } }, fingering: 'custom' };
	assert.equal(kla(layout, 'A', options).presses, 0);
	assert.equal(kla(layout, 'J', options).presses, 2);
	assert.equal(kla(layout, 'A').presses, 2);
	// AltGr is the right thumb's own key.
	assert.equal(kla(layout, 'x').presses, 0);
});

check('a finger KLA model does not name is refused', () => {
	const { engine: e, scores: s } = loadAnalysis({
		change: (d) => {
			d.analysers.kla.model.fingering.KeyQ = 'zz';
		}
	});
	assert.throws(
		() => s.score('kla', layoutOf({ KeyQ: ['q'] }), e.ngramsFromText('q')),
		/^Error: analyser_scores: unknown finger zz$/
	);
});

// ===============================
// ======= 3/ KLAnext ============
// ===============================

/** KLAnext's distance for one press that moves no finger, by weight. */
const still = (weight) => 0.44 * weight * OVERHEAD_PX;

function klanextDistance(id, code, char, options) {
	const layout = { ...layoutOf({ [code]: [char] }), id };
	return scores.score('klanext', layout, engine.ngramsFromText(char), options).parts.distance;
}

check('KLAnext types Space with the thumb its own layout file names', () => {
	// The left hand weighs 1.1: the thumb is 1.1 on the left and 1 on the right.
	near(klanextDistance('keys', 'Space', ' '), still(1.1), 'other layout');
	near(klanextDistance('qwerty', 'Space', ' '), still(1), 'qwerty');
	const profile = { fingers: { Space: 'lt' } };
	near(
		klanextDistance('qwerty', 'Space', ' ', { profile, fingering: 'custom' }),
		still(1.1),
		'custom'
	);
});

check('KLAnext fingers Dvorak number row its way', () => {
	// Digit6 (325.5, 25.5): the left index from KeyF (264.5, 125.5) on Dvorak,
	// the right index from KeyJ (414.5, 125.5) elsewhere; weight 1.85.
	const press = (dx, hand) => 0.44 * 1.85 * hand * (2 * Math.hypot(dx, 100) + OVERHEAD_PX);
	near(klanextDistance('dvorak', 'Digit6', '6'), press(61, 1.1), 'dvorak');
	near(klanextDistance('keys', 'Digit6', '6'), press(89, 1), 'other');
});

// =========================================
// ======= 4/ Line breaks put back =========
// =========================================

/** The counts of a text read whole, its line breaks among the characters. */
function wholeCounts(text) {
	const counts = [{}, {}, {}];
	const c = Array.from(text);
	for (let i = 0; i < c.length; i++)
		for (let size = 1; size <= 3 && i + size <= c.length; size++) {
			const gram = c.slice(i, i + size).join('');
			counts[size - 1][gram] = (counts[size - 1][gram] || 0) + 1;
		}
	return { chars: counts[0], bigrams: counts[1], trigrams: counts[2] };
}

const QWERTY = engine.libraryLayouts().find((layout) => layout.id === 'qwerty');

for (const id of ['oxeylyzer', 'dariogoetz'])
	check(`${id} reads a text's line breaks back into its n-grams`, () => {
		// « e » and « d » share a finger, across and beside line breaks and tabs.
		const text = 'The\ndee\ned\tde A Mat\n\nfee\nDEd';
		const tables = engine.ngramsFromText(text);
		const result = scores.score(id, QWERTY, tables);
		const whole = scores.score(id, QWERTY, wholeCounts(text));
		for (const [part, value] of Object.entries(whole.parts)) near(result.parts[part], value, part);
		const cut = { chars: tables.chars, bigrams: tables.bigrams, trigrams: tables.trigrams };
		const without = scores.score(id, QWERTY, cut).parts;
		assert.ok(
			Object.entries(result.parts).some(([part, value]) => Math.abs(value - without[part]) > 0.01),
			'the breaks weigh nothing'
		);
	});

// =================================
// ======= 5/ Data and input =======
// =================================

check('the analysers come in their documented order', () => {
	assert.deepStrictEqual(
		scores.analysers().map((a) => a.id),
		[
			...['kla', 'kla_stevep', 'klanext', 'a200', 'carpalx', 'keygen', 'genkey'],
			...['oxeylyzer', 'dariogoetz', 'cyanophage', 'keycraft', 'cmini', 'ergol']
		]
	);
});

check('a page without the engine is told to load it', () => {
	const { scores: s } = loadAnalysis({ globals: { LAYOUT_ANALYSIS: undefined } });
	assert.throws(
		() => s.score('kla', layoutOf({}), { chars: {}, bigrams: {} }),
		/^Error: analyser_scores: load analysis_engine\.js first$/
	);
});

check('a page without the data is told to load it', () => {
	const message = /^Error: analyser_scores: load _generated\/analysis_data\.js first$/;
	const absent = loadAnalysis({ globals: { LAYOUT_ANALYSIS_DATA: undefined } });
	assert.throws(() => absent.scores.analysers(), message);
	const bare = loadAnalysis({
		change: (d) => {
			delete d.analysers;
		}
	});
	assert.throws(() => bare.scores.analysers(), message);
});

check('an analyser without an entry is unknown', () => {
	const { scores: s } = loadAnalysis({
		change: (d) => {
			delete d.analysers.kla;
		}
	});
	assert.throws(() => s.analysers(), /^Error: analyser_scores: unknown analyser kla$/);
});
