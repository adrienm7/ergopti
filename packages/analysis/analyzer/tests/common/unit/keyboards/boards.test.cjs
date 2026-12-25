// packages/analysis/analyzer/tests/common/unit/keyboards/boards.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Keyboard Boards Test
 * DESCRIPTION:
 * The boards keyboard() builds: which keys each has, the finger, hand, row,
 * position, reach and thumb facts of each key, and the lateral and outer keys
 * (layout-analysis.md, « Model »).
 *
 * WHAT IS CHECKED:
 * 1. Fingers: index, order from the pinky and hand of each of the ten fingers.
 * 2. Positions: key centres, the ortholinear stagger removal, wide modifiers
 *    pressed at the end nearest the hand, the split boards' own positions.
 * 3. Rows and reach: rows relative to the finger's home, millimetres from the
 *    home key, the thumb keys' reach from the nearest rest key.
 * 4. Lateral and outer keys, the thumbs' key lists, the modifier keys.
 * 5. Which keys a board keeps: optional, idle and extra keys, and the cache.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: boards');
const { engine: E, data } = loadAnalysis();
const model = data.model;

// ===========================
// ======= 1/ Helpers ========
// ===========================

/** A key's value on a board, by code. */
const at = (board, field, code) => {
	assert.ok(board.index.has(code), `${board.id} has ${code}`);
	return board[field][board.index.get(code)];
};

/** The codes of a board whose flag field is set, in the board's order. */
const flagged = (board, field) => board.codes.filter((_, k) => board[field][k]);

/** Millimetres between two points given in key units. */
const millimetres = (dx, dy) => Math.hypot(dx, dy) * model.key_unit_mm;

/** Compares two lengths in millimetres, whose last bits depend on the order of the sums. */
const near = (actual, expected, what) =>
	assert.ok(Math.abs(actual - expected) < 1e-9, `${what}: ${actual} is not ${expected}`);

/** The sorted copy of a list, to compare sets. */
const sorted = (list) => [...list].sort();

const ROW_STAGGERED = ['iso', 'iso_angle', 'ansi', 'ortho', 'jis', 'abnt'];

// =====================================
// ======= 2/ Fingers and hands ========
// =====================================

// Order runs from the pinky (0) to the index (3); the thumbs come after it.
const FINGERS = [
	['lp', 0, 0],
	['lr', 1, 0],
	['lm', 2, 0],
	['li', 3, 0],
	['lt', 4, 0],
	['rt', 4, 1],
	['ri', 3, 1],
	['rm', 2, 1],
	['rr', 1, 1],
	['rp', 0, 1]
];

check('each finger has its index, its order from the pinky and its hand', () => {
	const keys = ['KeyQ', 'KeyW', 'KeyE', 'KeyR', 'KeyT', 'KeyY', 'KeyU', 'KeyI', 'KeyO', 'KeyP'];
	const board = E.keyboard('iso', {
		fingers: Object.fromEntries(FINGERS.map(([finger], i) => [keys[i], finger]))
	});
	FINGERS.forEach(([finger, order, hand], i) => {
		assert.equal(at(board, 'finger', keys[i]), i, finger);
		assert.equal(at(board, 'order', keys[i]), order, finger);
		assert.equal(at(board, 'hand', keys[i]), hand, finger);
	});
});

// ==============================
// ======= 3/ Positions =========
// ==============================

check('a key is at its centre, on the row of its geometry', () => {
	const board = E.keyboard('iso');
	// KeyA: column 1.75, 1 wide, row 3. KeyQ: column 1.5, row 2. KeyZ: column 2.25, row 4.
	for (const [code, x, row] of [
		['KeyA', 2.25, 3],
		['KeyQ', 2, 2],
		['KeyZ', 2.75, 4]
	]) {
		assert.equal(at(board, 'x', code), x, code);
		assert.equal(at(board, 'y', code), row, code);
		assert.equal(at(board, 'row', code), row, code);
		assert.equal(at(board, 'width', code), 1, code);
	}
});

check('the ortholinear board removes the row stagger', () => {
	const board = E.keyboard('ortho');
	// The model shifts row 3 by -0.25, row 2 by 0 and row 4 by -0.75.
	for (const [code, x] of [
		['KeyA', 2],
		['KeyQ', 2],
		['KeyZ', 2],
		['Digit1', 2]
	])
		assert.equal(at(board, 'x', code), x, code);
});

