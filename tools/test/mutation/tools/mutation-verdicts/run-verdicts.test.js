// tools/test/mutation/tools/mutation-verdicts/run-verdicts.test.js

/**
 * ==============================================================================
 * MODULE: What a Mutation Run Says and Returns
 * DESCRIPTION:
 * The score, the survivors and the report of a real run; a sample, a shard, a
 * budget or an equivalent left out never passes, a stale equivalent fails.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';

import { CONFIG, openShop, SHOP, SPARE, TEST } from './lib/shop-repository.js';

const KILLS_ALL = [
	TEST,
	'    def test_spare(self):',
	'        self.assertEqual(shop.SPARE, 5)',
	'',
	'    def test_never(self):',
	'        self.assertEqual(shop.never(), 7)',
	''
].join('\n');

let shop;
before(() => {
	if (process.platform === 'win32') return;
	shop = openShop();
});
after(() => shop?.dispose());

const skip = process.platform === 'win32' && 'the Python lane needs a POSIX host';
const judge = (...flags) => shop.run(CONFIG, '--workers=1', ...flags);

test('a run names the survivors, scores each file and writes its report', { skip }, () => {
	const { status, said } = judge('--report=out.report');
	assert.equal(status, 1, said);
	assert.match(said, /^SURVIVED {2}shop\.py:1 number: 5 -> 6$/m);
	assert.match(said, /^UNCOVERED shop\.py:9 return: 7 -> None$/m);
	assert.match(said, /^ 40\.00 % {2}shop\.py {2}\{/m);
	assert.match(said, /^Mutation score 40\.00 % over 5 of 5 mutants \{[^}]*\}$/m);
	assert.doesNotMatch(said, /left out|not re-run|kept from|checks/);
	const report = JSON.parse(shop.read('out.report'));
	assert.equal(report.score, 40);
	assert.equal(report.total, 5);
	assert.equal(report.left, 0);
	assert.equal(report.kept, 0);
	assert.deepEqual(report.states, { survived: 1, killed: 2, uncovered: 2 });
	assert.deepEqual(report.files['shop.py'], report.states);
	assert.deepEqual(report.unjudged, []);
	const [spare] = report.survivors.filter((mutant) => mutant.state === 'survived');
	assert.equal(spare.file, 'shop.py');
	assert.equal(spare.line, 1);
	assert.equal(spare.source, 'SPARE = 5');
	assert.equal(spare.operator, 'number');
	assert.deepEqual(spare.tests, ['test_shop.py']);
	assert.equal(report.survivors.length, 3);
});

test('a second run keeps the verdicts and says how many', { skip }, () => {
	const { status, said } = judge();
	assert.equal(status, 1, said);
	assert.match(said, /^[35] verdicts were kept from earlier runs/m);
	assert.match(said, /^Mutation score 40\.00 %/m);
});

test('a test added judges the survivors again and the run passes', { skip }, () => {
	shop.write('test_shop.py', KILLS_ALL);
	const { status, said } = judge();
	assert.equal(status, 0, said);
	assert.match(said, /^100\.00 % {2}shop\.py/m);
	assert.match(said, /^Mutation score 100\.00 % over 5 of 5 mutants \{"killed":5\}$/m);
});

test('a source changed is judged again, the old verdicts die', { skip }, () => {
	shop.write('shop.py', SHOP.replace('price * count', 'count * price'));
	const { status, said } = judge();
	assert.equal(status, 0, said);
	assert.doesNotMatch(said, /verdicts were kept/);
	shop.write('shop.py', SHOP);
});

test('a sample or a shard never passes and counts what it left out', { skip }, () => {
	const sample = judge('--sample=2');
	assert.equal(sample.status, 1, sample.said);
	assert.match(sample.said, /100\.00 % over 2 of 5 mutants .*; 3 left out$/m);
	const shard = judge('--shard=1/2');
	assert.equal(shard.status, 1, shard.said);
	assert.match(shard.said, /over 3 of 5 mutants .*; 2 left out$/m);
});

test('an equivalent left out is counted and only a check can pass', { skip }, () => {
	shop.write('test_shop.py', KILLS_ALL.replace('shop.SPARE, 5', 'shop.never(), 7'));
	shop.list([SPARE]);
	const measured = judge();
	assert.equal(measured.status, 1, measured.said);
	assert.match(measured.said, /^1 listed equivalents were not re-run/m);
	assert.match(measured.said, /"equivalent, not re-run":1/);
	const checked = judge('--check-equivalents');
	assert.equal(checked.status, 0, checked.said);
	assert.match(checked.said, /"equivalent":1/);
});

test('an entry a test now kills is stale, except on a partial run', { skip }, () => {
	shop.write('test_shop.py', KILLS_ALL);
	const whole = judge('--check-equivalents');
	assert.equal(whole.status, 1, whole.said);
	assert.match(whole.said, /^STALE equivalent: shop\.py: 5 -> 6$/m);
	const named = judge('--check-equivalents', '--file=shop.py');
	assert.match(named.said, /^STALE equivalent: shop\.py: 5 -> 6$/m, 'the file is judged whole');
	assert.equal(named.status, 1, named.said);
	for (const flag of ['--sample=5', '--shard=1/1', '--budget=600', '--quick']) {
		const part = judge('--check-equivalents', flag);
		assert.doesNotMatch(part.said, /STALE/, flag);
		assert.equal(part.status, 0, `${flag}\n${part.said}`);
	}
	shop.list();
});

test('a run with nothing it could judge has no score and does not pass', { skip }, () => {
	shop.write('empty.py', '"""Nothing to change."""\n');
	shop.list([], ['empty.py']);
	const { status, said } = judge();
	assert.equal(status, 1, said);
	assert.match(said, /^Mutation score n\/a over 0 of 0 mutants \{\}$/m);
	shop.list();
});
