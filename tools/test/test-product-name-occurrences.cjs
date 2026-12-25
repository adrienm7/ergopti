// tools/test/test-product-name-occurrences.cjs

/**
 * ==============================================================================
 * MODULE: Product Name Inventory Test
 * DESCRIPTION:
 * Runs the product-name inventory (product-name-occurrences.cjs) over the tree,
 * and its self-test. Root cause it guards: nothing ran the inventory, so when
 * the path id « benchmarks » was retired (2026-12-19) two of its rules kept
 * naming it and every command of the tool crashed until 2026-12-24, while
 * TODO.md told people to measure the rename with it.
 * It checks that the tool answers, never how many occurrences are left: the
 * tool is a measurement, the gates on names are elsewhere.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.ROOT;
const TOOL = repoPaths.rel('tools', 'audit', 'product-name-occurrences.cjs');

/**
 * Runs the inventory from the repository root.
 * @param {...string} args Its arguments.
 * @returns {string} What it printed.
 */
function inventory(...args) {
	const run = spawnSync(process.execPath, [TOOL, ...args], { cwd: ROOT, encoding: 'utf8' });
	assert.equal(run.status, 0, `the inventory failed:\n${run.stderr}`);
	return run.stdout;
}

assert.match(inventory('--self-test'), /self-test: OK/);
const summary = inventory();
const total = Number(/^(\d+) occurrences in \d+ files\.$/m.exec(summary)?.[1]);
assert.ok(total > 0, `the inventory read no occurrence:\n${summary}`);
const counted = [...summary.matchAll(/^ {2}\w+: (\d+)$/gm)].reduce(
	(sum, [, count]) => sum + Number(count),
	0
);
assert.equal(counted, total, 'every occurrence is counted in exactly one class');
console.log(`product-name inventory: OK (${total} occurrences classified)`);
