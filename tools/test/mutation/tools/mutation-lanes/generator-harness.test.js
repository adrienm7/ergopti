// tools/test/mutation/tools/mutation-lanes/generator-harness.test.js

/**
 * ==============================================================================
 * MODULE: Generator Harness Verdicts
 * DESCRIPTION:
 * Stryker reads the harness's status: 0 says the mutant survived. A suite that
 * fails, or that a mutant cuts short, must therefore end non-zero.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { write } from './lib/repository.js';

const HARNESS = fileURLToPath(
	new URL('../../../../mutation/modules/generator.harness.cjs', import.meta.url)
);
const MODULES_REL = repoPaths.rel('tools', 'mutation/modules');
const UNIT = 'generator/tests/common/unit';
const PASSING = "require('node:test')('passes', () => {});\n";
const FAILING = "require('node:test')('fails', () => { throw new Error('seen'); });\n";

/** The harness over a tree of these test files; returns its status and output. */
function harness(tests, ...source) {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-harness-'));
	try {
		write(base, {
			[repoPaths.rel('tools.lib', 'repo-paths.cjs')]:
				"exports.abs = (...parts) => require('node:path').resolve(__dirname, '../..', ...parts);\n",
			[`${MODULES_REL}/generator.harness.cjs`]: fs.readFileSync(HARNESS, 'utf8'),
			[`${UNIT}/.keep`]: '',
			...Object.fromEntries(Object.entries(tests).map(([name, text]) => [`${UNIT}/${name}`, text]))
		});
		const env = { ...process.env };
		delete env.NODE_TEST_CONTEXT;
		return spawnSync(
			process.execPath,
			[path.join(base, MODULES_REL, 'generator.harness.cjs'), ...source],
			{ encoding: 'utf8', env, timeout: 30000 }
		);
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

test('a suite that passes ends at zero', () => {
	assert.equal(harness({ 'a.test.cjs': PASSING }).status, 0);
});

test('a failing test, or a file that does not load, ends non-zero and says which', () => {
	const failed = harness({ 'a.test.cjs': PASSING, 'b.test.cjs': FAILING });
	assert.equal(failed.status, 1);
	assert.match(failed.stderr, /fails: seen/);
	assert.notEqual(harness({ 'a.test.cjs': "throw new Error('load');\n" }).status, 0);
});

test('a suite cut short by an exit is no pass', () => {
	const exits = harness({ 'a.test.cjs': 'process.exit(0);\n', 'b.test.cjs': FAILING });
	assert.notEqual(exits.status, 0);
	const inside = "require('node:test')('ends', () => process.exit(0));\n";
	assert.notEqual(harness({ 'a.test.cjs': PASSING, 'b.test.cjs': inside }).status, 0);
});

test('the tests named after the mutated source run first', () => {
	const mark = (name) =>
		`require('node:test')('${name}', () => { throw new Error('${name}'); });\n`;
	const tests = { 'a.test.cjs': mark('other'), 'klc-x.test.cjs': mark('klc') };
	assert.match(harness(tests, 'windows-keyboard-layout.cjs').stderr, /^klc:/);
	assert.match(harness(tests, 'klc.cjs').stderr, /^klc:/);
	assert.match(harness(tests, 'none.js').stderr, /^other:/);
	assert.match(harness(tests).stderr, /^other:/);
	assert.match(harness(tests, '').stderr, /^other:/);
	const entry = { 'a.test.cjs': mark('other'), 'entry-x.test.cjs': mark('entry') };
	assert.match(harness(entry, 'index.js').stderr, /^entry:/);
});

test('a harness that finds no test file fails', () => {
	const found = harness({});
	assert.notEqual(found.status, 0);
	assert.match(found.stderr, /no test in /);
});

test('test files that register nothing are no pass either', () => {
	const silent = harness({ 'a.test.cjs': '' });
	assert.notEqual(silent.status, 0);
	assert.match(silent.stderr, /the harness ran no test/);
});
