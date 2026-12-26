// tools/test/mutation/tools/mutation/node-lane-served.test.js

/**
 * ==============================================================================
 * MODULE: Mutant Served to Evaluated Scripts
 * DESCRIPTION:
 * A check that reads a script and runs its text with vm never asks the module
 * loader for it. It must still be judged on the mutant, whatever else it does
 * with the same file and however it rewrites the text first.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { isolatedGitEnv } from '../../../lib/isolated-git-env.cjs';
import { openNodeLane } from '../../../../mutation/node-lane.cjs';
import { listNodeMutants } from '../../../../mutation/node-mutants.cjs';

const EVALUATE = `const vm = require('node:vm');
const file = require('node:path').resolve('sample/limit.cjs');
const text = require('node:fs').readFileSync(file, 'utf8');
const box = { module: { exports: 0 } };
`;

const SCRIPT = `#!/usr/bin/env node
module.exports = 4 + 1;
`;

/** Writes a committed repository and a copy of it without the Git folder. */
function repository(files) {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-node-served-'));
	const source = path.join(base, 'real');
	const copy = path.join(base, 'copy');
	for (const [file, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(source, file)), { recursive: true });
		fs.writeFileSync(path.join(source, file), text);
	}
	const git = (...args) =>
		execFileSync('git', args, { cwd: source, env: isolatedGitEnv(), stdio: 'ignore' });
	git('init', '-q');
	git('add', '-A');
	git('-c', 'user.name=a', '-c', 'user.email=a@example.com', 'commit', '-q', '-m', 'sample');
	fs.cpSync(source, copy, { recursive: true, filter: (name) => path.basename(name) !== '.git' });
	return { base, source, copy };
}

/** The verdict of each mutant of the sample script, judged by one check. */
async function verdicts(check) {
	const files = { 'sample/limit.cjs': SCRIPT, 'test-limit.cjs': check };
	const { base, source, copy } = repository(files);
	try {
		const entries = new Map();
		const lane = await openNodeLane({
			source,
			files: Object.keys(files),
			roots: [copy],
			checks: [{ name: 'limit', args: ['test-limit.cjs'], script: 'test-limit.cjs', seconds: 0 }],
			tests: () => true,
			mutated: ['sample/limit.cjs'],
			coverage: { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) },
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			}
		});
		const found = {};
		for (const listed of listNodeMutants(SCRIPT)) {
			const mutant = { ...listed, file: 'sample/limit.cjs', source: SCRIPT };
			mutant.paths = [mutant.file];
			const names = lane.select(mutant.paths, mutant);
			const { state } = names.length
				? await lane.judgeMutant(0, mutant, names)
				: { state: 'uncovered' };
			found[`${mutant.original} -> ${mutant.replacement}`] = state;
		}
		assert.equal(fs.readFileSync(path.join(copy, 'sample/limit.cjs'), 'utf8'), SCRIPT);
		return found;
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

const ALL_KILLED = { '4 -> 5': 'killed', '+ -> -': 'killed', '1 -> 2': 'killed' };

test('a script both required and evaluated by one check receives the mutant', async () => {
	const check = `require('./sample/limit.cjs');
${EVALUATE}vm.runInNewContext(text.replace(/^#!.*/, '//'.padEnd(19, '/')), box, { filename: file });
if (box.module.exports !== 5) process.exit(1);
`;
	assert.deepEqual(await verdicts(check), ALL_KILLED);
});

test('a script evaluated without its first line receives the mutant', async () => {
	const check = `${EVALUATE}vm.runInNewContext(text.replace(/^#!.*/, ''), box, { filename: file });
if (box.module.exports !== 5) process.exit(1);
`;
	assert.deepEqual(await verdicts(check), ALL_KILLED);
});
