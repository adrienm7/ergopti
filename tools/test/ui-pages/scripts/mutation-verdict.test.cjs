// tools/test/ui-pages/scripts/mutation-verdict.test.cjs

/**
 * ==============================================================================
 * MODULE: ui-pages Mutation Verdict Test
 * DESCRIPTION:
 * The verdict fails on a survivor the list does not name, and on an entry no
 * survivor matches any more.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { judge } = require('../../../mutation/modules/ui-pages.check.cjs');

const mutant = (status, line, replacement) => ({
	status,
	mutatorName: 'ConditionalExpression',
	replacement,
	location: { start: { line, column: 1 } }
});
const report = (...mutants) => ({
	files: { '/x/_shared/ui/page/script.js': { source: 'a();\n\tif (b) c();\n', mutants } }
});
const entry = (replacement) => ({
	file: 'page/script.js',
	source: 'if (b) c();',
	mutator: 'ConditionalExpression',
	replacement,
	reason: 'r'
});

test('a listed survivor passes and a killed mutant asks nothing', () => {
	const reports = [report(mutant('Survived', 2, 'true'), mutant('Killed', 2, 'false'))];
	assert.deepEqual(judge(reports, [entry('true')]), { unlisted: [], stale: [] });
});

test('an unlisted survivor and an uncovered mutant fail', () => {
	const reports = [report(mutant('Survived', 2, 'true'), mutant('NoCoverage', 2, 'false'))];
	const { unlisted } = judge(reports, [entry('true')]);
	assert.deepEqual(
		unlisted.map((found) => found.replacement),
		['false']
	);
});

test('an entry whose mutant is killed now is stale, one of an unmeasured file is not', () => {
	const other = { ...entry('true'), file: 'other.js' };
	const { stale } = judge([report(mutant('Killed', 2, 'false'))], [entry('false'), other]);
	assert.deepEqual(stale, [entry('false')]);
});