check('a wide modifier is pressed at its end nearest the hand', () => {
	// Left Shift: column 0, 1.25 wide, its right end; right Shift: column 12.25,
	// its left end; Caps Lock: column 0, 1.75 wide; AltGr (right thumb): column 10.
	const iso = E.keyboard('iso');
	assert.equal(at(iso, 'x', 'ShiftLeft'), 0.75);
	assert.equal(at(iso, 'x', 'ShiftRight'), 12.75);
	assert.equal(at(iso, 'x', 'CapsLock'), 1.25);
	assert.equal(at(iso, 'x', 'AltRight'), 10.5);
	// The stagger removal does not move the pressed end.
	assert.equal(at(E.keyboard('ortho'), 'x', 'ShiftLeft'), 0.75);
	// AltGr given to the left thumb is pressed from the thumb's side too.
	assert.equal(at(E.keyboard('iso', { fingers: { AltRight: 'lt' } }), 'x', 'AltRight'), 10.5);
});

check('a split board gives each key its own centre and height, modifiers included', () => {
	for (const [name, spec] of Object.entries(data.boards)) {
		const board = E.keyboard(name, undefined, true);
		assert.ok(board.codes.length > 30, name);
		board.codes.forEach((code, k) => {
			assert.equal(board.x[k], spec.keys[code].x, `${name} ${code} x`);
			assert.equal(board.y[k], spec.keys[code].y, `${name} ${code} y`);
			assert.equal(board.row[k], spec.keys[code].row, `${name} ${code} row`);
			assert.equal(board.width[k], spec.keys[code].w, `${name} ${code} width`);
		});
	}
});

// ===================================
// ======= 4/ Rows and reach =========
// ===================================

check("a row is counted from the finger's own home key", () => {
	const board = E.keyboard('iso');
	assert.equal(at(board, 'relRow', 'KeyQ'), -1);
	assert.equal(at(board, 'relRow', 'KeyA'), 0);
	assert.equal(at(board, 'relRow', 'KeyZ'), 1);
	const moved = E.keyboard('iso', { home: { lp: 'KeyQ' } });
	assert.equal(at(moved, 'relRow', 'KeyA'), 1);
	assert.equal(at(moved, 'relRow', 'KeyS'), 0);
});

check('the reach is the distance from the home key in millimetres', () => {
	const board = E.keyboard('iso');
	assert.equal(at(board, 'reach', 'KeyA'), 0);
	// KeyA (2.25, 3) to KeyQ (2, 2) and to KeyZ (2.75, 4).
	near(at(board, 'reach', 'KeyQ'), millimetres(0.25, 1), 'Q');
	near(at(board, 'reach', 'KeyZ'), millimetres(0.5, 1), 'Z');
	// AltGr (10.5) is not a thumb key: its thumb's home is the space bar (6.875).
	near(at(board, 'reach', 'AltRight'), millimetres(3.625, 0), 'AltGr');
});

check('a thumb key costs its distance from the nearest rest place of its thumb', () => {
	const board = E.keyboard('corne');
	assert.equal(at(board, 'reach', 'NonConvert'), 0);
	assert.equal(at(board, 'reach', 'Convert'), 0);
	// « KanaMode costs its distance from Convert or AltGr (19.05 mm on the Corne) ».
	near(at(board, 'reach', 'KanaMode'), 19.05, 'KanaMode');
});

check("another thumb's rest key is no rest place", () => {
	const board = E.keyboard('corne', { fingers: { KanaMode: 'lt' } });
	const keys = data.boards.corne.keys;
	const from = (rest) =>
		millimetres(keys.KanaMode.x - keys[rest].x, keys.KanaMode.y - keys[rest].y);
	// The left thumb rests on its home (Space) and NonConvert, not on Convert.
	near(at(board, 'reach', 'KanaMode'), Math.min(from('Space'), from('NonConvert')), 'KanaMode');
});

check('a thumb key that is no thumb_keys member keeps its home-key reach', () => {
	const board = E.keyboard('corne', { home: { rt: 'Space' } });
	const keys = data.boards.corne.keys;
	near(
		at(board, 'reach', 'AltRight'),
		millimetres(keys.AltRight.x - keys.Space.x, keys.AltRight.y - keys.Space.y),
		'AltGr'
	);
});

check('the home keys and their fingers', () => {
	const board = E.keyboard('iso');
	const homeCodes = ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'Space', 'Space'].concat([
		'KeyJ',
		'KeyK',
		'KeyL',
		'Semicolon'
	]);
	assert.deepStrictEqual(
		board.homeOf,
		homeCodes.map((code) => board.index.get(code))
	);
	assert.deepStrictEqual(sorted(flagged(board, 'home')), sorted(new Set(homeCodes)));
});

// ========================================
// ======= 5/ Lateral and outer keys ======
// ========================================

