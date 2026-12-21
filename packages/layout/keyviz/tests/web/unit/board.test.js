// packages/layout/keyviz/tests/web/unit/board.test.js

/**
 * The browser side's DOM-free rules, through the public entry: arrow keys
 * move to the nearest key in their direction, Home and End to the row's
 * first and last key, and export file names are file-safe.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
	buildViewModel,
	fileStem,
	getGeometry,
	nearestKey,
	parseKeylayout,
	rowEdge
} from '../../../src/web/index.js';

const AZERTY = parseKeylayout(
	fs.readFileSync(
		new URL('../../common/unit/fixtures/azerty_mini.keylayout', import.meta.url),
		'utf8'
	),
	{ convention: 'iso' }
);
const ISO = getGeometry('iso');
const keyOf = (view, id) => view.keys.find((key) => key.id === id);

test('arrows move to the nearest key in their direction', () => {
	const view = buildViewModel(AZERTY, ISO);
	const from = keyOf(view, 'KeyD');
	assert.equal(nearestKey(view.keys, from, 'right').id, 'KeyF');
	assert.equal(nearestKey(view.keys, from, 'left').id, 'KeyS');
	assert.equal(nearestKey(view.keys, from, 'up').id, 'KeyE');
	assert.equal(nearestKey(view.keys, from, 'down').id, 'KeyX', 'a tie goes to the first key');
});

test('Home and End move to the first and the last key of the row', () => {
	const view = buildViewModel(AZERTY, ISO);
	const from = keyOf(view, 'KeyD');
	assert.equal(rowEdge(view.keys, from, 'start').id, 'CapsLock');
	assert.equal(rowEdge(view.keys, from, 'end').id, 'Backslash');
	const last = rowEdge(view.keys, from, 'end');
	assert.equal(rowEdge(view.keys, last, 'end'), last, 'the edge stays where it is');
	assert.throws(() => rowEdge(view.keys, from, 'middle'), /no row edge middle/);
});

test('export names are file-safe', () => {
	assert.equal(fileStem('Ergopti v2.2 +'), 'ergopti-v2-2');
	assert.equal(fileStem('Bépo'), 'bepo');
});
