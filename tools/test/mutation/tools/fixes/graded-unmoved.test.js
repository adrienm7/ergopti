// tools/test/mutation/tools/fixes/graded-unmoved.test.js

/**
 * ==============================================================================
 * MODULE: Graded Ranking Unmoved Layout
 * DESCRIPTION:
 * A layout that keeps its rank is listed with « = » among the largest moves,
 * never « (−0) ».
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { load, tool, fakeProcess, fakeConsole } from '../lib/load-source.js';

test('the largest moves name an unmoved layout without a signed zero', () => {
	const E = {
		flatGrades: () => 'FLAT',
		prepareNgrams: (tables) => tables,
		libraryLayouts: () => [{ id: 'ergopti', name: 'Still' }],
		analyse: () => ({ layout: { id: 'ergopti', name: 'Still' } }),
		rank: (results) =>
			results.map((result) => ({ ...result, rank: 1, score: { total: 1, contributions: {} } }))
	};
	// Every script and table the tool reads exists, empty.
	const files = { readFileSync: () => '' };
	const values = { LAYOUT_ANALYSIS: E, LAYOUT_ANALYSIS_DATA: { weights: {} } };
	const vm = { createContext: () => {}, runInContext: (code) => values[code] ?? {} };
	const proc = fakeProcess({ argv: ['node', 'rank', '--corpora=one'] });
	load(tool('dev', 'measure/rank-graded-costs.cjs'), {
		process: proc,
		console: fakeConsole(),
		fakes: { fs: files, vm }
	});
	assert.match(proc.written.join(''), /Largest moves up: Still \(=\)\./);
});
