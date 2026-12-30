// tools/test/mutation/tools/mutation-lanes/lib/harness-tree.js

/**
 * ==============================================================================
 * MODULE: A Harness Beside What It Loads
 * DESCRIPTION:
 * Copies one harness of the mutation modules in a tree of its own, and runs it as
 * Stryker does: with real child processes, or with processes that answer at once
 * what a test plans and are listed as they were asked for.
 * ==============================================================================
 */

import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import repoPaths from '../../../../../lib/repo-paths.cjs';
import { write } from './repository.js';

const MODULES = fileURLToPath(new URL('../../../../../mutation/modules/', import.meta.url));
const LIMIT_MS = 60000;
export const MODULES_REL = repoPaths.rel('tools', 'mutation/modules');
export const REPO_PATHS = repoPaths.rel('tools.lib', 'repo-paths.cjs');
/** A path resolver whose folders have the names of their ids. */
export const PATHS = `const path = require('node:path');
exports.REPO_ROOT = path.resolve(__dirname, '../..');
exports.rel = (id, ...parts) => [id, ...parts].join('/');
exports.abs = (...parts) => path.join(exports.REPO_ROOT, ...parts);
`;

/** Loaded first: the child processes a harness asks for take the time and give the end planned. */
const PLANNED = `const fs = require('node:fs');
const path = require('node:path');
const plan = JSON.parse(process.env.PLAN);
let clock = 1000;
Date.now = () => clock;
performance.now = () => clock;
require('node:child_process').spawnSync = (program, args, { env, ...options }) => {
	const name = path.basename(args.at(-1));
	const { ms = 1, reached, ...end } = plan[name].length > 1 ? plan[name].shift() : plan[name][0];
	clock += ms;
	const { MUTATION_COVERAGE, ANALYZER_SCORES_COVERAGE, SITE_TRACE_FOLDER } = env ?? {};
	const folder = SITE_TRACE_FOLDER && path.join(SITE_TRACE_FOLDER, 'one.json');
	const told = MUTATION_COVERAGE ?? ANALYZER_SCORES_COVERAGE ?? folder;
	if (reached !== undefined) fs.writeFileSync(told, reached);
	const { NODE_TEST_CONTEXT: context, NODE_OPTIONS: node } = env ?? {};
	const asked = { name, args, options, told, context, node };
	fs.appendFileSync(process.env.ASKED, JSON.stringify(asked) + '\\n');
	return { status: 0, signal: null, stdout: '', stderr: '', ...end };
};
require('node:module').syncBuiltinESMExports();
`;

/** Gives some work a tree holding one harness in the mutation modules folder, with these files around. */
export function inTree(harness, files, body) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-harnesses-')));
	try {
		write(base, files);
		const copy = path.join(base, MODULES_REL, harness);
		write(base, {
			[`${MODULES_REL}/${harness}`]: fs.readFileSync(path.join(MODULES, harness), 'utf8'),
			'planned.cjs': PLANNED
		});
		const start = (options, args, extra) => {
			const env = { ...process.env, ...extra };
			if (!('NODE_TEST_CONTEXT' in extra)) delete env.NODE_TEST_CONTEXT;
			if (!('__STRYKER_ACTIVE_MUTANT__' in extra)) delete env.__STRYKER_ACTIVE_MUTANT__;
			return spawnSync(process.execPath, [...options, copy, ...args], {
				cwd: base,
				encoding: 'utf8',
				env,
				timeout: LIMIT_MS
			});
		};
		const run = (args = [], extra = {}) => start([], args, extra);
		/** Runs it with planned processes: `{ '<test file>': [its ends, the last one for good] }`. */
		const planned = (plan, extra = {}, args = []) => {
			const ASKED = path.join(base, 'asked.log');
			fs.writeFileSync(ASKED, '');
			const options = ['--require', path.join(base, 'planned.cjs')];
			const done = start(options, args, { ...extra, ASKED, PLAN: JSON.stringify(plan) });
			const asked = fs.readFileSync(ASKED, 'utf8').split('\n').filter(Boolean);
			return { ...done, asked: asked.map((line) => JSON.parse(line)) };
		};
		return body({ base, copy, run, planned });
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}
