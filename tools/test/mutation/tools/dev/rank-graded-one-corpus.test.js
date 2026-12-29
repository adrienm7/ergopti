// tools/test/mutation/tools/dev/rank-graded-one-corpus.test.js

/**
 * ==============================================================================
 * MODULE: Graded Costs Full Score List Tests
 * DESCRIPTION:
 * The shipped engine and one shipped corpus: --all lists every library layout
 * even when a single corpus was ranked.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';

const TOOL = repoPaths.abs('tools', 'dev', 'measure', 'rank-graded-costs.cjs');

test('--all lists every score of a single corpus', () => {
	const run = spawnSync(process.execPath, [TOOL, '--corpora=fr_don_quichotte', '--all'], {
		encoding: 'utf8',
		maxBuffer: 1 << 26
	});
	assert.equal(run.status, 0, run.stderr);
	const list = run.stdout.split('### Every layout score\n\n')[1].trim().split('\n');
	assert.equal(list[0], '| Layout | fr_don_quichotte flat → graded |');
	assert.ok(list.length > 3);
	for (const line of list.slice(2)) assert.match(line, /^\| .+ \| -?\d+\.\d → -?\d+\.\d \|$/);
});
