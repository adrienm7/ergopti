// packages/layout/keyviz/tests/common/unit/mutation_navigation.test.js

/**
 * Moving the one Tab stop: an arrow goes to the nearest key ahead, preferring
 * the keys in line with the current one, and Home and End go to the ends of the
 * row, measured between key centres.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { nearestKey, rowEdge } from '../../../src/common/index.js';

const key = (id, x, y, w = 1, h = 1) => ({ id, x, y, w, h });
const idOf = (found) => found && found.id;

test('each arrow goes to the key ahead of it, never behind or beside', () => {
	const from = key('c', 5, 5);
	const board = [from, key('l', 4, 5), key('r', 6, 5), key('u', 5, 4), key('d', 5, 6)];
	assert.equal(idOf(nearestKey(board, from, 'left')), 'l');
	assert.equal(idOf(nearestKey(board, from, 'right')), 'r');
	assert.equal(idOf(nearestKey(board, from, 'up')), 'u');
	assert.equal(idOf(nearestKey(board, from, 'down')), 'd');
	const alone = [from, key('l', 4, 5)];
	assert.equal(nearestKey(alone, from, 'right'), null, 'nothing that way');
	assert.equal(nearestKey(alone, from, 'up'), null, 'a key on the same row is not above');
	assert.equal(nearestKey(alone, from, 'down'), null);
});

test('a key barely off centre is not ahead, one clearly off centre is', () => {
	const from = key('c', 0, 0);
	assert.equal(nearestKey([from, key('n', 0.005, 3)], from, 'right'), null);
	assert.equal(idOf(nearestKey([from, key('n', 0.5, 3)], from, 'right')), 'n');
	// Exactly the tolerance is still not ahead.
	const origin = key('o', 0, 0, 0, 0);
	assert.equal(nearestKey([origin, key('e', 0.01, 0, 0, 0)], origin, 'right'), null);
});

test('a key in line wins over a closer key off the line, on both axes', () => {
	const from = key('c', 0, 0);
	// 3 ahead in line scores 3; 1 ahead and 1.5 aside scores 4.
	const horizontal = [from, key('aside', 1, 1.5), key('line', 3, 0)];
	assert.equal(idOf(nearestKey(horizontal, from, 'right')), 'line');
	const vertical = [from, key('aside', 1.5, 1), key('line', 0, 3)];
	assert.equal(idOf(nearestKey(vertical, from, 'down')), 'line');
	// The distance ahead still counts: 1 ahead and 0.25 aside beats 3 in line.
	const near = [from, key('line', 3, 0), key('near', 1, 0.25)];
	assert.equal(idOf(nearestKey(near, from, 'right')), 'near');
	// Sideways distance counts on either side of the line.
	const signs = [from, key('above', 1, -2), key('line', 4, 0)];
	assert.equal(idOf(nearestKey(signs, from, 'right')), 'line');
	const left = [key('far', -4, 0), key('low', -1, 2), from];
	assert.equal(idOf(nearestKey(left, from, 'left')), 'far');
	const upward = [from, key('side', -2, -1), key('line', 0, -4)];
	assert.equal(idOf(nearestKey(upward, from, 'up')), 'line');
});

test('of two keys as near, the first of the board is chosen', () => {
	const from = key('c', 0, 0);
	const board = [from, key('first', 1, 1), key('second', 1, -1)];
	assert.equal(idOf(nearestKey(board, from, 'right')), 'first');
});

test('the distance is taken from centre to centre, whatever the sizes', () => {
	const from = key('c', 0, 0, 1, 1);
	// A wide key starting at the left still has its centre to the right.
	const wide = key('wide', -1, 1, 8, 1);
	assert.equal(idOf(nearestKey([from, wide], from, 'right')), 'wide');
	assert.equal(nearestKey([from, wide], from, 'left'), null);
	const tall = key('tall', 1, -1, 1, 8);
	assert.equal(idOf(nearestKey([from, tall], from, 'down')), 'tall');
	assert.equal(nearestKey([from, tall], from, 'up'), null);
});

test('Home and End go to the first and last key of the row', () => {
	const from = key('b', 1, 0);
	const board = [key('other', 9, 1), key('c', 2, 0), from, key('a', 0, 0), key('d', 3, 0)];
	assert.equal(rowEdge(board, from, 'start').id, 'a');
	assert.equal(rowEdge(board, from, 'end').id, 'd');
	const first = board.find((entry) => entry.id === 'a');
	assert.equal(rowEdge(board, first, 'start'), first, 'the edge stays where it is');
	assert.throws(() => rowEdge(board, from, 'middle'), /no row edge middle/);
});

test('a row holds the keys whose centre is within half the current height', () => {
	const from = key('c', 5, 0, 1, 1);
	assert.equal(rowEdge([from, key('half', 0, 0.5)], from, 'start'), from, 'half is another row');
	assert.equal(rowEdge([from, key('near', 0, 0.49)], from, 'start').id, 'near');
	assert.equal(rowEdge([from, key('above', 0, -0.6)], from, 'start'), from);
	// The measure is the centre, not the top edge: a tall key is off the row.
	assert.equal(rowEdge([from, key('tall', 0, 0, 1, 3)], from, 'start'), from);
	// The centre of the current key, not its top, is what the row is measured from.
	const high = key('h', 5, 0, 1, 2);
	assert.equal(rowEdge([high, key('mid', 0, 0.5)], high, 'start').id, 'mid');
});

test('an edge is told by centres, so a wide key is not first by its left side', () => {
	const from = key('c', 2, 0);
	const wide = key('wide', 0, 0, 7, 1);
	assert.equal(rowEdge([from, wide], from, 'start'), from);
	assert.equal(rowEdge([from, wide], from, 'end').id, 'wide');
	const narrow = key('narrow', 2.2, 0, 0.1, 1);
	assert.equal(rowEdge([from, narrow], from, 'end'), from, 'centre 2.25 is left of 2.5');
});

test('of two keys sharing a centre, the current one stays the edge', () => {
	const from = key('c', 0, 0);
	const twin = key('twin', 0, 0);
	assert.equal(rowEdge([from, twin], from, 'start'), from);
	assert.equal(rowEdge([from, twin], from, 'end'), from);
});

test('a narrow key just past the centre of the current one is still ahead', () => {
	// Centres: 0.5 and 1.125, so the narrow key is to the right and not to the left.
	const from = key('c', 0, 0);
	const narrow = key('n', 1, 0, 0.25, 1);
	assert.equal(idOf(nearestKey([from, narrow], from, 'right')), 'n');
	assert.equal(nearestKey([from, narrow], from, 'left'), null);
});
