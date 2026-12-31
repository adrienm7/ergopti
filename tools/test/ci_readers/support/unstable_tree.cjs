// tools/test/ci_readers/support/unstable_tree.cjs

/**
 * ==============================================================================
 * MODULE: Planted Tree Of The Unstable Test Detector
 * DESCRIPTION:
 * Gives find-unstable-tests.cjs a handful of test files, a baseline and a branch
 * instead of the checkout's thousands, in this process or, loaded with --require
 * and a tree in PLANTED_TREE, in a child.
 * ==============================================================================
 */

'use strict';

const childProcess = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../../../lib/repo-paths.cjs');

const DETECTOR = require.resolve('../../find-unstable-tests.cjs');
const LISTING = require.resolve('../../../lib/drivers/driver-files.cjs');
const DIFF = require.resolve('../../../lib/host/git-paths.cjs');
const BASELINE = path.join(path.dirname(DETECTOR), 'unstable-tests-baseline.json');
const BASE = 'c0ffee';

const inside = (prefixes) => (file) => prefixes.some((prefix) => file.startsWith(`${prefix}/`));

/** Whether Git was asked from the checkout, without the variables of a hook. */
const ownGit = (cwd, env) => cwd === REPO_ROOT && env.GIT_DIR === undefined;

/**
 * Plants a tree and loads the detector on it.
 * @param {{files: Record<string, string>, deleted?: string[], baseline?: object|null,
 *   changed?: string[]|null, moved?: string|null}} tree The new files Git does not know yet, those it lists and the disk
 *   lacks, the recorded counts, and what the branch changed, null without a known
 *   base, and the folder of tests that is no longer there.
 * @returns {{load: () => object, written: () => string|null, restore: () => void}}
 */
function plant({ files, deleted = [], baseline = null, changed = null, moved = null }) {
	const { existsSync, readFileSync, writeFileSync } = fs;
	const kept = { existsSync, readFileSync, writeFileSync };
	const { spawnSync } = childProcess;
	const cached = [DETECTOR, LISTING, DIFF].map((name) => [name, require.cache[name]]);
	let written = null;
	// The planted file of the detector's own name is none of its code.
	let loading = true;
	const textOf = (file) => {
		if (file === BASELINE) return baseline && JSON.stringify(baseline);
		if (loading && file === DETECTOR) return undefined;
		return files[path.relative(REPO_ROOT, String(file))];
	};
	fs.existsSync = (file) => {
		if (deleted.includes(path.relative(REPO_ROOT, String(file)))) return false;
		return file === BASELINE ? baseline !== null : Boolean(textOf(file)) || kept.existsSync(file);
	};
	fs.readFileSync = (file, encoding) => {
		const text = textOf(file);
		if (typeof text !== 'string') return kept.readFileSync(file, encoding);
		return encoding === 'utf8' ? text : Buffer.from(text);
	};
	fs.writeFileSync = (file, text, ...rest) => {
		if (file !== BASELINE) return kept.writeFileSync(file, text, ...rest);
		written = text;
	};
	childProcess.spawnSync = (command, args, { cwd, env, encoding }) => {
		const asked = [command, ...args].join(' ') === 'git merge-base --all origin/dev HEAD';
		if (changed === null || !asked || !ownGit(cwd, env)) return { status: 128, stdout: '' };
		return { status: 0, stdout: encoding === 'utf8' ? `${BASE}\n` : Buffer.from(BASE) };
	};
	const answer = (name, exports) => {
		require.cache[name] = { id: name, filename: name, loaded: true, exports };
	};
	answer(LISTING, {
		trackedUnder: (prefixes, { untracked = false } = {}) =>
			// Every folder of tests holds something: a file of no language is judged by none.
			(untracked
				? [
						...Object.keys(files),
						...deleted,
						...prefixes.filter((prefix) => prefix !== moved).map((prefix) => `${prefix}/any.txt`)
					]
				: []
			).filter(inside(prefixes))
	});
	answer(DIFF, {
		gitPaths: (root, args, { env }) => {
			if (!ownGit(root, env) || args.join(' ') !== `diff --name-only -z ${BASE}`)
				throw new Error(`no such answer of Git: ${args.join(' ')}`);
			return changed;
		}
	});
	const restore = () => {
		Object.assign(fs, kept);
		childProcess.spawnSync = spawnSync;
		for (const [name, module] of cached)
			if (module) require.cache[name] = module;
			else delete require.cache[name];
	};
	delete require.cache[DETECTOR];
	const load = () => {
		const detector = require(DETECTOR);
		loading = false;
		return detector;
	};
	return { load, written: () => written, restore };
}

if (process.env.PLANTED_TREE) plant(JSON.parse(process.env.PLANTED_TREE));

module.exports = { DETECTOR, plant };
