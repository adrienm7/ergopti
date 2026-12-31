// tools/test/mutation/tools/mutation-verdicts/run-orchestration.test.js

/**
 * ==============================================================================
 * MODULE: How the Command Drives Its Lanes
 * DESCRIPTION:
 * What a lane is opened with, what stands in the sandbox while it judges, which
 * mutants it is given, and what the command says of each answer.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { after, before, test } from 'node:test';

import { CONFIG, LUA, openStubShop } from './lib/shop-repository.js';

const EQUALS = '== -> ~=';
const NUMBER = '1 -> 2';
const RETURNED = 'a == 1 -> nil';
const skip = process.platform === 'win32' && 'the sandbox copy needs a POSIX host';

let shop;
before(() => {
	if (!skip) shop = openStubShop();
});
after(() => shop?.dispose());

const run = (...flags) => shop.run(CONFIG, '--workers=1', '--report=out.report', ...flags);
const report = () => JSON.parse(shop.read('out.report'));
const keys = (call) => shop.calls(call).map((entry) => entry.key);

test('every mutant killed passes, in one sandbox the lane is opened on', { skip }, () => {
	shop.scenario();
	const { status, said } = run();
	assert.equal(status, 0, said);
	assert.match(said, /^Mutation score 100\.00 % over 3 of 3 mutants \{"killed":3\}$/m);
	assert.deepEqual(keys('judge'), [RETURNED, EQUALS, NUMBER]);
	const [open] = shop.calls('open');
	assert.equal(open.name, 'linux');
	assert.deepEqual(open.mutated, ['a.lua']);
	assert.deepEqual(open.covered, ['a.lua']);
	assert.deepEqual(open.tests, ['t.py', 'u.py']);
	assert.deepEqual([open.budget, open.quick, open.ceiling, open.coverage], [0, null, null, false]);
	assert.equal(open.files, true);
	assert.equal(shop.calls('dispose').length, 1);
	assert.equal(shop.calls('annotate')[0].count, 3);
	assert.equal(fs.existsSync(path.dirname(open.roots[0])), false, 'the sandboxes are removed');
	assert.ok(fs.readdirSync(path.join(shop.root, '.mutation-cache')).length > 0);
});

test('the mutant stands in every twin of its source while it is judged', { skip }, () => {
	shop.scenario();
	run();
	const judged = shop.calls('judge');
	for (const { seen, wanted } of judged) assert.deepEqual(seen, [wanted, wanted]);
	assert.notEqual(judged[0].wanted, LUA);
	const [loads] = shop.calls('loads');
	assert.equal(loads.count, 3);
	assert.equal(loads.first, judged[0].wanted);
});

test('the flags reach the lane', { skip }, () => {
	const targets = [{ lane: 'node', mutate: ['a.lua'], tests: ['t.py'] }];
	shop.scenario({}, targets);
	run('--quick', '--mutant-budget=2', '--check-ceiling=7');
	const [open] = shop.calls('open');
	assert.deepEqual([open.budget, open.quick, open.ceiling, open.coverage], [2000, true, 7, true]);
	assert.deepEqual(open.tests, ['t.py']);
});

test('a mutant one lane killed is not given to the next', { skip }, () => {
	const targets = ['linux', 'macos'].map((lane) => ({ lane, mutate: ['a.lua'] }));
	shop.scenario({ verdicts: { [`linux ${NUMBER}`]: { state: 'survived' } } }, targets);
	const { status, said } = run();
	assert.equal(status, 0, said);
	const macos = shop.calls('judge').filter((entry) => entry.name === 'macos');
	assert.deepEqual(
		macos.map((entry) => entry.key),
		[NUMBER]
	);
});

test('a lane that judges on its own is given each mutant as it is', { skip }, () => {
	shop.scenario({ judgeMutant: true });
	const { status, said } = run();
	assert.equal(status, 0, said);
	assert.equal(shop.calls('judgeMutant').length, 3);
	assert.equal(shop.calls('judge').length, 0);
});

test('a lane that measures first hands what it measured to each verdict', { skip }, () => {
	shop.scenario({ baseline: true });
	run();
	assert.deepEqual(
		shop.calls('expected').map((entry) => entry.expected),
		Array(3).fill({ worker: 0, tests: ['t.py'] })
	);
});

test('each worker takes mutants in turn until none is left', { skip }, () => {
	shop.scenario({ delayMs: 200 });
	const { status, said } = shop.run(CONFIG, '--workers=2');
	assert.equal(status, 0, said);
	assert.deepEqual(keys('judge').sort(), [EQUALS, NUMBER, RETURNED].sort());
	assert.deepEqual([...new Set(shop.calls('judge').map((entry) => entry.worker))].sort(), [0, 1]);
});

test('a survivor is printed on one line and fails the run', { skip }, () => {
	shop.scenario({
		verdicts: { [EQUALS]: { state: 'survived' } },
		unrun: { [EQUALS]: ['slow check', 'other check'] }
	});
	const { status, said } = run();
	assert.equal(status, 1, said);
	assert.match(said, /^SURVIVED {2}a\.lua:1 comparison: == -> ~= \[2 checks not run\]$/m);
	assert.match(said, /^1 survivors were judged without these checks:\n {2}slow check\n {2}other/m);
	assert.match(said, /^ 66\.67 % {2}a\.lua {2}\{"killed":2,"survived":1\}$/m);
	const [survivor] = report().survivors;
	assert.deepEqual(survivor.unrun, ['slow check', 'other check']);
	assert.equal(report().score, (100 * 2) / 3);
});

test('what was not run by some checks but killed is not listed', { skip }, () => {
	shop.scenario({ unrun: { [EQUALS]: ['slow check'] } });
	const { status, said } = run();
	assert.equal(status, 0, said);
	assert.doesNotMatch(said, /without these checks|checks not run/);
});

test('a long mutant is cut, a removed one says so', { skip }, () => {
	const long = `return ${'abc + '.repeat(20)}a\n`;
	shop.scenario({
		verdicts: {
			[`${long.slice(7, -1)} -> nil`]: { state: 'survived' },
			'not -> ': { state: 'survived' }
		}
	});
	shop.write('a.lua', `x = not y\n${long}`);
	const { said } = run();
	assert.match(said, /negation: not -> \(removed\)$/m);
	assert.ok(said.includes(`return: ${long.slice(7, 77)} -> nil\n`), said);
	shop.write('a.lua', 'x = {\n  1,\n}\n');
	shop.scenario({ verdicts: { 'x = {\n  1,\n} -> do end': { state: 'survived' } } });
	assert.match(run().said, /assignment: x = \{ 1, \} -> do end$/m);
	shop.write('a.lua', LUA);
});

test('a mutant no test reaches is uncovered, one that does not load is invalid', { skip }, () => {
	shop.scenario({ uncovered: [NUMBER], invalid: ['~='] });
	const { status, said } = run();
	assert.equal(status, 1, said);
	assert.match(said, /\{"killed":1,"invalid":1,"uncovered":1\}/);
	assert.match(said, /^UNCOVERED a\.lua:1 number: 1 -> 2$/m);
	assert.match(said, /^Mutation score 50\.00 %/m);
	assert.deepEqual(keys('judge'), [RETURNED]);
});

test('a mutant a lane could not judge in time is named apart and fails', { skip }, () => {
	shop.scenario({
		verdicts: { [NUMBER]: { state: 'not judged', left: 4, capped: true } }
	});
	const { status, said } = run();
	assert.equal(status, 1, said);
	assert.match(said, /^NOT JUDGED a\.lua:1 number: 1 -> 2 \[4 tests not run\]$/m);
	assert.match(said, /mutants \{"killed":2,"not judged":1\}; 1 left out$/m);
	assert.match(said, /^ {2}1 mutant\(s\), up to 4 tests not run: a\.lua$/m);
	assert.match(said, /^Mutation score 100\.00 %/m);
	const written = report();
	assert.deepEqual(written.survivors, []);
	assert.equal(written.unjudged[0].left, 4);
	assert.equal(written.left, 1);
	// What no lane judged is judged again.
	run();
	assert.equal(keys('judge').filter((key) => key === NUMBER).length, 2);
});

test('a batch settles what it can and the rest runs alone', { skip }, () => {
	shop.scenario({
		settle: {
			[RETURNED]: { state: 'killed', killer: ['k.py', '1'] },
			[EQUALS]: { state: 'survived' },
			[NUMBER]: { state: 'not judged', left: 2 }
		}
	});
	const { status, said } = run();
	assert.equal(status, 1, said);
	assert.deepEqual(shop.calls('settle'), [{ call: 'settle', count: 3, deadline: false }]);
	assert.deepEqual(keys('judge'), [EQUALS]);
	assert.match(said, /\{"killed":2,"not judged":1\}/);
	assert.match(said, /up to 2 tests not run: a\.lua/);
	const cache = path.join(shop.root, '.mutation-cache');
	const rows = fs.readdirSync(cache).map((file) => fs.readFileSync(path.join(cache, file), 'utf8'));
	assert.match(rows.join(''), /k\.py/);
});

test('what a kill of a batch depends on is noted for a later run', { skip }, () => {
	shop.scenario({
		notes: true,
		settle: {
			[RETURNED]: { state: 'killed', killer: ['k.py', '1'] },
			[EQUALS]: { state: 'killed' },
			[NUMBER]: { state: 'not judged', left: 2 }
		}
	});
	run();
	assert.deepEqual(
		shop
			.calls('noteKiller')
			.map(({ file }) => file)
			.sort(),
		['k.py', 't.py']
	);
});

test('a batch without a killer keeps the tests of the job', { skip }, () => {
	shop.scenario({ settle: { [NUMBER]: { state: 'killed' } } });
	run();
	shop.write('scenario.json', JSON.stringify({ hashes: { 't.py': '2' } }));
	run();
	assert.equal(keys('judge').filter((key) => key === NUMBER).length, 1);
});

test('a killed verdict is kept, a survivor of a quick run is not', { skip }, () => {
	shop.scenario({ verdicts: { [NUMBER]: { state: 'survived' } } });
	run('--quick');
	const again = run('--quick');
	assert.match(again.said, /^2 verdicts were kept from earlier runs/m);
	assert.equal(keys('judge').filter((key) => key === NUMBER).length, 2);
	assert.equal(report().kept, 2);
	run();
	assert.match(run().said, /^3 verdicts were kept/m);
});

test('the tests a verdict names as killers are the ones it depends on', { skip }, () => {
	shop.scenario({ tests: ['t.py', 'u.py'], verdicts: { [NUMBER]: { killers: [['k.py', '1']] } } });
	run();
	shop.write('scenario.json', JSON.stringify({ hashes: { 't.py': '2' } }));
	run();
	assert.equal(keys('judge').filter((key) => key === NUMBER).length, 1);
	assert.equal(keys('judge').filter((key) => key === EQUALS).length, 2);
});

test('the report names no more than ten tests', { skip }, () => {
	const tests = Array.from({ length: 12 }, (_, index) => `${index}.py`);
	shop.scenario({ tests, verdicts: { [NUMBER]: { state: 'survived' } } });
	run();
	assert.deepEqual(report().survivors[0].tests, tests.slice(0, 10));
});

test('a kill says which test made it, and the report keeps it', { skip }, () => {
	const killer = { file: 't.py', test: 'one is one' };
	shop.scenario({
		verdicts: { [NUMBER]: { killer }, [EQUALS]: { state: 'survived' } }
	});
	const { said } = run();
	const named = said.split('\n').filter((line) => line.startsWith('KILLED'));
	assert.deepEqual(named, ['KILLED    a.lua:1 number by t.py « one is one »']);
	const { killed } = report();
	assert.deepEqual(
		killed.map((mutant) => [mutant.replacement, mutant.killer]),
		[['2', killer]]
	);
});

test('an AutoHotkey kill without a test is counted, and judged again when asked', { skip }, () => {
	const killer = { file: 't.py', test: 'one is one' };
	const verdicts = { [NUMBER]: { killer }, [EQUALS]: { killer } };
	const unnamed = /^(\d+) kept AutoHotkey kill\(s\) name no test/m;
	shop.scenario({ verdicts }, [{ lane: 'windows', mutate: ['a.lua'] }]);
	assert.equal(run().said.match(unnamed)?.[1], '1');
	run();
	assert.equal(keys('judge').length, 3, 'the kept kills stay');
	run('--rejudge-unnamed');
	assert.deepEqual(keys('judge').slice(3), [RETURNED]);
	shop.scenario({ verdicts: { ...verdicts, [RETURNED]: { killer } } }, [
		{ lane: 'windows', mutate: ['a.lua'] }
	]);
	assert.doesNotMatch(run().said, unnamed);
	shop.scenario();
	assert.doesNotMatch(run().said, unnamed, 'the other lanes name no test');
});

test('the kept kills in doubt are judged again when asked, and no other', { skip }, () => {
	const answers = {
		tests: ['t.py', 'u.py'],
		verdicts: {
			[NUMBER]: { tests: ['t.py'] },
			[EQUALS]: { tests: ['u.py'] },
			[RETURNED]: { state: 'timeout', tests: ['u.py'] }
		}
	};
	const alleged = /^(\d+) kept kill\(s\) come from one failure no second run confirmed/m;
	// A tool that confirmed nothing, then this one over the same cache.
	shop.scenario(answers);
	run();
	shop.write('scenario.json', JSON.stringify({ ...answers, confirms: true }));
	assert.equal(run().said.match(alleged)?.[1], '3');
	assert.equal(keys('judge').length, 3, 'they stay while nothing is asked');
	shop.write('unsteady.log', 't.py\r\n\nnone.py\n');
	const { said } = run('--rejudge-doubtful=unsteady.log');
	assert.deepEqual(keys('judge').slice(3).sort(), [NUMBER, RETURNED].sort());
	assert.equal(said.match(alleged)?.[1], '1');
	run('--rejudge-doubtful=unsteady.log');
	assert.equal(keys('judge').length, 5, 'what was confirmed is not in doubt');
	const absent = run('--rejudge-doubtful=absent.log');
	assert.equal(absent.status, 2);
	assert.match(absent.said, /absent\.log/);
});

test('the survivors an earlier tool kept are judged again when asked, once', { skip }, () => {
	const answers = {
		tests: ['t.py'],
		confirms: true,
		verdicts: { [NUMBER]: { state: 'survived' } }
	};
	const unsure = /linux: (\d+) kept survivor\(s\).*--rejudge-survivors judges them again/;
	// A tool that marked no survivor, then this one over the same cache.
	shop.scenario(answers);
	run();
	const before = keys('judge').length;
	shop.write('scenario.json', JSON.stringify({ ...answers, shares: true }));
	assert.equal(run().said.match(unsure)?.[1], '1');
	assert.equal(keys('judge').length, before, 'it stays while nothing is asked');
	assert.doesNotMatch(run('--rejudge-survivors').said, unsure);
	assert.deepEqual(keys('judge').slice(before), [NUMBER], 'the kills stay');
	assert.doesNotMatch(run('--rejudge-survivors').said, unsure);
	assert.equal(keys('judge').length, before + 1, 'a later run goes on from there');
});

test(
	'the kept kills nobody proved are proved when asked, and judged again when false',
	{ skip },
	() => {
		const killer = { file: 't.py', test: 'one is one' };
		// The last kill names no test.
		const verdicts = { [NUMBER]: { killer }, [EQUALS]: { killer } };
		const targets = [{ lane: 'windows', mutate: ['a.lua'] }];
		const alleged = /^(\d+) kept kill\(s\) come from one failure/m;
		shop.scenario({ verdicts }, targets);
		run();
		const later = (more) =>
			shop.write('scenario.json', JSON.stringify({ verdicts, proofs: [NUMBER], ...more }));
		later();
		assert.equal(run().said.match(alleged)?.[1], '3', 'nothing asked, nothing proved');
		assert.deepEqual(keys('prove'), []);
		const { said, status } = run('--prove-kept');
		assert.match(
			said,
			/^ {2}windows: 3 kept kill\(s\) to prove, 2 did not hold and are judged again$/m
		);
		const asked = { call: 'prove', worker: 0, killer };
		assert.deepEqual(shop.calls('prove'), [
			{ ...asked, key: EQUALS },
			{ ...asked, key: NUMBER }
		]);
		assert.deepEqual(keys('judge').slice(3).sort(), [EQUALS, RETURNED].sort());
		assert.equal(status, 0, said);
		assert.doesNotMatch(said, alleged);
		assert.equal(report().kept, 1, 'what was judged again is not said to be kept');
		assert.match(run('--prove-kept').said, /\{"killed":3\}/);
		assert.deepEqual([keys('prove').length, keys('judge').length], [2, 5], 'each is proved once');
	}
);

test('the kills the time of a run left unproved stay in doubt', { skip }, () => {
	const killer = { file: 't.py', test: 'one is one' };
	const verdicts = { [NUMBER]: { killer }, [EQUALS]: { killer }, [RETURNED]: { killer } };
	shop.scenario({ verdicts }, [{ lane: 'windows', mutate: ['a.lua'] }]);
	run();
	const proofs = [NUMBER, EQUALS, RETURNED];
	shop.write('scenario.json', JSON.stringify({ verdicts, proofs, tickMs: 2000 }));
	const { said } = run('--prove-kept', '--budget=1');
	assert.deepEqual(keys('prove'), [RETURNED]);
	assert.match(said, /^2 kept kill\(s\) come from one failure/m);
	// The first proof ends with the last millisecond of the budget, which is not past.
	shop.write('scenario.json', JSON.stringify({ verdicts, proofs, tickMs: 1000 }));
	run('--prove-kept', '--budget=1');
	assert.deepEqual(keys('prove').length, 3);
});

test('a false kill stays forgotten when the run stops before it is judged again', { skip }, () => {
	const killer = { file: 't.py', test: 'one is one' };
	const verdicts = { [NUMBER]: { killer }, [EQUALS]: { killer }, [RETURNED]: { killer } };
	shop.scenario({ verdicts }, [{ lane: 'windows', mutate: ['a.lua'] }]);
	run();
	shop.write(
		'scenario.json',
		JSON.stringify({ verdicts, proofs: [EQUALS, RETURNED], throws: true })
	);
	assert.equal(run('--prove-kept').status, 2);
	shop.write('scenario.json', JSON.stringify({ verdicts, proofs: [] }));
	const { said } = run();
	assert.deepEqual(keys('judge').slice(4), [NUMBER]);
	assert.doesNotMatch(said, /come from one failure/);
});

test('a budget stops the judging and never passes', { skip }, () => {
	shop.scenario({ delayMs: 1500, settle: {} });
	const { status, said } = run('--budget=1');
	assert.equal(status, 1, said);
	assert.match(said, /\{"killed":1,"not run":2\}; 2 left out$/m);
	assert.equal(shop.calls('settle')[0].deadline, true);
});

test('a lane that breaks ends the run with its error, sandboxes removed', { skip }, () => {
	shop.scenario({ throws: true });
	const { status, said } = run();
	assert.equal(status, 2, said);
	assert.match(said, /^mutation: Error: the lane broke\n\s+at /m);
	assert.equal(shop.calls('dispose').length, 1);
	assert.equal(fs.existsSync(path.dirname(shop.calls('open')[0].roots[0])), false);
});

test('an interrupted run removes its sandboxes and says it was', { skip }, () => {
	for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP']) {
		shop.scenario({ signal, delayMs: 2000 });
		const { status, said } = run();
		assert.equal(status, 130, `${signal}\n${said}`);
		assert.equal(fs.existsSync(path.dirname(shop.calls('open')[0].roots[0])), false, signal);
	}
});

test('a Go module needs no copy of the tree', { skip }, () => {
	shop.scenario({ judgeMutant: true }, [{ lane: 'go', mutate: ['a.lua'] }]);
	const { status, said } = run();
	assert.equal(status, 0, said);
	assert.deepEqual(shop.calls('open')[0].roots, []);
});
