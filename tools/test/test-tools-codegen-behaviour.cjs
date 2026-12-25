// tools/test/test-tools-codegen-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Codegen And Tool Behaviour
 * DESCRIPTION:
 * Runs the unit tests of tools/test/tools-codegen: what each generator and
 * repository tool writes from a given input, and what it refuses. They work on
 * throwaway trees and never write into the repository.
 *
 * USAGE: node tools/test/test-tools-codegen-behaviour.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const ROOT = path.join(__dirname, 'tools-codegen');
const files = fs
	.readdirSync(ROOT, { recursive: true })
	.filter((name) => name.endsWith('.test.cjs'))
	.sort()
	.map((name) => path.join(ROOT, name));
if (files.length === 0) throw new Error(`No test found under ${ROOT}.`);

const run = spawnSync(process.execPath, ['--test', '--test-reporter=dot', ...files], {
	stdio: 'inherit'
});
process.exit(run.status ?? 1);
