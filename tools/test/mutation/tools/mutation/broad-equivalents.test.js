// tools/test/mutation/tools/mutation/broad-equivalents.test.js

/**
 * ==============================================================================
 * MODULE: Equivalent Entries Naming Several Mutants
 * DESCRIPTION:
 * An entry without « occurrence » covers every mutant of its line and change. It
 * is accepted only when all of them survive: one kill refuses it, and a run that
 * did not judge them all neither accepts nor refuses it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';

import { CONFIG, openShop, openStubShop } from '../mutation-verdicts/lib/shop-repository.js';

const skip = process.platform === 'win32' && 'the sandbox copy needs a POSIX host';
const TWICE = 'return f(1, 1)\n';
const NUMBER = '1 -> 2';
const SURVIVES = { state: 'survived' };

let shop;
before(() => {
	if (!skip) shop = openStubShop();
});
after(() => shop?.dispose());

const entry = (more = {}) => ({
	file: 'a.lua',
	source: TWICE.trim(),
	original: '1',
	replacement: '2',
	reason: 'Nothing observes either argument of this call.',
	...more
});

/** Runs the command on a line holding the same change twice. */
function judge(verdicts, equivalents, ...flags) {
	shop.scenario({ verdicts });
	shop.write('a.lua', TWICE);
	shop.write('mount/a.lua', TWICE);
	const targets = [{ lane: 'linux', mutate: ['a.lua'] }];
	shop.write(CONFIG, JSON.stringify({ schema: 1, targets, equivalents }));
	const done = shop.run(CONFIG, '--workers=1', '--report=out.report', ...flags);
	return { ...done, report: JSON.parse(shop.read('out.report')) };
}

for (const flags of [[], ['--check-equivalents']]) {
	const mode = flags[0] || 'a measure';

	test(`${mode}: a broad entry whose mutants all survive is accepted and counted`, { skip }, () => {
		const { status, said, report } = judge({ [NUMBER]: SURVIVES }, [entry()], ...flags);
		assert.equal(status, 0, said);
		assert.equal(report.states.equivalent, 2);
		assert.equal(report.broad, 1);
		assert.deepEqual(report.refused, []);
		assert.match(said, /^1 equivalent entries name several mutants/m);
		assert.doesNotMatch(said, /^UNPROVEN/m);
	});

	test(`${mode}: one killed mutant refuses the broad entry and names the others`, { skip }, () => {
		const verdicts = { [`${NUMBER}#2`]: SURVIVES };
		const { status, said, report } = judge(verdicts, [entry()], ...flags);
		assert.equal(status, 1, said);
		assert.match(said, /^SURVIVED +a\.lua:1 number: 1 -> 2$/m, 'it does not pass as equivalent');
		assert.match(
			said,
			/^REFUSED equivalent: a\.lua: 1 -> 2 in « return f\(1, 1\) »: occurrence 1 \(line 1\) is killed; name by « occurrence »: 2 \(line 1\)$/m
		);
		assert.doesNotMatch(said, /^STALE/m);
		assert.equal(report.states.equivalent, undefined);
		const { reason: _, ...listed } = entry();
		assert.deepEqual(report.refused, [{ ...listed, killed: [1], survived: [2], unjudged: [] }]);
		assert.ok(report.score < 100);
	});
}

test('a broad entry whose mutants are all killed is refused, to be removed', { skip }, () => {
	const { status, said } = judge({}, [entry()]);
	assert.equal(status, 1, said);
	assert.match(
		said,
		/^REFUSED equivalent: .*: occurrence 1 \(line 1\), 2 \(line 1\) are killed; remove the entry$/m
	);
	assert.doesNotMatch(said, /^STALE/m);
});

test('a partial run refuses on one kill, and says what it did not judge', { skip }, () => {
	const { status, said } = judge({}, [entry()], '--sample=2');
	assert.equal(status, 1, said);
	assert.match(
		said,
		/^REFUSED equivalent: .*: occurrence 1 \(line 1\) is killed; name by « occurrence »: none yet; occurrence 2 \(line 1\) is not judged$/m
	);
});

test('a broad entry of which nothing passed on its word is silent', { skip }, () => {
	// A sample of one takes the returned value and neither argument.
	const { said, report } = judge({ [NUMBER]: SURVIVES }, [entry()], '--sample=1');
	assert.equal(report.broad, 1);
	assert.doesNotMatch(said, /^(UNPROVEN|REFUSED)/m);
});

test('an entry naming its occurrence stands beside a killed look-alike', { skip }, () => {
	const verdicts = { [`${NUMBER}#2`]: SURVIVES };
	const named = entry({ occurrence: 2 });
	const { status, said, report } = judge(verdicts, [named], '--check-equivalents');
	assert.equal(status, 0, said);
	assert.equal(report.broad, 0);
	assert.doesNotMatch(said, /name several mutants/);
});

test('a shard that judged only some of them neither accepts nor refuses', { skip }, () => {
	// Of the three mutants of the line, a shard of two takes one argument only.
	for (const shard of ['1/2', '2/2']) {
		const { status, said, report } = judge({ [NUMBER]: SURVIVES }, [entry()], `--shard=${shard}`);
		assert.equal(status, 1, said);
		assert.match(said, /^UNPROVEN equivalent: a\.lua: 1 -> 2 .* not judged in this run$/m);
		assert.doesNotMatch(said, /^(REFUSED|SURVIVED|STALE)/m);
		assert.equal(report.states.equivalent, undefined, 'it does not pass in silence');
		assert.equal(report.states['equivalent, unproven'], 1);
	}
});

test('a mutant out of time leaves its broad entry unproven', { skip }, () => {
	const verdicts = {
		[`${NUMBER}#1`]: { state: 'not judged', left: 1, capped: true },
		[`${NUMBER}#2`]: SURVIVES
	};
	const { status, said, report } = judge(verdicts, [entry()]);
	assert.equal(status, 1, said);
	assert.match(said, /^UNPROVEN equivalent: .*occurrence 1 \(line 1\) is not judged/m);
	assert.deepEqual(report.states, {
		killed: 1,
		'not judged': 1,
		'equivalent, unproven': 1
	});
});

test('a real Python measure refuses a broad entry over one read and one dead', { skip }, () => {
	const python = openShop();
	try {
		python.write(
			'shop.py',
			'def total(price):\n    spare = 5\n    return price\n\n\n' +
				'def change(price):\n    spare = 5\n    return price + spare\n'
		);
		python.write(
			'test_shop.py',
			'import unittest\nimport shop\n\n\nclass ShopTest(unittest.TestCase):\n' +
				'    def test_shop(self):\n        self.assertEqual(shop.total(2), 2)\n' +
				'        self.assertEqual(shop.change(2), 7)\n'
		);
		python.list([
			{
				file: 'shop.py',
				source: 'spare = 5',
				original: '5',
				replacement: '6',
				reason: 'Nothing of this module reads the spare value.'
			}
		]);
		const { status, said } = python.run(CONFIG, '--workers=1');
		assert.equal(status, 1, said);
		assert.match(
			said,
			/^REFUSED equivalent: shop\.py: 5 -> 6 .*occurrence 2 \(line 7\) is killed; name by « occurrence »: 1 \(line 2\)$/m
		);
	} finally {
		python.dispose();
	}
});
