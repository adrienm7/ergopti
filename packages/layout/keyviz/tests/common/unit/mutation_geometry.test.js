// packages/layout/keyviz/tests/common/unit/mutation_geometry.test.js

/**
 * The geometry schema, drawing helpers, row builders and catalogue, each held
 * at its boundaries: what is refused and with which message, where two keys
 * start to overlap, the box of a turned key and the exact outline of an L.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	FINGERS,
	FUNCTION_CODES,
	GEOMETRIES,
	HANDS,
	geometryBounds,
	geometryProblems,
	getGeometry,
	hasFunctionRow,
	lPath,
	platformGeometry,
	validateGeometry
} from '../../../src/common/index.js';
import { withFigures } from '../../../src/common/geometry.js';
import {
	charted,
	columns,
	freezeGeometry,
	rotated,
	row
} from '../../../src/common/geometries/build.js';
import { BASE, key, check, one, pair, OVERLAP, near, L_KEY } from './mutation_geometry_helpers.js';

// =====================================
// =====================================
// ======= 1/ The closed schema ========
// =====================================
// =====================================

test('the vocabularies of codes, hands and fingers are the published ones', () => {
	assert.deepEqual(HANDS, ['left', 'right']);
	assert.deepEqual(FINGERS, ['pinky', 'ring', 'middle', 'index', 'thumb']);
	assert.ok([HANDS, FINGERS, FUNCTION_CODES].every(Object.isFrozen));
	const named = [
		'Escape Tab CapsLock ShiftLeft ShiftRight ControlLeft ControlRight AltLeft AltRight',
		'MetaLeft MetaRight ContextMenu Fn Enter Backspace Delete Insert Home End PageUp',
		'PageDown PrintScreen ArrowLeft ArrowRight ArrowUp ArrowDown Convert NonConvert',
		'KanaMode Lang1 Lang2 F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 F12'
	]
		.join(' ')
		.split(' ');
	assert.deepEqual(FUNCTION_CODES, named);
	for (const code of [...named, 'KeyA', 'IntlYen', 'Space'])
		assert.deepEqual(one({ code }), [], code);
});

test('something that is no object is refused as such', () => {
	for (const value of [null, undefined, 0, '', 'iso', 3, true])
		assert.deepEqual(geometryProblems(value), ['geometry is not an object'], String(value));
});

test('a geometry names itself with a lower-case id, a name and a known family', () => {
	const only = (extra) => check([key()], extra);
	const badId = ['geometry id must match ^[a-z][a-z0-9_]*$'];
	for (const id of ['A', '1a', '_a', 'a-b', 'aB', 'a b', '', ['probe'], 7, undefined])
		assert.deepEqual(only({ id }), badId, String(id));
	for (const id of ['a', 'iso_75', 'x9_y']) assert.deepEqual(only({ id }), [], id);
	for (const name of ['', 4, undefined, ['Probe']])
		assert.deepEqual(only({ name }), ['geometry has no name'], String(name));
	for (const family of ['row_staggered', 'ortholinear', 'columnar', 'split_columnar'])
		assert.deepEqual(only({ family }), [], family);
	assert.deepEqual(only({ family: '' }), ['unknown family «  »']);
	assert.deepEqual(only({ family: 'round' }), ['unknown family « round »']);
	assert.deepEqual(only({ colour: 'red' }), ['unknown geometry field « colour »']);
});

test('a geometry without a list of keys keeps the problems already found', () => {
	for (const keys of [undefined, [], 'keys', { length: 1 }])
		assert.deepEqual(geometryProblems({ ...BASE, name: '', keys }), [
			'geometry has no name',
			'geometry has no keys'
		]);
});

test('each key has its own id and code', () => {
	const pattern = 'id must match ^[A-Za-z][A-Za-z0-9_]*$';
	for (const id of ['1a', '_a', 'a-b', 'a b', '', ['Q'], 5, undefined])
		assert.deepEqual(one({ id }), [`key ${id}: ${pattern}`], String(id));
	for (const id of ['a', 'R_B0', 'Key9']) assert.deepEqual(one({ id }), [], id);
	assert.deepEqual(one({ label: 'a' }), ['key A: unknown field « label »']);
	assert.deepEqual(check([key(), key({ x: 2 })]), ['key A: duplicate id']);
	assert.deepEqual(one({ code: 'KeyÉ' }), ['key A: unknown code « KeyÉ »']);
	assert.deepEqual(check([key({ code: 'KeyQ' }), key({ id: 'B', x: 2, code: 'KeyQ' })]), [
		'key B: code KeyQ appears twice'
	]);
	// Keys without a code do not count as sharing one.
	assert.deepEqual(check([key(), key({ id: 'B', x: 2 })]), []);
	assert.deepEqual(one({ legend: 'banana' }), ['key A: unknown legend « banana »']);
	assert.deepEqual(one({ legend: 'shift' }), []);
});

test('positions are finite numbers and sizes positive ones', () => {
	const position = ['key A: x and y must be numbers'];
	for (const value of [NaN, Infinity, '0', undefined, null]) {
		assert.deepEqual(one({ x: value }), position, `x ${value}`);
		assert.deepEqual(one({ y: value }), position, `y ${value}`);
	}
	for (const value of [0, -1, NaN, Infinity, '2', null]) {
		assert.deepEqual(one({ w: value }), ['key A: w must be a positive number'], `w ${value}`);
		assert.deepEqual(one({ h: value }), ['key A: h must be a positive number'], `h ${value}`);
	}
	assert.deepEqual(one({ w: 0.5, h: 0.5, x: -3, y: -1.25 }), []);
});

test('a key whose position is no number is left out of the overlap search', () => {
	assert.deepEqual(check([key(), key({ id: 'B', x: '0' })]), ['key B: x and y must be numbers']);
	assert.deepEqual(check([key(), key({ id: 'B', y: '0' })]), ['key B: x and y must be numbers']);
});

test('an L key spans two rows, its lower part narrower and under its right side', () => {
	const L = (bottom, extra = {}) => one({ x: 1, w: 1.5, h: 2, bottom, ...extra });
	const needs = ['key A: bottom needs x and a positive w'];
	const under = ['key A: the lower row must sit under the upper one, notched on the left'];
	assert.deepEqual(L({ x: 1.25, w: 1.25 }), []);
	for (const bottom of [null, { w: 1 }, { x: '2', w: 0.5 }, { x: 1.25 }, { x: 1.25, w: 0 }])
		assert.deepEqual(L(bottom), needs, JSON.stringify(bottom));
	assert.deepEqual(L({ x: 1.25, w: -1 }), needs);
	assert.deepEqual(L({ x: 1.25, w: '1' }), needs);
	assert.deepEqual(L({ x: 1, w: 1 }), under, 'no notch');
	assert.deepEqual(L({ x: 0.5, w: 1 }), under, 'sticks out on the left');
	assert.deepEqual(L({ x: 1.25, w: 1.3 }), under, 'sticks out on the right');
	// A rounding error of a tenth of the tolerance is not sticking out.
	assert.deepEqual(L({ x: 1.25, w: 1.25 + 1e-7 }), []);
	// The tolerance itself is still accepted.
	assert.deepEqual(one({ h: 2, bottom: { x: 0.5, w: 1 + 1e-6 - 0.5 } }), []);
	assert.deepEqual(L({ x: 1.25, w: 1, y: 2 }), ['key A: bottom holds only x and w']);
	for (const h of [1, 0.5, undefined])
		assert.ok(
			L({ x: 1.25, w: 1.25 }, { h }).includes('key A: an L key spans more than one row'),
			`h ${h}`
		);
	// Without w the key is one unit wide.
	const narrow = (w) => one({ h: 2, bottom: { x: 0.25, w } });
	assert.deepEqual(narrow(0.75), []);
	assert.deepEqual(narrow(0.8), under);
});

test('a turned key names its angle and both coordinates of its centre', () => {
	const centre = ['key A: a rotated key needs its centre rx, ry'];
	assert.deepEqual(one({ r: 10, rx: 0, ry: 0 }), []);
	assert.deepEqual(one({ r: '10', rx: 0, ry: 0 }), ['key A: r must be a number of degrees']);
	assert.deepEqual(one({ r: 10 }), centre);
	assert.deepEqual(one({ r: 10, rx: 1 }), centre);
	assert.deepEqual(one({ r: 10, ry: 1 }), centre);
	assert.deepEqual(one({ r: 0 }), centre);
	for (const extra of [{ rx: 1 }, { ry: 1 }, { rx: 1, ry: 1 }])
		assert.deepEqual(one(extra), ['key A: rx and ry belong to a rotated key']);
});

test('a hand and a finger are known ones and come together', () => {
	const together = 'key A: hand and finger go together';
	assert.deepEqual(one({ hand: 'left', finger: 'thumb' }), []);
	assert.deepEqual(one({ hand: 'both', finger: 'thumb' }), ['key A: unknown hand « both »']);
	assert.deepEqual(one({ hand: 'left', finger: 'toe' }), ['key A: unknown finger « toe »']);
	assert.deepEqual(one({ hand: 'left' }), [together]);
	assert.deepEqual(one({ finger: 'ring' }), [together]);
});

test('two keys overlap when they share more than an edge, whichever comes first', () => {
	const offsets = [
		{ x: 0.5 },
		{ x: -0.5 },
		{ y: 0.5 },
		{ y: -0.5 },
		{ x: 1 - 1e-5 },
		{ y: 1 - 1e-5 }
	];
	for (const offset of offsets) assert.deepEqual(pair({}, offset), OVERLAP, JSON.stringify(offset));
	for (const offset of [{ x: 1 }, { x: -1 }, { y: 1 }, { y: -1 }, { x: 1, y: 1 }])
		assert.deepEqual(pair({}, offset), [], JSON.stringify(offset));
	// Within the rounding tolerance an edge is still only touched.
	for (const offset of [{ x: 1 - 1e-7 }, { x: -1 + 1e-7 }, { y: 1 - 1e-7 }, { y: -1 + 1e-7 }])
		assert.deepEqual(pair({}, offset), [], JSON.stringify(offset));
});

test('a sliver as thin as the tolerance overlaps nothing, on either side of the pair', () => {
	const sliver = 1e-6;
	assert.deepEqual(pair({ w: sliver }, {}), []);
	assert.deepEqual(pair({}, { w: sliver }), []);
	assert.deepEqual(pair({ h: sliver }, {}), []);
	assert.deepEqual(pair({}, { h: sliver }), []);
});

test('every pair of flat keys is compared, and each clash is reported once', () => {
	assert.deepEqual(check([key(), key({ id: 'B', x: 2 }), key({ id: 'C', x: 2.5 })]), [
		'keys B and C overlap'
	]);
	// A key across both parts of an L is one clash.
	assert.deepEqual(pair({ h: 2, w: 1.5, bottom: { x: 0.25, w: 1.25 } }, { x: 1, h: 2 }), OVERLAP);
});

test('the notch of an L is free space and its lower part is not', () => {
	const L = { h: 3, w: 1.5, bottom: { x: 0.5, w: 1 } };
	assert.deepEqual(pair(L, { y: 1, w: 0.5, h: 2 }), []);
	assert.deepEqual(pair(L, { w: 0.25 }), OVERLAP, 'the upper part spans the whole width');
	assert.deepEqual(pair(L, { y: 1, w: 0.75 }), OVERLAP);
	assert.deepEqual(pair(L, { x: 0.5, y: 2.5 }), OVERLAP, 'the lower part reaches the third row');
	assert.deepEqual(pair(L, { x: 0.5, y: 3 }), [], 'and stops there');
	assert.deepEqual(pair(L, { x: 1.5, y: 1 }), []);
	assert.deepEqual(pair(L, { y: -1, w: 1.5 }), []);
});

test('turned keys are exempt from the overlap check, a zero angle is not', () => {
	const turned = { r: 10, rx: 0, ry: 0 };
	assert.deepEqual(pair({}, turned), []);
	assert.deepEqual(pair(turned, turned), []);
	assert.deepEqual(pair({}, { r: 0, rx: 0, ry: 0 }), OVERLAP);
});

test('validating returns the geometry, or lists every problem', () => {
	const good = { ...BASE, keys: [key()] };
	assert.equal(validateGeometry(good), good);
	assert.throws(() => validateGeometry({ ...good, name: '', family: 'x' }), {
		message: 'keyviz: invalid geometry probe: geometry has no name; unknown family « x »'
	});
	assert.throws(() => validateGeometry(null), {
		message: 'keyviz: invalid geometry null: geometry is not an object'
	});
});

test('the bounds hold every corner, negative positions and sizes of one unit included', () => {
	near(geometryBounds({ keys: [{ x: -5, y: -7 }] }), {
		minX: -5,
		minY: -7,
		width: 1,
		height: 1
	});
	near(
		geometryBounds({
			keys: [
				{ x: -9, y: -8, w: 2, h: 3 },
				{ x: -4, y: -3, w: 0.5, h: 0.25 }
			]
		}),
		{ minX: -9, minY: -8, width: 5.5, height: 5.25 }
	);
});

test('the bounds of a turned key follow its corners about its centre, clockwise', () => {
	// A quarter turn about (1, 1) takes the 2 × 1 box at (2, 3) to x -2..-1, y 2..4.
	near(geometryBounds({ keys: [{ x: 2, y: 3, w: 2, r: 90, rx: 1, ry: 1 }] }), {
		minX: -2,
		minY: 2,
		width: 1,
		height: 2
	});
	const half = Math.SQRT1_2;
	near(geometryBounds({ keys: [{ x: 3, y: 5, r: 45, rx: 3, ry: 5 }] }), {
		minX: 3 - half,
		minY: 5,
		width: 2 * half,
		height: 2 * half
	});
});

test('the outline of an L is one path, each corner rounded at the radius', () => {
	const shape = lPath(L_KEY, { gap: 0.1, radius: 0.05 });
	near(shape, { width: 1.4, height: 1.9, notchX: 0.25, notchY: 0.9 });
	assert.equal(
		shape.d,
		'M 0.05 0 H 1.35 A 0.05 0.05 0 0 1 1.4 0.05 V 1.85 A 0.05 0.05 0 0 1 1.35 1.9 ' +
			'H 0.3 A 0.05 0.05 0 0 1 0.25 1.85 V 0.95 A 0.05 0.05 0 0 0 0.2 0.9 ' +
			'H 0.05 A 0.05 0.05 0 0 1 0 0.85 V 0.05 A 0.05 0.05 0 0 1 0.05 0 Z'
	);
});

test('the radius never exceeds half the notch, in width or in height', () => {
	const narrow = lPath(L_KEY, { gap: 0, radius: 1 });
	assert.ok(narrow.d.startsWith('M 0.125 0 H 1.375 '), narrow.d);
	const low = lPath({ x: 0, w: 4, h: 2, bottom: { x: 3, w: 1 } }, { gap: 0.6, radius: 1 });
	assert.ok(low.d.startsWith('M 0.2 0 H 3.2 '), low.d);
});

test('path numbers are rounded to four decimals', () => {
	const shape = lPath(L_KEY, { gap: 0, radius: 0.123456 });
	assert.ok(shape.d.startsWith('M 0.1235 0 H 1.3765 '), shape.d);
});

test('an L without width is one unit wide, its lower part allowed flush right', () => {
	const flush = { x: 0, h: 2, bottom: { x: 0.5, w: 0.5 } };
	near(lPath(flush, { gap: 0, radius: 0 }), { width: 1, height: 2, notchY: 1 });
	// The tolerance itself is still under the upper row.
	lPath({ ...flush, bottom: { x: 0.5, w: 0.5 + 1e-9 } }, { gap: 0, radius: 0 });
});

test('only a two-row L with sensible drawing sizes has an outline', () => {
	const drawing = { gap: 0, radius: 0 };
	const notL = { message: 'keyviz: the key is not a two-row L' };
	assert.throws(() => lPath({ x: 0, w: 1, h: 2 }, drawing), notL);
	assert.throws(() => lPath({ ...L_KEY, h: 1 }, drawing), notL);
	assert.throws(() => lPath({ ...L_KEY, h: undefined }, drawing), notL);
	const units = { message: 'keyviz: gap and radius are key units' };
	for (const bad of [-0.1, NaN, undefined]) {
		assert.throws(() => lPath(L_KEY, { gap: bad, radius: 0 }), units, `gap ${bad}`);
		assert.throws(() => lPath(L_KEY, { gap: 0, radius: bad }), units, `radius ${bad}`);
	}
	const under = { message: 'keyviz: the lower row does not sit under the upper one' };
	for (const bottom of [
		{ x: 10, w: 1 },
		{ x: 9.75, w: 1 },
		{ x: 10.25, w: 1.5 }
	])
		assert.throws(() => lPath({ ...L_KEY, bottom }, drawing), under, JSON.stringify(bottom));
});

test('keys less than a unit high are figures, and the page’s own marks win', () => {
	const geometry = {
		keys: [{ id: 'up', h: 0.5 }, { id: 'down', h: 0.99 }, { id: 'full', h: 1 }, { id: 'bare' }]
	};
	assert.deepEqual(withFigures(geometry), { up: { figure: true }, down: { figure: true } });
	assert.deepEqual(withFigures(geometry, { up: { dim: true }, full: { dim: true } }), {
		up: { dim: true },
		down: { figure: true },
		full: { dim: true }
	});
});

// =====================================
// =====================================
// ======= 2/ Row builders =============
// =====================================
// =====================================

test('the touch-typing chart gives each code its hand and finger', () => {
	const chart = {
		'left pinky':
			'Escape Backquote Digit1 Tab KeyQ CapsLock KeyA ShiftLeft IntlBackslash KeyZ ControlLeft MetaLeft Fn',
		'left ring': 'Digit2 KeyW KeyS KeyX',
		'left middle': 'Digit3 KeyE KeyD KeyC',
		'left index': 'Digit4 Digit5 KeyR KeyT KeyF KeyG KeyV KeyB',
		'left thumb': 'AltLeft NonConvert Lang2 Space',
		'right index': 'Digit6 Digit7 KeyY KeyU KeyH KeyJ KeyN KeyM',
		'right middle': 'Digit8 KeyI KeyK Comma',
		'right ring': 'Digit9 KeyO KeyL Period',
		'right pinky':
			'Digit0 Minus Equal IntlYen Backspace KeyP BracketLeft BracketRight Backslash Semicolon Quote Enter Slash IntlRo ShiftRight ControlRight ContextMenu MetaRight',
		'right thumb': 'AltRight Convert KanaMode Lang1'
	};
	for (const [owner, codes] of Object.entries(chart))
		for (const code of codes.split(' ')) {
			const out = charted({ code });
			assert.equal(`${out.hand} ${out.finger}`, owner, code);
			assert.equal(out.id, code);
		}
});

test('a charted key keeps its own id and hand, an uncharted one gets none', () => {
	assert.deepEqual(charted({ id: 'mine', code: 'KeyQ' }), {
		id: 'mine',
		code: 'KeyQ',
		hand: 'left',
		finger: 'pinky'
	});
	assert.deepEqual(charted({ code: 'KeyQ', hand: 'right', finger: 'thumb' }), {
		id: 'KeyQ',
		code: 'KeyQ',
		hand: 'right',
		finger: 'thumb'
	});
	assert.deepEqual(charted({ code: 'ArrowUp' }), { id: 'ArrowUp', code: 'ArrowUp' });
	assert.deepEqual(charted({ id: 'blank' }), { id: 'blank' });
});

test('a row lays keys side by side, with their gaps, without adding rounding noise', () => {
	const keys = row(2, 0.1, [{ id: 'a', w: 0.2 }, { id: 'b', gap: 0.4 }, { id: 'c' }, 'KeyQ']);
	assert.deepEqual(
		keys.map((entry) => [entry.id, entry.x, entry.y]),
		[
			['a', 0.1, 2],
			['b', 0.7, 2],
			['c', 1.7, 2],
			['KeyQ', 2.7, 2]
		]
	);
	assert.ok(!('gap' in keys[1]), 'the gap is spent, not kept');
});

test('columns place each row of each column, with offsets, widths and fingers', () => {
	const keys = columns({
		hand: 'left',
		x0: 3,
		y0: 10,
		columns: [
			{ w: 1.5, finger: 'pinky', keys: ['KeyQ', null, { id: 'own', w: 2, dx: 0.5 }] },
			{ dy: 0.25, finger: 'ring', keys: [{ code: 'KeyW', finger: 'index' }] },
			{ finger: 'middle', keys: [{ id: 'z' }] }
		]
	});
	const hand = 'left';
	assert.deepEqual(keys, [
		{ id: 'KeyQ', code: 'KeyQ', x: 3, y: 10, hand, finger: 'pinky', w: 1.5 },
		{ id: 'own', w: 2, x: 3.5, y: 12, hand, finger: 'pinky' },
		{ id: 'KeyW', code: 'KeyW', finger: 'index', x: 4.5, y: 10.25, hand },
		{ id: 'z', x: 5.5, y: 10, hand, finger: 'middle' }
	]);
	assert.ok(!('w' in keys[2]));
});

test('turning keys gives each the angle and centre, leaving the originals', () => {
	const flat = [{ id: 'a' }];
	assert.deepEqual(rotated(flat, 15, 2, 3), [{ id: 'a', r: 15, rx: 2, ry: 3 }]);
	assert.deepEqual(flat, [{ id: 'a' }]);
});

test('freezing a geometry freezes its keys and their L parts', () => {
	const geometry = { keys: [{ id: 'a', bottom: { x: 1, w: 1 } }, { id: 'b' }] };
	assert.equal(freezeGeometry(geometry), geometry);
	const [first, second] = geometry.keys;
	for (const part of [geometry, geometry.keys, first, first.bottom, second])
		assert.ok(Object.isFrozen(part));
});

// =================================
// =================================
// ======= 3/ Catalogue ============
// =================================
// =================================

test('the catalogue and everything in it is read-only', () => {
	assert.ok(Object.isFrozen(GEOMETRIES));
	for (const geometry of Object.values(GEOMETRIES))
		for (const entry of geometry.keys) {
			assert.ok(Object.isFrozen(entry), `${geometry.id} ${entry.id}`);
			if (entry.bottom) assert.ok(Object.isFrozen(entry.bottom), `${geometry.id} L`);
		}
});

test('each system’s default is its Enter form’s board, and nothing else is guessed', () => {
	for (const platform of ['windows', 'linux']) {
		assert.equal(platformGeometry(platform), 'iso');
		assert.equal(platformGeometry(platform, 'iso'), 'iso');
		assert.equal(platformGeometry(platform, 'ansi'), 'ansi');
	}
	assert.throws(() => platformGeometry('toString'), {
		message: 'keyviz: no default geometry for « toString », « iso »'
	});
	assert.throws(() => platformGeometry('linux', 'jis'), {
		message: 'keyviz: no default geometry for « linux », « jis »'
	});
});

test('the PC staggered and Apple boards have a function row, the ergonomic ones none', () => {
	const withRow = [
		'iso ansi abnt jis iso_laptop ansi_laptop iso_75 ansi_75',
		'apple_iso apple_ansi apple_iso_keypad apple_ansi_keypad'
	]
		.join(' ')
		.split(' ');
	assert.deepEqual(Object.keys(GEOMETRIES).filter(hasFunctionRow), withRow);
	assert.equal(hasFunctionRow('toString'), false);
	for (const id of ['ergodox', 'ergo']) {
		assert.equal(getGeometry(id, { functionRow: false }), GEOMETRIES[id]);
		assert.throws(() => getGeometry(id, { functionRow: true }), {
			message: `keyviz: the geometry ${id} has no function row`
		});
	}
	for (const id of ['nope', 'toString'])
		assert.throws(() => getGeometry(id), { message: `keyviz: unknown geometry « ${id} »` });
});