// The documented lateral keys: the index's inner column, the pinky's outer keys
// (« Metrics », lsb), Tab, Enter and the right Control among the pinky's.
const LATERAL = [
	...['Digit5', 'KeyT', 'KeyG', 'KeyB', 'Digit6', 'KeyY', 'KeyH', 'KeyN'],
	...['Backquote', 'IntlBackslash', 'Minus', 'Equal', 'BracketLeft', 'BracketRight'],
	...['Quote', 'Backslash', 'Tab', 'Enter', 'ControlRight', 'IntlYen', 'IntlRo']
];
const OUTER = ['Equal', 'BracketRight', 'Backslash'];

check('the lateral keys of each row-staggered board; a held key is never lateral', () => {
	for (const id of ROW_STAGGERED) {
		const board = E.keyboard(id, undefined, true);
		assert.deepStrictEqual(
			sorted(flagged(board, 'lateral')),
			sorted(LATERAL.filter((code) => board.index.has(code))),
			id
		);
		assert.deepStrictEqual(sorted(flagged(board, 'outer')), sorted(OUTER), id);
	}
});

check('the lateral keys of each split board follow the 0.75 key rule on its columns', () => {
	const held = new Set(Object.values(model.modifier_keys).concat(model.held_keys));
	for (const [name, spec] of Object.entries(data.boards)) {
		const board = E.keyboard(name);
		// The rule of « Fingering profiles »: an index key 0.75 key toward the
		// centre of its home column, a pinky key that far outward.
		const expected = board.codes.filter((code) => {
			const finger = spec.fingers[code];
			if (held.has(code) || !/^[lr][ip]$/.test(finger)) return false;
			const toCentre = finger[0] === 'l' ? 1 : -1;
			const step = (spec.keys[code].x - spec.keys[spec.home_keys[finger]].x) * toCentre;
			return finger[1] === 'i' ? step >= 0.75 : -step >= 0.75;
		});
		assert.deepStrictEqual(flagged(board, 'lateral'), expected, name);
		assert.deepStrictEqual(
			sorted(flagged(board, 'outer')),
			sorted((spec.outer_keys || model.outer_keys).filter((code) => board.index.has(code))),
			name
		);
	}
});

check("a split key's width does not move its column", () => {
	const { engine } = loadAnalysis({
		change(changed) {
			changed.boards.corne.keys.KeyG.w = 3;
		}
	});
	assert.equal(at(engine.keyboard('corne'), 'lateral', 'KeyG'), true);
});

check('a key exactly 0.75 key aside is lateral, one closer is not', () => {
	// Puts KeyG and Quote at a given step from their finger's home column.
	const lateralAt = (step) => {
		const { engine } = loadAnalysis({
			change(changed) {
				const geometry = changed.geometry;
				geometry.KeyG.iso.col = geometry.KeyF.iso.col + step;
				geometry.Quote.iso.col = geometry.Semicolon.iso.col + step;
			}
		});
		const board = engine.keyboard('iso');
		return [at(board, 'lateral', 'KeyG'), at(board, 'lateral', 'Quote')];
	};
	assert.deepStrictEqual(lateralAt(0.75), [true, true]);
	assert.deepStrictEqual(lateralAt(0.5), [false, false]);
});

// ======================================
// ======= 6/ Thumbs and modifiers ======
// ======================================

check('the pair metrics leave out the thumb presses that are no thumb keys', () => {
	const board = E.keyboard('corne');
	assert.ok(board.outOfPairs instanceof Uint8Array);
	assert.deepStrictEqual(sorted(flagged(board, 'outOfPairs')), ['AltRight', 'Space']);
});

check("the left thumb's typing keys and the one it rests on", () => {
	assert.deepStrictEqual(E.keyboard('iso').leftThumbCodes, ['Space']);
	assert.equal(E.keyboard('iso').leftThumbRest, 'Space');
	// The Corne rests the left thumb on NonConvert.
	assert.deepStrictEqual(sorted(E.keyboard('corne').leftThumbCodes), ['NonConvert', 'Space']);
	assert.equal(E.keyboard('corne').leftThumbRest, 'NonConvert');
	// A modifier given to the left thumb is no typing key of it.
	assert.deepStrictEqual(E.keyboard('iso', { fingers: { AltRight: 'lt' } }).leftThumbCodes, [
		'Space'
	]);
	// Without a rest key, the thumb rests on its home key.
	const moved = E.keyboard('iso', { fingers: { KeyB: 'lt' }, home: { lt: 'KeyB' } });
	assert.equal(moved.leftThumbRest, 'KeyB');
});

check('only the ErgoDox types on two left thumb keys together', () => {
	assert.deepStrictEqual(E.keyboard('ergodox').leftThumbTogether, ['NonConvert', 'Space']);
	assert.deepStrictEqual(E.keyboard('corne').leftThumbTogether, []);
	assert.deepStrictEqual(E.keyboard('iso').leftThumbTogether, []);
});

