// packages/layout/keyviz/tests/common/unit/geometry.test.js

/**
 * Geometries are pure data under a closed schema: every shipped one passes,
 * and the schema catches each kind of mistake (unknown field, overlap,
 * duplicate code, a label smuggled in, a malformed L).
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	GEOMETRIES,
	LAYOUT_CODES,
	geometryBounds,
	geometryProblems,
	getGeometry,
	lPath,
	platformGeometry,
	validateGeometry
} from '../../../src/common/index.js';

const EXPECTED = [
	'iso',
	'ansi',
	'abnt',
	'jis',
	'iso_laptop',
	'ansi_laptop',
	'iso_75',
	'ansi_75',
	'apple_iso',
	'apple_ansi',
	'apple_iso_keypad',
	'apple_ansi_keypad',
	'ergodox',
	'moonlander',
	'typematrix_2030',
	'ortho_4x12',
	'ortho_5x12',
	'split_3x6_3',
	'split_4x6_5',
	'kinesis_advantage',
	'ergo'
];

test('the catalogue ships every expected geometry, each valid', () => {
	assert.deepEqual(Object.keys(GEOMETRIES), EXPECTED);
	for (const geometry of Object.values(GEOMETRIES)) {
		assert.deepEqual(geometryProblems(geometry), [], geometry.id);
		assert.ok(
			Object.isFrozen(geometry) && Object.isFrozen(geometry.keys[0]),
			`${geometry.id} frozen`
		);
	}
	assert.throws(() => getGeometry('nope'), /unknown geometry/);
});

test('every geometry has the letter block and a space bar', () => {
	const letters = [...'QWERTYUIOPASDFGHJKLZXCVBNM'].map((letter) => `Key${letter}`);
	for (const geometry of Object.values(GEOMETRIES)) {
		const codes = new Set(geometry.keys.map((key) => key.code));
		for (const code of letters) assert.ok(codes.has(code), `${geometry.id} lacks ${code}`);
		assert.ok(codes.has('Space'), `${geometry.id} lacks Space`);
		for (const key of geometry.keys)
			if (LAYOUT_CODES.includes(key.code) && key.code !== 'Space')
				assert.ok(key.hand && key.finger, `${geometry.id} ${key.id} has no finger`);
	}
});

test('the board-specific keys sit where their standard puts them', () => {
	const codes = (id) => new Set(getGeometry(id).keys.map((key) => key.code));
	assert.ok(codes('iso').has('IntlBackslash') && !codes('ansi').has('IntlBackslash'));
	assert.ok(codes('abnt').has('IntlRo'));
	for (const code of ['IntlYen', 'IntlRo', 'Convert', 'NonConvert', 'KanaMode'])
		assert.ok(codes('jis').has(code), `jis ${code}`);
	const enter = getGeometry('iso').keys.find((key) => key.code === 'Enter');
	assert.deepEqual(
		[enter.w, enter.h, enter.bottom.x - enter.x, enter.bottom.w],
		[1.5, 2, 0.25, 1.25]
	);
	for (const id of ['iso', 'ansi', 'abnt', 'jis'])
		assert.equal(geometryBounds(getGeometry(id)).width, 15, `${id} is 15 units wide`);
	assert.ok(
		getGeometry('ergodox').keys.some((key) => key.r),
		'ErgoDox thumbs are rotated'
	);
});

test('the schema refuses each kind of mistake', () => {
	const base = { id: 'probe', name: 'Probe', family: 'ortholinear' };
	const key = (extra) => ({ id: 'KeyQ', code: 'KeyQ', x: 0, y: 0, ...extra });
	const problems = (keys, extra = {}) => geometryProblems({ ...base, ...extra, keys }).join('\n');
	assert.match(problems([key({ label: 'a' })]), /unknown field « label »/);
	assert.match(problems([key(), key({ id: 'KeyW', x: 0.5 })]), /overlap/);
	assert.match(problems([key(), key({ id: 'Other', x: 2 })]), /code KeyQ appears twice/);
	assert.match(problems([key(), key({ x: 2, code: 'KeyW' })]), /duplicate id/);
	assert.match(problems([key({ code: 'KeyÉ' })]), /unknown code/);
	assert.match(problems([key({ legend: 'banana' })]), /unknown legend/);
	assert.match(problems([key({ w: 0 })]), /w must be a positive number/);
	assert.match(problems([key({ r: 10 })]), /centre rx, ry/);
	assert.match(problems([key({ hand: 'left' })]), /hand and finger go together/);
	assert.match(problems([key({ h: 2, bottom: { x: -1, w: 1 } })]), /lower row/);
	assert.match(problems([key()], { family: 'round' }), /unknown family/);
	assert.match(problems([key()], { colour: 'red' }), /unknown geometry field/);
	assert.throws(() => validateGeometry({ ...base, keys: [] }), /no keys/);
});

test('the ISO Enter is one closed path with its notch on the left', () => {
	const enter = getGeometry('iso').keys.find((key) => key.code === 'Enter');
	const shape = lPath(enter, { gap: 0.1, radius: 0.1 });
	assert.match(shape.d, /^M .* Z$/);
	assert.equal(shape.notchX, 0.25);
	assert.equal(Number(shape.width.toFixed(4)), 1.4);
	assert.throws(() => lPath({ x: 0, w: 1, h: 1 }, { gap: 0, radius: 0 }), /not a two-row L/);
});

test('each system starts on the keyboard its users have, macOS on Apple’s', () => {
	assert.equal(platformGeometry('macos'), 'apple_iso');
	assert.equal(platformGeometry('macos', 'ansi'), 'apple_ansi');
	for (const platform of ['windows', 'linux']) assert.equal(platformGeometry(platform), 'iso');
	assert.throws(() => platformGeometry('beos'), /no default geometry/);
	assert.throws(() => platformGeometry('macos', 'jis'), /no default geometry/);
});
