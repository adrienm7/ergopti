// tools/test/mutation/tools/mutation-verdicts/kill-order.test.js

/**
 * ==============================================================================
 * MODULE: Which Test Meets a Mutant First
 * DESCRIPTION:
 * The latest killers of a source, then the tests written for it, then the
 * quickest; the order never drops a test.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import killOrder from '../../../../mutation/kill-order.cjs';

const { KillOrder, nearness } = killOrder;

test('a test named after the source is far nearer than one in its folders', () => {
	assert.equal(nearness('a/b/c/plural.lua', 'x/y/unrelated.lua'), 0);
	assert.equal(nearness('a/b/c/plural.lua', 'x/c/unrelated.lua'), 1);
	assert.equal(nearness('a/b/c/plural.lua', 'a/b/c/unrelated.lua'), 3);
	assert.equal(nearness('a/b/c/plural.lua', 'x/y/test_plural.lua'), 100);
	assert.equal(nearness('a/b/c/plural.lua', 'a/b/test_plural_forms.lua'), 102);
});

test('the name is compared without folders, extension or case', () => {
	assert.equal(nearness('a/Plural.lua', 'x/TEST_PLURAL.py'), 100);
	assert.equal(nearness('a/plural.lua', 'plural/x.lua'), 0, 'a folder name is no file name');
});

const described = (times) => (file) => ({ file, ms: times[file] });
const sorted = (order, source, files, times) => order.sort(source, files, described(times));

test('near tests run first, then the quickest, and no test is dropped', () => {
	const times = { 'x/slow.lua': 9, 'x/quick.lua': 1, 'x/test_a.lua': 50, 'pkg/other.lua': 30 };
	const files = Object.keys(times);
	const before = [...files];
	assert.deepEqual(sorted(new KillOrder(), 'pkg/a.lua', files, times), [
		'x/test_a.lua',
		'pkg/other.lua',
		'x/quick.lua',
		'x/slow.lua'
	]);
	assert.deepEqual(files, before);
});

test('the latest killers lead, the latest of all first, one place each', () => {
	const order = new KillOrder();
	const times = { one: 1, two: 2, three: 3, four: 4 };
	const files = Object.keys(times);
	order.record('s', 'four');
	order.record('s', 'three');
	order.record('s', 'four');
	assert.deepEqual(sorted(order, 's', files, times), ['four', 'three', 'one', 'two']);
	order.record('other', 'two');
	assert.deepEqual(sorted(order, 's', files, times), ['four', 'three', 'one', 'two']);
});

test('eight killers are remembered for a source, the ninth forgets the first', () => {
	const order = new KillOrder();
	const names = Array.from({ length: 9 }, (_, index) => `k${index}`);
	const times = Object.fromEntries(names.map((name, index) => [name, index]));
	for (const name of names.slice(0, 8)) order.record('s', name);
	const reversed = [...names.slice(0, 8)].reverse();
	assert.deepEqual(sorted(order, 's', names.slice(0, 8), times), reversed);
	order.record('s', 'k8');
	assert.deepEqual(sorted(order, 's', names, times), ['k8', ...reversed.slice(0, 7), 'k0']);
});

test('the tests given are returned whatever they are described as', () => {
	const tests = [{ name: 'b' }, { name: 'a' }];
	const order = new KillOrder();
	const out = order.sort('s', tests, ({ name }) => ({ file: name, ms: name === 'a' ? 1 : 2 }));
	assert.deepEqual(out, [tests[1], tests[0]]);
});

test('the ninth killer back counts no more than a test that never killed', () => {
	const order = new KillOrder();
	const names = Array.from({ length: 9 }, (_, index) => `k${index}`);
	const times = { ...Object.fromEntries(names.map((name) => [name, 5])), k0: 90, quick: 1 };
	for (const name of names) order.record('s', name);
	assert.deepEqual(sorted(order, 's', ['k0', 'quick'], times), ['quick', 'k0']);
});

test('a kill recorded without a line and a sort without one both stand at line 0', () => {
	// A lane that names no line must meet the killers it recorded the same way, so
	// both defaults are the same line: a killer at 1 is farther than one at 0.
	const order = new KillOrder();
	const times = { unlined: 1, first: 1 };
	order.record('s', 'unlined');
	order.record('s', 'first', 1);
	assert.deepEqual(sorted(order, 's', ['first', 'unlined'], times), ['unlined', 'first']);
});

test('a test that killed on two lines is remembered on both', () => {
	// Killing again on another line must not forget the first kill, or the test
	// would lose its place near the line it killed first.
	const order = new KillOrder();
	const times = { far: 1, near: 1 };
	order.record('s', 'far', 10);
	order.record('s', 'near', 5);
	order.record('s', 'far', 0);
	assert.deepEqual(order.sort('s', ['near', 'far'], described(times), 10), ['far', 'near']);
});