check('Shift is pressed by the other hand, AltGr by the right thumb', () => {
	const board = E.keyboard('iso');
	assert.deepStrictEqual(board.modifiers, {
		shiftForLeft: board.index.get('ShiftRight'),
		shiftForRight: board.index.get('ShiftLeft'),
		altgr: board.index.get('AltRight')
	});
});

// ====================================
// ======= 7/ Keys of a board =========
// ====================================

check('a board keeps the optional keys only when asked', () => {
	const plain = E.keyboard('iso');
	const optional = E.keyboard('iso', undefined, true);
	for (const code of ['Tab', 'Enter', 'ControlRight']) {
		assert.equal(plain.index.has(code), false, code);
		assert.equal(optional.index.has(code), true, code);
	}
	assert.equal(optional.codes.length, plain.codes.length + 3);
	// A fresh request after the other variant still gets its own.
	assert.equal(E.keyboard('ansi', undefined, true).index.has('Tab'), true);
	assert.equal(E.keyboard('ansi').index.has('Tab'), false);
});

check('the codes are indexed in order, and each has its geometry', () => {
	const board = E.keyboard('ansi');
	board.codes.forEach((code, k) => assert.equal(board.index.get(code), k, code));
	// ANSI has no key left of Z.
	assert.equal(board.index.has('IntlBackslash'), false);
	assert.equal(E.keyboard('iso').index.has('IntlBackslash'), true);
});

check('JIS and ABNT add their own keys to the standard fingering', () => {
	const jis = E.keyboard('jis');
	for (const [code, finger] of [
		['IntlYen', 'rp'],
		['IntlRo', 'rp'],
		['NonConvert', 'lt'],
		['Convert', 'rt'],
		['KanaMode', 'rt']
	])
		assert.equal(at(jis, 'finger', code), model.fingers.indexOf(finger), code);
	assert.equal(at(E.keyboard('abnt'), 'finger', 'IntlRo'), model.fingers.indexOf('rp'));
	assert.equal(E.keyboard('iso').index.has('IntlRo'), false);
});

check("a split board's own fingers ignore extra_fingers", () => {
	const { engine } = loadAnalysis({
		change(changed) {
			changed.model.keyboards.corne.extra_fingers = { KeyQ: 'rp' };
		}
	});
	assert.equal(at(engine.keyboard('corne'), 'finger', 'KeyQ'), 0);
});

check("the ErgoDox's idle left thumb keys are no keys of the board", () => {
	const board = E.keyboard('ergodox');
	for (const code of model.idle_thumb_keys) {
		assert.equal(Object.hasOwn(data.boards.ergodox.keys, code), true, code);
		assert.equal(board.index.has(code), false, code);
	}
	assert.equal(board.index.has('RightThumbMiddle'), true);
});

check('the angle-mod fingering moves Z, X and C on the staggered boards', () => {
	const finger = (board, code) => model.fingers[at(board, 'finger', code)];
	const angle = E.keyboard('iso_angle');
	assert.deepStrictEqual(
		['KeyZ', 'KeyX', 'KeyC'].map((code) => finger(angle, code)),
		['lr', 'lm', 'li']
	);
	assert.equal(finger(E.keyboard('iso'), 'KeyZ'), 'lp');
	assert.equal(finger(E.keyboard('iso', { base: 'angle' }), 'KeyZ'), 'lr');
	assert.equal(finger(E.keyboard('iso_angle', { base: 'standard' }), 'KeyZ'), 'lp');
	assert.equal(finger(E.keyboard('corne', { base: 'angle' }), 'KeyZ'), 'lp');
});

check('a profile moves a finger or a home key of a board', () => {
	const board = E.keyboard('corne', { fingers: { KeyT: 'lm' }, home: { lm: 'KeyE' } });
	assert.equal(at(board, 'finger', 'KeyT'), 2);
	assert.equal(board.homeOf[2], board.index.get('KeyE'));
	assert.equal(board.profile.fingers.KeyT, 'lm');
	assert.equal(E.keyboard('corne').profile, null);
	assert.equal(E.keyboard('corne').id, 'corne');
});

check('the same request returns the same board, another profile another one', () => {
	assert.equal(E.keyboard('iso'), E.keyboard('iso'));
	const first = E.keyboard('iso', { fingers: { KeyT: 'lm' } });
	const second = E.keyboard('iso', { fingers: { KeyT: 'lr' } });
	assert.equal(E.keyboard('iso', { fingers: { KeyT: 'lm' } }), first);
	assert.equal(at(first, 'finger', 'KeyT'), 2);
	assert.equal(at(second, 'finger', 'KeyT'), 1);
});
