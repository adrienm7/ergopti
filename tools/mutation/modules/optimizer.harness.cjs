// tools/mutation/modules/optimizer.harness.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Harness of the « optimizer » Lot
 * DESCRIPTION:
 * The command optimizer.stryker.mjs runs. Without an active mutant it runs every
 * test file of the lot and notes which mutants each one reaches; with one, only
 * the files that reach it, until one fails. A mutant no test reaches survives.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');

const PRELOAD = path.join(__dirname, 'optimizer.preload.cjs');
// Beside the copy of the repository Stryker works in, which it removes at the end.
const REACHED = path.join(REPO_ROOT, 'optimizer-reached.json');
const TEST_GLOBS = [
	rel('optimizer', 'tests', '*', 'unit', '*.test.js'),
	rel('corpus', 'tests', 'common', 'unit', '*.test.js'),
	rel('packages', 'features', 'emulator', 'tests', 'web', '*', '*.test.js'),
	rel('tools.test', 'test-layout-optimizer-search.cjs')
];

/** Runs one test file; gives its exit code and what it printed. */
function run(file, env) {
	const flags = ['--experimental-strip-types', '--no-warnings', '--require', PRELOAD];
	const { NODE_TEST_CONTEXT: _, ...own } = process.env;
	return spawnSync(process.execPath, [...flags, file], {
		cwd: REPO_ROOT,
		encoding: 'utf8',
		env: { ...own, ...env }
	});
}

/** The dry run: every test green, and the mutants each file reaches. */
function measure() {
	const files = fs.globSync(TEST_GLOBS, { cwd: REPO_ROOT }).sort();
	if (files.length === 0) throw new Error('the optimizer lot has no test');
	const noted = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'optimizer-')), 'reached');
	const reached = {};
	for (const file of files) {
		const { status, stdout, stderr } = run(file, { MUTATION_COVERAGE: noted });
		if (status !== 0) throw new Error(`${file} fails without a mutant:\n${stdout}\n${stderr}`);
		for (const id of fs.readFileSync(noted, 'utf8').split(',').filter(Boolean))
			(reached[id] ||= []).push(file);
	}
	fs.rmSync(path.dirname(noted), { recursive: true });
	fs.writeFileSync(REACHED, JSON.stringify(reached));
}

const mutant = process.env.__STRYKER_ACTIVE_MUTANT__;
if (mutant === undefined) measure();
else {
	const files = JSON.parse(fs.readFileSync(REACHED, 'utf8'))[mutant] || [];
	if (files.some((file) => run(file, {}).status !== 0)) process.exitCode = 1;
}
