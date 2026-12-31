// packages/features/touch-keyboard/tests/common/unit/phone_layout.test.js

/**
 * ==============================================================================
 * MODULE: A Layout As The Phone Keyboards Read It, Test
 * DESCRIPTION:
 * Holds phone_layout.js to the shape Layout.java and Layout.swift read: four
 * texts for each key, dead keys marked by one sign, wherever they stand.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const vm = require('node:vm');

const FILE = path.join(__dirname, '..', '..', '..', 'src', 'common', 'engine', 'phone_layout.js');
const phoneLayout = vm.runInThisContext(
	`(function () {${fs.readFileSync(FILE, 'utf8')}\nreturn PHONE_LAYOUT; })`
)();
const D = '\u0001';

test('a key keeps its four levels, each as a text or as nothing', () => {
	const { rows } = phoneLayout.from({
		name: 'One',
		rows: {
			KeyQ: ['a', 'A', null, { dead: 'acute' }],
			KeyW: ['z', 'Z', undefined, {}],
			// A layout with levels of its own has more than the phone holds.
			KeyE: ['e', 'E', '€', null, 'fifth', 'sixth']
		}
	});
	assert.deepEqual(rows, {
		KeyQ: ['a', 'A', null, `${D}acute`],
		KeyW: ['z', 'Z', null, null],
		KeyE: ['e', 'E', '€', null]
	});
});

test('the keys the phone draws itself are left out', () => {
	const { rows } = phoneLayout.from({
		name: 'One',
		rows: { Enter: ['\n', null, null, null], Tab: ['\t', null, null, null], Space: [' ', ' '] }
	});
	assert.deepEqual(rows, { Space: [' ', ' '] });
});

test('a dead key marks what it leads to and what is typed after it', () => {
	const { dead } = phoneLayout.from({
		name: 'One',
		rows: {},
		dead: {
			acute: { e: 'é', ' ': '´', 'dead:acute': '´', 'dead:grave': { dead: 'both' }, x: null },
			both: {}
		}
	});
	assert.deepEqual(dead, {
		acute: { e: 'é', ' ': '´', [`${D}acute`]: '´', [`${D}grave`]: `${D}both` },
		both: {}
	});
});

test('a layout without a language or a dead key says so with nothing', () => {
	assert.deepEqual(phoneLayout.from({ name: 'One', rows: {} }), {
		name: 'One',
		language: '',
		rows: {},
		dead: {}
	});
	assert.equal(phoneLayout.from({ name: 'One', language: 'fr', rows: {} }).language, 'fr');
	assert.equal(phoneLayout.DEAD, D);
});
