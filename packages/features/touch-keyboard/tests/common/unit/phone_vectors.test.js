// packages/features/touch-keyboard/tests/common/unit/phone_vectors.test.js

/**
 * ==============================================================================
 * MODULE: Shared Vectors of the Modes and of the Signs over the Letters
 * DESCRIPTION:
 * Checks modes_vectors.json and over_vectors.json, which the Android and iOS
 * suites replay: each case names what the catalogue holds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const modes = require('./modes_vectors.json');
const over = require('./over_vectors.json');
const catalogue = require('../../../catalog/common/modes.json');
const tuning = require('../../../catalog/common/tuning.json').over;

const ids = (list) => new Set(list.map(({ id }) => id));

test('every case of the modes names a mode, a posture or a handle of the catalogue', () => {
	const [known, postures] = [ids(catalogue.modes), ids(catalogue.postures)];
	for (const { name, posture } of modes.postures) assert.ok(postures.has(posture), name);
	for (const { name, posture, mode } of modes.modes)
		assert.ok(postures.has(posture) && known.has(mode), name);
	assert.deepEqual(new Set(modes.modes.map(({ mode }) => mode)), known, 'each mode has a case');
	for (const { name, from, to } of modes.resizes) assert.equal(from.length, to.length, name);
});

test('each place has one sign at most, and a case gives the sign of its place', () => {
	const { digitKeys, digits, signKeys, signs } = tuning;
	assert.equal(digitKeys.length, digits.length);
	assert.equal(signKeys.length, signs.length);
	const keys = [...digitKeys, ...signKeys];
	assert.equal(new Set(keys).size, keys.length);
	assert.equal(new Set([...digits, ...signs]).size, keys.length);
	assert.equal(digits.join(''), '1234567890');
	const at = new Map(keys.map((key, i) => [key, [...digits, ...signs][i]]));
	for (const { code, over: sign } of over.signs)
		if (sign !== null) assert.equal(sign, at.get(code), code);
	for (const { name, x, y } of over.rises) assert.equal(x.length, y.length, name);
});
