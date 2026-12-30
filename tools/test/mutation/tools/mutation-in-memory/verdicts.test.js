// tools/test/mutation/tools/mutation-in-memory/verdicts.test.js

/**
 * ==============================================================================
 * MODULE: Verdicts of the In-Memory Measure
 * DESCRIPTION:
 * A mutant no test sees is never counted as killed, not even beside a test that
 * turns red by itself, and the shared processes say what new ones say.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { HEAD, measured } from './lib/small-lot.js';

/** What the tests of the small lot cannot see: all of it is in label(). */
const ALIVE = [
	'5\tcomparison\t>\t>=\t1',
	'5\tcondition\tcount > 0\ttrue\t1',
	'5\tnumber\t0\t1\t1',
	"5\tstring\t'none'\t''\t1"
].map((name) => `open: page.js\t${name}`);

for (const [how, options] of [
	['shared processes', { mode: 'memory' }],
	['shared processes, by groups from the first case on', { mode: 'memory', runs: [{ first: 1 }] }],
	['new processes', { mode: 'fresh' }]
]) {
	test(`every survivor is said to be open, judged by ${how}`, async () => {
		const [{ summaries }] = await measured(options);
		const [{ mutants, killed, equivalent, open, unjudged, wrong }] = summaries;
		assert.deepEqual(wrong.sort(), ALIVE);
		assert.deepEqual([equivalent, open, unjudged], [0, ALIVE.length, 0]);
		assert.equal(killed, mutants - ALIVE.length);
		assert.ok(killed > ALIVE.length);
	});
}

test('a red the process itself caused is looked at again, and said', async () => {
	const [{ logged }] = await measured();
	assert.ok(logged.some((line) => line.includes('not confirmed, tests/spoiled.test.cjs::')));
});

test('a source its tests evaluate once is refused where they cannot see it change', async () => {
	const once = `${HEAD}const kept = page();\ntest('kept', () => kept.greet('Ada'));\n`;
	const only = { 'page.test.cjs': once, 'spoiled.test.cjs': once };
	const [{ summaries }] = await measured({ mode: 'fresh', tests: only });
	assert.ok(summaries[0].open > 0);
	const blind = "require('node:test')('blind', () => {});\n";
	await assert.rejects(
		measured({ mode: 'fresh', tests: { 'page.test.cjs': blind, 'spoiled.test.cjs': blind } }),
		/its tests do not read the text served/
	);
});

test('tests red without a mutant judge nothing', async () => {
	const red = { 'red.test.cjs': `${HEAD}test('red', () => assert.fail('always'));\n` };
	for (const mode of ['memory', 'fresh'])
		await assert.rejects(measured({ mode, tests: red }), /red without a mutant/);
});

test('the kills replayed in new processes are all kills', async () => {
	const [{ replays }] = await measured({ runs: [{ replay: 5 }] });
	assert.deepEqual(replays, [{ file: 'page.js', replayed: 5, refuted: [] }]);
});
