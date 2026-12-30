// tools/test/mutation/tools/test_runners/in_memory_rank.test.js

/**
 * ==============================================================================
 * MODULE: Which Case The In-Memory Measure Asks First
 * DESCRIPTION:
 * The words a case shares with the line, the kills near it and its time decide the
 * order: a bad one makes a measure of hours out of one of minutes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { Ranking } = require('../../../../mutation/in-memory/rank.cjs');

/** A ranking over some cases, all as slow unless told. */
function ranking(source, cases) {
	return new Ranking(
		source,
		new Map(
			Object.entries(cases).map(([id, { ms = 100, ...more }]) => [
				id,
				{ name: id, text: `test('${id}', () => {});`, ms, ...more }
			])
		)
	);
}
const lines = (count, words = {}) =>
	Array.from({ length: count }, (_, at) => words[at + 1] ?? 'x').join('\n');

test('the case that speaks of the line is asked first', () => {
	const cases = {
		a: { text: "test('a', () => openWindow());" },
		b: { text: "test('b', () => { closeButton(); });" },
		c: { text: "test('c', () => { anything(); });" }
	};
	const source = lines(40, { 5: 'const closeButton = 1;', 40: 'openWindow()' });
	assert.equal(ranking(source, cases).order(5, ['a', 'b', 'c'])[0], 'b');
	assert.equal(
		ranking(source, cases).order(28, ['c', 'b', 'a'])[0],
		'a',
		'twelve lines around count'
	);
	assert.deepEqual(
		ranking(source, cases).order(27, ['c', 'b', 'a']),
		['c', 'b', 'a'],
		'the thirteenth does not'
	);
	assert.equal(ranking(source, cases).order(17, ['c', 'a', 'b'])[0], 'b');
	assert.deepEqual(ranking(source, cases).order(18, ['c', 'a', 'b']), ['c', 'a', 'b']);
});

test('a word every case holds says nothing, and a long case is not favored for its words', () => {
	const shared = {
		a: { text: "test('a', () => { save(); });" },
		b: { text: "test('b', () => { save(); });" }
	};
	assert.deepEqual(ranking('save', shared).order(1, ['b', 'a']), ['b', 'a']);
	const long = {
		a: { text: "test('a', () => { save(one, two, three, four, five); });" },
		b: { text: "test('b', () => { save(); });" },
		c: {}
	};
	assert.equal(ranking('save', long).order(1, ['a', 'b', 'c'])[0], 'b');
});

test('the words of a case are those of its own part of the file', () => {
	const text =
		"const page = 1;\ntest('it\\'s open', () => { opening(); });\ntest('closed', () => { closing(); });\n";
	const cases = { "it's open": { text }, closed: { text } };
	assert.equal(ranking('closing', cases).order(1, ["it's open", 'closed'])[0], 'closed');
	assert.equal(ranking('opening', cases).order(1, ['closed', "it's open"])[0], "it's open");
	const unnamed = { one: { name: 'not there', text: 'rareWord()' }, two: {} };
	assert.equal(
		ranking('rare', unnamed).order(1, ['two', 'one'])[0],
		'one',
		'a case that is not found is its whole file'
	);
});

test('a case that killed near the line is asked first, the nearest before', () => {
	const cases = { a: {}, b: {}, c: {} };
	const world = ranking(lines(200), cases);
	world.record(100, 'c');
	world.record(110, 'b');
	assert.deepEqual(world.order(101, ['a', 'b', 'c']), ['c', 'b', 'a']);
	assert.deepEqual(world.order(109, ['a', 'c', 'b']), ['b', 'c', 'a']);
	assert.deepEqual(
		world.order(41, ['a', 'b', 'c']),
		['c', 'a', 'b'],
		'sixty lines away is not near'
	);
	assert.deepEqual(world.order(39, ['a', 'b', 'c']), ['a', 'b', 'c']);
	const far = ranking(lines(200), cases);
	far.record(100, 'c');
	assert.deepEqual(far.order(40, ['a', 'c']), ['a', 'c'], 'sixty lines away exactly');
	assert.deepEqual(far.order(41, ['a', 'c']), ['c', 'a']);
	world.record(95, 'b');
	world.record(96, 'b');
	world.record(97, 'b');
	assert.equal(world.order(98, ['a', 'c', 'b'])[0], 'b', 'each kill counts');
});

test('a slow case waits, a quick one no less than its start', () => {
	const cases = { slow: { ms: 9000 }, quick: { ms: 1 }, middling: { ms: 400 } };
	assert.deepEqual(ranking('x', cases).order(1, ['slow', 'middling', 'quick']), [
		'middling',
		'quick',
		'slow'
	]);
	const start = { start: { ms: 401 }, quick: { ms: 1 } };
	assert.deepEqual(ranking('x', start).order(1, ['start', 'quick']), ['quick', 'start']);
});

test('a kill near the line is worth a longer wait, up to a point', () => {
	// A kill 24 lines away weighs three times nothing known: 0.06 against 0.02.
	const first = (ms) => {
		const world = ranking(lines(200), { slow: { ms }, quick: {} });
		world.record(124, 'slow');
		return world.order(100, ['quick', 'slow'])[0];
	};
	assert.equal(first(1600), 'slow', 'four times slower costs 2.3 times more');
	assert.equal(first(4032), 'quick', 'ten times slower costs four times more');
});

test('two kills weigh as much as one twice as near', () => {
	const world = ranking(lines(200), { one: {}, two: {} });
	world.record(101, 'one');
	world.record(103, 'two');
	world.record(97, 'two');
	assert.deepEqual(world.order(100, ['one', 'two']), ['one', 'two']);
	assert.deepEqual(world.order(100, ['two', 'one']), ['two', 'one']);
});

test('a rare word weighs more than a common one, and no word weighs nothing', () => {
	const of = (words) => ({ text: `test('x', () => { ${words}; });`, name: 'x' });
	const common = { rare: of('rare'), one: of('common'), two: of('common') };
	assert.deepEqual(ranking('common rare', common).order(1, ['one', 'two', 'rare']), [
		'rare',
		'one',
		'two'
	]);
	assert.deepEqual(ranking('common\nrare', common).order(1, ['one', 'rare']), ['rare', 'one']);
	const many = 'alpha beta gamma delta epsilon zeta theta kappa';
	const long = { other: of('zzz'), long: of(`${many} wanted`), last: of('yyy') };
	assert.deepEqual(ranking('wanted', long).order(1, ['other', 'last', 'long']), [
		'long',
		'other',
		'last'
	]);
	const world = ranking(lines(60, { 1: 'wanted' }), long);
	world.record(25, 'other');
	assert.equal(world.order(1, ['long', 'other'])[0], 'other', 'a kill weighs more than words');
});

test('the name of a case stands in its first three lines', () => {
	const text =
		"test('one', () => {\n\ta;\n\tb;\n\t// two\n\topening();\n});\ntest('two', () => { closing(); });\n";
	const cases = { one: { text }, two: { text }, three: {} };
	assert.equal(ranking('closing', cases).order(1, ['one', 'three', 'two'])[0], 'two');
});
