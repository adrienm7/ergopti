// tools/mutation/modules/editor.harness.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Mutation Harness
 * DESCRIPTION:
 * The command Stryker runs for every mutant of the lot « editor »: each
 * test-editor-mutation-*.cjs file in its own process, stopping at the first
 * one that fails.
 *
 * FEATURES & RATIONALE:
 * 1. One process per file: each loads the package scripts into its own realm,
 *    and inherits the environment variable that selects the mutant.
 * 2. Found by name, so a new test cannot be left out; an empty selection fails
 *    rather than letting every mutant survive unnoticed.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../../lib/repo-paths.cjs');

const TESTS = repoPaths.abs('tools.test');
const files = fs
	.readdirSync(TESTS)
	.filter((name) => /^test-editor-mutation-.*\.cjs$/.test(name))
	.sort();
if (files.length === 0) throw new Error('no layout editor package test was found');

for (const name of files) {
	const result = spawnSync(process.execPath, [path.join(TESTS, name)], { stdio: 'inherit' });
	if (result.status !== 0) process.exit(1);
}
