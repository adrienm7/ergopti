// tools/test/mutation/tools/mutation-verdicts/run-selection.test.js

/**
 * ==============================================================================
 * MODULE: What the Mutation Command Is Asked
 * DESCRIPTION:
 * The command line it refuses, and which mutants a file, a shard or a sample
 * selects, read from a listing that judges none.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';

import { CONFIG, openShop, SPARE } from './lib/shop-repository.js';

let shop;
before(() => {
	shop = openShop();
	shop.write('other.py', 'x = 1\n');
	shop.list([], ['shop.py', 'other.py']);
});
after(() => shop.dispose());

const listed = (...flags) => {
	const { status, said } = shop.run(CONFIG, '--list', ...flags);
	assert.equal(status, 0, said);
	const [, total, chosen] = /^(\d+) mutants listed, (\d+) to judge$/m.exec(said);
	return { total: Number(total), chosen: Number(chosen) };
};

test('a listing counts the mutants of every file named and judges none', () => {
	assert.deepEqual(listed(), { total: 6, chosen: 6 });
});

test('a file or a glob narrows the listing to it', () => {
	assert.deepEqual(listed('--file=shop.py'), { total: 5, chosen: 5 });
	assert.deepEqual(listed('--file=oth*'), { total: 1, chosen: 1 });
});

test('the shards share every mutant among them, each once', () => {
	const sizes = [1, 2, 3, 4].map((index) => listed(`--shard=${index}/4`));
	assert.deepEqual(
		sizes.map((each) => each.chosen),
		[2, 2, 1, 1]
	);
	assert.deepEqual(
		sizes.map((each) => each.total),
		[6, 6, 6, 6]
	);
});

test('a sample takes that many, and no more than there are', () => {
	assert.deepEqual(listed('--sample=2'), { total: 6, chosen: 2 });
	assert.deepEqual(listed('--sample=6'), { total: 6, chosen: 6 });
	assert.deepEqual(listed('--sample=60'), { total: 6, chosen: 6 });
});

test('a shard is taken before the sample', () => {
	assert.deepEqual(listed('--shard=1/2', '--sample=2'), { total: 6, chosen: 2 });
	assert.deepEqual(listed('--shard=2/2', '--sample=5'), { total: 6, chosen: 3 });
});

test('a listed equivalent keeps its place in the listing', () => {
	shop.list([SPARE]);
	assert.deepEqual(listed(), { total: 5, chosen: 5 });
	assert.deepEqual(listed('--check-equivalents'), { total: 5, chosen: 5 });
	shop.list([], ['shop.py', 'other.py']);
});

test('every option it knows is accepted', () => {
	listed(
		'--file=shop.py',
		'--report=r.report',
		'--workers=2',
		'--budget=5',
		'--mutant-budget=5',
		'--check-ceiling=5',
		'--quick',
		'--check-equivalents',
		'--rejudge-unnamed',
		'--rejudge-survivors',
		'--prove-kept',
		'--rejudge-doubtful=shop.py'
	);
});

const refused = (args, words) => {
	const { status, said } = shop.run(...args);
	assert.equal(status, 2, said);
	assert.match(said, words);
};

test('an option unknown, incomplete or no whole number above zero is refused', () => {
	for (const option of [
		'--nothing',
		'--file',
		'--file=',
		'--report=',
		'--rejudge-doubtful',
		'--rejudge-doubtful=',
		'--sample=0',
		'--sample=-1',
		'--sample=1.5',
		'--sample=x',
		'--sample=1x',
		'--workers=0',
		'--budget=',
		'--mutant-budget=0',
		'--check-ceiling=a',
		'--shard=1',
		'--shard=0/2',
		'--shard=1/0',
		'--shard=a1/2',
		'--shard=1/2x',
		'--list=1',
		'--quick=1'
	])
		refused([CONFIG, '--list', option], /unknown or incomplete option/);
});

test('a configuration must be named, once', () => {
	refused([], /name a <name>\.mutation\.json file/);
	refused(['--list'], /name a <name>\.mutation\.json file/);
	refused([CONFIG, 'second.mutation.json'], /unknown or incomplete option second/);
});

test('a configuration that mutates nothing, or a language without lane, is refused', () => {
	refused([CONFIG, '--file=none.py'], /the configuration mutates no file/);
	shop.write('notes.txt', 'x');
	shop.list([], ['notes.txt']);
	refused([CONFIG], /notes\.txt: no lane mutates this language/);
	shop.list([], ['shop.py', 'other.py']);
});
