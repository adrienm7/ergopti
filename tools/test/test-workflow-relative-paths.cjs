// tools/test/test-workflow-relative-paths.cjs

/**
 * ==============================================================================
 * MODULE: Relative Paths of the Workflow Steps
 * DESCRIPTION:
 * A workflow step runs in its working directory, often a driver's folder, and
 * climbs back to the repository folder by folder. Nothing on a developer machine
 * runs these lines, so a folder that moves one level deeper breaks them all in
 * CI at once: the rehearsal of the app split left 319 such paths wrong while
 * every local gate passed.
 *
 * FEATURES & RATIONALE:
 * 1. Every upward path a step's script names must exist from the step's own
 *    working directory (the step's, else the job's, else the workflow's).
 * 2. A search pattern (`../common/?.lua`) and a path that follows a variable
 *    are left out: their start is not known here.
 * 3. A scan that finds no path at all fails, so it cannot pass on nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const yaml = require('yaml');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
// An upward path at the start of a shell word: nothing glued before it, and no
// `?` search placeholder later in the same word.
const UPWARD = /(?<![\w./}"$;:-])((?:\.\.\/)+[\w.-]+(?:\/[\w.-]+)*)(?![^\s"';]*\?)/g;

// A comment line may describe a layout: it opens no file.
const COMMENT = /^\s*#.*$/gm;

/**
 * The working directory a level of the workflow sets for its scripts.
 * @param {object|undefined} level A workflow or a job.
 * @returns {string|undefined}
 */
const defaultDirectory = (level) => level?.defaults?.run?.['working-directory'];

/**
 * The upward paths of every step of a workflow or composite action.
 * @param {string} text The YAML source.
 * @returns {Array<{step: string, directory: string, target: string}>}
 */
function upwardPaths(text) {
	const document = yaml.parse(text);
	const groups = document.jobs
		? Object.entries(document.jobs).map(([name, job]) => [name, job, job.steps])
		: [['action', undefined, document.runs?.steps]];
	const found = [];
	for (const [name, job, steps] of groups)
		for (const step of steps || []) {
			const directory = String(
				step['working-directory'] ?? defaultDirectory(job) ?? defaultDirectory(document) ?? '.'
			);
			// A directory computed at run time cannot be resolved here.
			if (directory.includes('$')) continue;
			for (const match of String(step.run ?? '')
				.replace(COMMENT, '')
				.matchAll(UPWARD))
				found.push({
					step: `${name} / ${step.name ?? step.id ?? '?'}`,
					directory,
					target: match[1]
				});
		}
	return found;
}

/**
 * The paths of a workflow that do not exist from their working directory.
 * @param {string} text The YAML source.
 * @param {(relative: string) => boolean} exists Whether a repository path exists.
 * @returns {string[]} One line per broken path.
 */
function brokenPaths(text, exists) {
	return upwardPaths(text)
		.filter(({ directory, target }) => !exists(path.posix.join(directory, target)))
		.map(({ step, directory, target }) => `${step}: ${target} from ${directory}`);
}

// ===== 1. The rule itself =====

/** `count` parent folders, as a step spells them. */
const up = (count) => Array(count).fill('..').join('/');
const planted = (directory, script) =>
	yaml.stringify({
		jobs: { unit: { steps: [{ name: 'run', 'working-directory': directory, run: script }] } }
	});
const tree = new Set(['kit/a.cjs']);
const inTree = (relative) => tree.has(relative);
assert.deepEqual(brokenPaths(planted('app/linux', `node ${up(2)}/kit/a.cjs --x`), inTree), []);
assert.deepEqual(
	brokenPaths(planted('app/src/linux', `mode="$(node ${up(2)}/kit/a.cjs)"`), inTree),
	[`unit / run: ${up(2)}/kit/a.cjs from app/src/linux`],
	'a folder one level deeper breaks the path'
);
assert.deepEqual(
	brokenPaths(planted('app/linux', 'LUA_PATH="./?.lua;../shared/?.lua" lua "$D/../b.lua"'), inTree),
	[],
	'a search pattern and a path after a variable are left out'
);
assert.deepEqual(brokenPaths(planted('.', '# beside ../shared\necho ok'), inTree), []);

// ===== 2. Every workflow and composite action =====

const sources = gitPaths(ROOT, ['ls-files', '-z', '--', '.github']).filter((file) =>
	/\.ya?ml$/.test(file)
);
const broken = [];
let checked = 0;
for (const file of sources) {
	const text = readSpelled(path.join(ROOT, file));
	checked += upwardPaths(text).length;
	broken.push(
		...brokenPaths(text, (relative) => fs.existsSync(path.join(ROOT, relative))).map(
			(line) => `${file}: ${line}`
		)
	);
}
assert.ok(checked > 0, 'no upward path found in the workflows: the scan no longer reads them');
assert.deepEqual(broken, [], 'workflow steps name paths that do not exist from where they run');

console.log(`\x1b[32m[OK] ${checked} upward path(s) of the workflow steps resolve.\x1b[0m`);
