// tools/test/mutation/tools/mutation/places.test.js

/**
 * ==============================================================================
 * MODULE: Where the Number of an Equivalent Went
 * DESCRIPTION:
 * An occurrence counts the changes that look alike: these cases say where each
 * number goes when lines are added, removed or edited around them.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import mutants from '../../../../mutation/mutants.cjs';
import places from '../../../../mutation/places.cjs';

const { followPlaces, judgeNumbers, lookKey, marksByLook, packPlaces, unpackPlaces } = places;
const went = (before, after) => Object.fromEntries(followPlaces([...before], [...after]));

/** A text of one refusal per name, and the marks of its « return false ». */
const refusals = (...names) =>
	names.map((name) => `if not ${name} then\n\treturn false\nend`).join('\n\n');
const RETURN = { source: 'return false', original: 'false', replacement: 'true' };
const marksOf = (text) =>
	marksByLook(text, mutants.listMutants(text, 'lua')).get(lookKey(RETURN)) || [];

test('a place added or removed above moves every number after it', () => {
	assert.deepEqual(went('abc', 'abc'), { 1: 1, 2: 2, 3: 3 });
	assert.deepEqual(went('abc', 'xabc'), { 1: 2, 2: 3, 3: 4 });
	assert.deepEqual(went('abc', 'axbc'), { 1: 1, 2: 3, 3: 4 });
	assert.deepEqual(went('abc', 'bc'), { 2: 1, 3: 2 });
	assert.deepEqual(went('abc', ''), {});
	assert.deepEqual(went('', 'abc'), {});
});

test('a place whose surroundings were edited stays between its neighbors', () => {
	assert.deepEqual(went('abc', 'axc'), { 1: 1, 2: 2, 3: 3 });
	assert.deepEqual(went('abcd', 'xycd'), { 1: 1, 2: 2, 3: 3, 4: 4 });
	assert.deepEqual(went('abc', 'abx'), { 1: 1, 2: 2, 3: 3 });
});

test('an edit beside a removal leaves the numbers it hides unknown, and only those', () => {
	assert.deepEqual(went('abcd', 'axd'), { 1: 1, 4: 3 });
	assert.deepEqual(went('abcd', 'axyzd'), { 1: 1, 4: 5 });
});

test('one place removed as another is added still moves what stands between them', () => {
	assert.deepEqual(went('abcd', 'bcdx'), { 2: 1, 3: 2, 4: 3 });
});

test('twins keep their order, and the longest common order is the one followed', () => {
	assert.deepEqual(went('aab', 'aaab'), { 1: 1, 2: 2, 3: 4 });
	assert.deepEqual(went('abcde', 'cdeab'), { 3: 1, 4: 2, 5: 3 });
	assert.deepEqual(went('cab', 'abc'), { 2: 1, 3: 2 });
});

test('a number is kept, moved with where it went, or new', () => {
	const known = { named: [2, 3], marks: [...'abc'] };
	const judge = (numbers, after, recorded = known) => judgeNumbers(recorded, numbers, [...after]);
	assert.deepEqual(judge([2, 3], 'abc'), { state: 'kept', moves: [] });
	assert.deepEqual(judge([3], 'abc'), { state: 'kept', moves: [] }, 'an entry was taken out');
	assert.deepEqual(judge([1, 2, 3], 'abc'), { state: 'new', moves: [] });
	assert.deepEqual(judge([1], 'abc', undefined), { state: 'new', moves: [] });
	const moves = [
		[2, 1],
		[3, 2]
	];
	assert.deepEqual(judge([2, 3], 'bc'), { state: 'moved', moves });
	assert.deepEqual(judge([1, 2], 'bc'), { state: 'kept', moves: [] }, 'the numbers were corrected');
	assert.deepEqual(judge([2], 'ac', { named: [2], marks: [...'abc'] }), {
		state: 'moved',
		moves: [[2, undefined]]
	});
});

test('what surrounds a change tells it from those that look alike', () => {
	const before = marksOf(refusals('ready', 'open', 'known'));
	assert.equal(new Set(before).size, 3);
	const shorter = marksOf(refusals('open', 'known'));
	// The first line of a text has nothing above: its mark changed with the removal.
	assert.deepEqual(followPlaces(before, shorter), new Map([[3, 2]]));
	const spaced = refusals('ready', 'open', 'known').replaceAll('\n', '\n\n').replaceAll('\t', '  ');
	assert.deepEqual(marksOf(spaced), before, 'blank lines and indentation say nothing');
	const [first, ...others] = marksOf(`-- a note\n${refusals('ready', 'open', 'known')}`);
	assert.notEqual(first, before[0], 'two lines above are read');
	assert.deepEqual(others, before.slice(1), 'and no further');
});

test('a record holds the numbers and every mark', () => {
	const marks = marksOf(refusals('ready', 'open'));
	const line = packPlaces({ named: [1, 2], marks });
	assert.equal(line, `1,2 ${marks[0]}${marks[1]}`);
	assert.deepEqual(unpackPlaces(line), { named: [1, 2], marks });
	assert.deepEqual(unpackPlaces(packPlaces({ named: [4], marks: [] })), { named: [4], marks: [] });
});
