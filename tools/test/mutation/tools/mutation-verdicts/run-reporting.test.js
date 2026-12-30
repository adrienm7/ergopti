// tools/test/mutation/tools/mutation-verdicts/run-reporting.test.js

/**
 * ==============================================================================
 * MODULE: What the Command Tells While and After It Runs
 * DESCRIPTION:
 * Progress once thirty seconds have gone by, what a survivor is written down as,
 * how a verdict is filed, and lanes asked to load mutants by bounded batches.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { after, before, test } from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { CONFIG, LUA, openStubShop } from './lib/shop-repository.js';

const NUMBER = '1 -> 2';
const PROGRESS_MS = 30000;
const skip = process.platform === 'win32' && 'the sandbox copy needs a POSIX host';

let shop;
before(() => {
	if (!skip) shop = openStubShop();
});
after(() => shop?.dispose());

const run = (...flags) => shop.run(CONFIG, '--workers=1', '--report=out.report', ...flags);
const progress = (said) => said.split('\n').filter((line) => line.startsWith('  linux: '));

test('progress is told when more than thirty seconds went by, not before', { skip }, () => {
	shop.scenario({ tickMs: PROGRESS_MS });
	assert.deepEqual(progress(run().said), ['  linux: 2 of 3 mutants run']);
	shop.scenario({ tickMs: PROGRESS_MS + 1 });
	assert.deepEqual(progress(run().said), [
		'  linux: 1 of 3 mutants run',
		'  linux: 2 of 3 mutants run',
		'  linux: 3 of 3 mutants run'
	]);
});

test('batches tell their progress by the same rule', { skip }, () => {
	const settle = Object.fromEntries(
		['a == 1 -> nil', '== -> ~=', NUMBER].map((key) => [key, { state: 'killed' }])
	);
	shop.scenario({ tickMs: PROGRESS_MS, settle });
	assert.deepEqual(progress(run().said), ['  linux: 2 of 3 mutants settled in batches']);
	shop.scenario({ tickMs: PROGRESS_MS + 1, settle });
	assert.equal(progress(run().said).length, 3);
});

test('a source whose tests are left out is named before anything runs', { skip }, () => {
	const unit = `${repoPaths.expand('{ergoptia.linux}')}/tests/unit/test_a.lua`;
	fs.mkdirSync(path.dirname(path.join(shop.root, unit)), { recursive: true });
	shop.write(unit, 'require("mount.a")\n');
	const target = { lane: 'linux', mutate: ['mount/a.lua'] };
	shop.scenario({}, [{ ...target, tests: ['none.lua'] }]);
	const [, first, second] = run().said.split('\n');
	assert.match(first, /^WARNING: 1 mutated sources are named by unit tests/);
	assert.equal(second, `  linux: mount/a.lua (1, such as ${unit})`);
	assert.doesNotMatch(shop.run(CONFIG, '--list').said, /WARNING/);
	shop.scenario({}, [target]);
	assert.doesNotMatch(run().said, /WARNING/);
	fs.rmSync(path.join(shop.root, unit));
});

test('a survivor is written down with everything that names it', { skip }, () => {
	shop.scenario({ verdicts: { [NUMBER]: { state: 'survived', left: 0 } } });
	run();
	const [survivor] = JSON.parse(shop.read('out.report')).survivors;
	assert.deepEqual(survivor, {
		file: 'a.lua',
		line: 1,
		state: 'survived',
		operator: 'number',
		original: '1',
		replacement: '2',
		left: 0,
		source: LUA.trim(),
		tests: ['t.py']
	});
});

test('a verdict is filed under its lane, its source and its range', { skip }, () => {
	shop.scenario();
	run();
	const cache = path.join(shop.root, '.mutation-cache');
	const keys = fs
		.readdirSync(cache)
		.flatMap((file) => fs.readFileSync(path.join(cache, file), 'utf8').split('\n'))
		.filter(Boolean)
		.map((line) => JSON.parse(line).key)
		.filter(Boolean);
	const hash = keys[0].split(':')[2];
	assert.match(hash, /^[0-9a-f]{16}$/);
	const start = LUA.indexOf('1');
	assert.ok(keys.includes(`linux:a.lua:${hash}:${start}:${start + 1}:2`), keys.join('\n'));
});

test('the budget is not spent until its last millisecond is past', { skip }, () => {
	shop.scenario({ tickMs: 1000 });
	const { said } = run('--budget=1');
	assert.match(said, /\{"killed":2,"not run":1\}; 1 left out$/m);
	shop.scenario({ tickMs: 1001 });
	assert.match(run('--budget=1').said, /\{"killed":1,"not run":2\}; 2 left out$/m);
});

test('a run without a doubt nor another system speaks of neither', { skip }, () => {
	shop.scenario();
	const { said } = run();
	assert.doesNotMatch(said, /built for another system/);
	assert.doesNotMatch(said, /no second run confirmed/);
});

test('the files of another system are named, and do not fail the run', { skip }, () => {
	const elsewhere = { state: 'not judged on this system', capped: true };
	shop.scenario({ verdicts: { '1 -> 2': elsewhere } });
	const { said, status } = run();
	assert.match(said, /^Mutation score 100\.00 % over 3 of 3 mutants/m);
	assert.match(
		said,
		/^1 mutant\(s\) are in files built for another system, to judge there: a\.lua$/m
	);
	assert.doesNotMatch(said, /left out/);
	assert.equal(status, 0, said);
});

test('a sample takes distinct mutants spread over the list', { skip }, () => {
	shop.scenario();
	run('--sample=2');
	assert.deepEqual(
		shop.calls('judge').map((call) => call.key),
		['a == 1 -> nil', '== -> ~=']
	);
});

test('a judged source is put back before another file is judged', { skip }, () => {
	const targets = [{ lane: 'linux', mutate: ['a.lua', 'b.lua'] }];
	shop.write('b.lua', 'return 3\n');
	shop.scenario({ watch: ['a.lua'] }, targets);
	run();
	// The mutants of b.lua, judged after those of a.lua.
	const calls = shop
		.calls('judge')
		.filter((call) => call.wanted.includes('3') || call.key === '3 -> 4');
	assert.ok(calls.length > 0);
	for (const call of calls) assert.deepEqual(call.watched, [LUA]);
});

test('a batch files what it killed, with or without a killer named', { skip }, () => {
	shop.scenario({ settle: { [NUMBER]: { state: 'killed' } } });
	assert.equal(run().status, 0);
	assert.match(run().said, /^3 verdicts were kept from earlier runs/m);
});

test('what a batch could not judge in time is not filed', { skip }, () => {
	shop.scenario({ settle: { [NUMBER]: { state: 'not judged', left: 2 } } });
	run();
	assert.match(run().said, /^2 verdicts were kept from earlier runs/m);
	assert.deepEqual(
		shop.calls('settle').map((call) => call.count),
		[3, 1]
	);
});

test('two changes alike are told apart in the report', { skip }, () => {
	const survived = { [NUMBER]: { state: 'survived' } };
	shop.write('a.lua', 'f(1, 1)\n');
	shop.scenario({ verdicts: survived });
	shop.write('a.lua', 'f(1, 1)\n');
	run();
	const { survivors } = JSON.parse(shop.read('out.report'));
	assert.deepEqual(
		survivors.map((each) => each.occurrence),
		[1, 2]
	);
	shop.write('a.lua', LUA);
});

test('a single verdict kept from an earlier run is said', { skip }, () => {
	// A verdict of no judgment is not kept: one of the two is.
	shop.scenario({ verdicts: { '1 -> nil': { state: 'not judged', left: 1 } } });
	shop.write('a.lua', 'return 1\n');
	run();
	assert.match(run().said, /^1 verdicts were kept from earlier runs/m);
	shop.write('a.lua', LUA);
});

test('the scores stand apart, and the report is written to be read', { skip }, () => {
	shop.scenario();
	const { said } = run();
	assert.match(said, /to judge\n\n *100\.00 % {2}a\.lua/);
	assert.ok(shop.read('out.report').startsWith('{\n\t"score": 100,'), shop.read('out.report'));
});

test('a lane is asked to load mutants by batches of four hundred', { skip }, () => {
	shop.scenario();
	// One mutant per number and one for the assignment holding them.
	shop.write('a.lua', `x = {\n${'1,\n'.repeat(400)}}\n`);
	run();
	assert.deepEqual(
		shop.calls('loads').map((call) => call.count),
		[400, 1]
	);
	shop.scenario();
	shop.write('a.lua', `x = {\n${'1,\n'.repeat(399)}}\n`);
	run();
	assert.deepEqual(
		shop.calls('loads').map((call) => call.count),
		[400]
	);
	shop.write('a.lua', LUA);
});
