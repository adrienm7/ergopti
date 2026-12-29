// tools/test/mutation/tools/mutation-in-memory/kept.test.js

/**
 * ==============================================================================
 * MODULE: Kept Verdicts and Equivalents of the In-Memory Measure
 * DESCRIPTION:
 * A second run judges nothing again, a report judges nothing at all, and a list
 * of equivalents the tests contradict is an error.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { measured } from './lib/small-lot.js';

const row = (operator, original, replacement, line = 5) =>
	['page.js', line, operator, 1, original, replacement, 'a reason'].join('\t');

test('a second run keeps every verdict, « again » forgets them', async () => {
	const runs = [{ report: true }, {}, {}, { again: true }];
	const [reported, first, second, again] = await measured({ runs });
	assert.equal(reported.summaries[0].unjudged, reported.summaries[0].mutants);
	assert.deepEqual(reported.logged, []);
	assert.equal(first.summaries[0].unjudged, 0);
	assert.deepEqual(second.summaries, first.summaries);
	assert.deepEqual(second.logged, []);
	assert.ok(again.logged.length > 0);
	assert.equal(again.summaries[0].killed, first.summaries[0].killed);
});

test('a listed survivor is equivalent, a listed kill or an unknown mutant an error', async () => {
	const [{ summaries }] = await measured({
		equivalents: [
			row('number', '0', '1'),
			row('string', "'some'", "''"),
			row('number', '0', '1', 99)
		]
	});
	const [{ equivalent, open, wrong }] = summaries;
	assert.deepEqual([equivalent, open], [1, 3]);
	const listed = wrong.filter((line) => line.startsWith('listed'));
	assert.deepEqual(listed, [
		"listed as equivalent, killed: page.js\t5\tstring\t'some'\t''\t1",
		'listed as equivalent, no such mutant: page.js\t99\tnumber\t0\t1\t1'
	]);
});

test('an equivalent needs a reason, and is named once', async () => {
	const bare = row('number', '0', '1').replace('a reason', '');
	await assert.rejects(measured({ equivalents: [bare] }), /without a reason/);
	const twice = row('number', '0', '1');
	await assert.rejects(measured({ equivalents: [twice, twice] }), /listed twice/);
});

test('a sample judges that many mutants and leaves the others unjudged', async () => {
	const [{ summaries }] = await measured({ runs: [{ sample: 3 }] });
	assert.equal(summaries[0].unjudged, summaries[0].mutants - 3);
});
