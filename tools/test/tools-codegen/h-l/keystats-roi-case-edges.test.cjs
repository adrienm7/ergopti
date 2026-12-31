// tools/test/tools-codegen/h-l/keystats-roi-case-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows ROI Lowercase Projection Edge Tests
 * DESCRIPTION:
 * The ends of the scalar space (U+0000, U+E000, U+10FFFF), a case table with no
 * header above it, and the command line: what it prints when it writes, and
 * that loading the module runs nothing.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { spawnSync } = require('node:child_process');
const { sandbox } = require('../helpers/script-tree-lua.cjs');
const codegen = require('../../../codegen/metrics/codegen-keystats-roi-case.cjs');

const TABLE = 'return {}\n';

/** Scalars that lowercasing changes in this runtime: the census a profile states. */
const changed = Array.from({ length: 0x110000 }, (_, point) => String.fromCodePoint(point)).filter(
	(scalar) => scalar.toLowerCase() !== scalar
).length;

const profile = (ranges = [], retained = 0) => ({
	qualification: {
		node_version: process.version,
		unicode_version: process.versions.unicode,
		unicode_table_sha256: crypto.createHash('sha256').update(TABLE).digest('hex'),
		retained_scalars: retained,
		scalar_candidates: changed,
		ahk_version: '2.0.99',
		windows_version: '11',
		language: '040C'
	},
	retained_ranges: ranges,
	context_vectors: []
});

test('a case table starting on the second line is found', () => {
	const { vectors } = codegen.project(profile(), Buffer.from(`\n${TABLE}`));
	assert.equal(vectors.length, changed);
});

test('a well-formed range at either end of the scalars is judged on what was measured', () => {
	for (const point of [0, 0xe000, 0x10ffff])
		assert.throws(
			() => codegen.project(profile([[point, point]], 1), Buffer.from(`--- h\n${TABLE}`)),
			{ message: 'An unmeasured scalar entered the retained ranges.' },
			point.toString(16)
		);
});

test('loading the module runs nothing; running it reports what it verified', (t) => {
	const script = 'metrics/codegen-keystats-roi-case.cjs';
	const lua = `${repoPath('{metrics}')}/_generated/privacy/roi_case.lua`;
	const corpus = `${repoPath('{ergoptia.shared}')}/tests/corpus/keystats/_generated/roi_lowercase_vectors.json`;
	const box = sandbox(t, [script], {
		[`${repoPath('{ergoptia.shared}')}/metrics/data/keystats_roi_lowercase.json`]:
			JSON.stringify(profile()),
		[`${repoPath('{ergoptia.shared}')}/core/text/_generated/unicode_case_data.lua`]: `\n${TABLE}`,
		[lua]: 'stale',
		[corpus]: 'stale'
	});
	const module = box.abs(`${repoPath('{tools.codegen}')}/${script}`);
	const loaded = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(module)})`], {
		encoding: 'utf8'
	});
	assert.equal(loaded.status, 0, loaded.stderr);
	assert.equal(loaded.stdout, '');
	assert.equal(box.read(lua), 'stale');
	const run = box.run(script);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, '[OK] Trigger ROI casing matches the qualified Windows profile.\n');
});
