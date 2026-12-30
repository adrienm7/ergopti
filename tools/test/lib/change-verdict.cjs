// tools/test/lib/change-verdict.cjs

/**
 * ==============================================================================
 * MODULE: Change Verdict
 * DESCRIPTION:
 * Decides which red results a change introduced, so that verify-change (and
 * the pre-push hook through it) blocks on those only. A red is, in order:
 * "environment" when its declared host prerequisite is missing here,
 * "passed alone" when re-running it alone passes, "pre-existing" when it is
 * also red on the base of the change, and otherwise "blocking".
 *
 * FEATURES & RATIONALE:
 * 1. Every class comes from an execution or an explicit probe: a prerequisite
 *    probe, a second run, a run on the base commit. No error text is read and
 *    nothing is called flaky.
 * 2. A check or test file the base does not have cannot be pre-existing: its
 *    red blocks. The Lua suites are judged test by test (classifyLuaFiles):
 *    only the red files run again, and a red test the base shares never
 *    excuses another one, not even in the same file.
 * 3. The general part is the check runner's (verdict.cjs, base_checkout.cjs); here are
 *    the Lua suites, and where this repository keeps its temporary worktrees.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const Base = require('../../optitest/src/base_checkout.cjs');
const Verdict = require('../../optitest/src/verdict.cjs');
const { UNNAMED } = require('./lua-shards.cjs');

const { checksFromJournals, classifyFailures, describeVerdict, watchTrackedFiles } = Verdict;
// The ignored folder of the main checkout that holds temporary worktrees.
const PLACES = { folder: path.join('.claude', 'worktrees'), shared: ['node_modules'] };

/** The base of a change in a worktree of its own (base_checkout.cjs). */
const createBaseWorktree = (repoRoot, baseRef) =>
	Base.createBaseWorktree(repoRoot, baseRef, PLACES);

/** The red check ids of the timing journals of a folder. */
const redChecksFromJournals = (directory) => checksFromJournals(directory).red;

/**
 * What to ask the base about one red file: each failing test beside the files
 * it failed after. A test red alone is asked alone; one that failed only beside
 * its shard is asked after the same earlier files.
 * @param {{files: string[], names: Record<string, string[]>}} shard Its runner process.
 * @param {string} file The red file.
 * @param {string[]|undefined} alone Its failing tests when run alone.
 * @returns {{file: string, files: string[], names: string[], alone: boolean}[]}
 */
function luaQuestions(shard, file, alone) {
	const beside = shard.names?.[file] || [UNNAMED];
	const upTo = shard.files.slice(0, shard.files.indexOf(file) + 1);
	if (!alone) return [{ file, files: upTo, names: beside, alone: false }];
	const questions = [{ file, files: [file], names: alone, alone: true }];
	// A shard that died is explained by what the file does alone.
	const rest = beside.filter((name) => name !== UNNAMED && !alone.includes(name));
	if (rest.length > 0) questions.push({ file, files: upTo, names: rest, alone: false });
	return questions;
}

/**
 * Judges the red files of a Lua gate test by test. A failing test is
 * pre-existing only when the test of that name is red on the base in the same
 * conditions: another red test of its file never excuses it, and a test or file
 * the base lacks can never be pre-existing.
 * @param {object} input Classification inputs.
 * @param {{files: string[], red: string[], names: Record<string, string[]>}[]} input.shards
 *   Runner processes of the red run.
 * @param {(files: string[]) => Promise<Map<string, string[]>>} input.redAlone Runs each file
 *   alone on the change; answers the failing tests of the red ones.
 * @param {(questions: {files: string[], names: string[]}[]) => Promise<{red: string[], unknown: boolean}[]>} input.baseline
 *   Runs each list in one process on the base; answers which of the named tests
 *   of its last file are red there.
 * @returns {Promise<{environment: object[], passedAlone: string[], preExisting: string[], blocking: string[]}>}
 */
async function classifyLuaFiles({ shards, redAlone, baseline }) {
	const red = shards.flatMap((shard) => shard.red);
	if (red.length === 0) throw new Error('classifyLuaFiles needs at least one red file');
	const alone = await redAlone(red);
	const questions = shards.flatMap((shard) =>
		shard.red.flatMap((file) => luaQuestions(shard, file, alone.get(file)))
	);
	const answers = await baseline(questions);
	const verdict = { environment: [], passedAlone: [], preExisting: [], blocking: [] };
	const introduced = new Set();
	questions.forEach(({ file, names, alone: ranAlone }, index) => {
		const known = answers[index].unknown ? [] : answers[index].red;
		const added = names.filter((name) => !known.includes(name));
		if (added.length === 0) return;
		introduced.add(file);
		const where = ranAlone ? '' : ' (green alone, red after the files of its shard)';
		verdict.blocking.push(`${file}${where} — ${added.join('; ')}`);
	});
	verdict.preExisting.push(...red.filter((file) => !introduced.has(file)));
	return verdict;
}

module.exports = {
	checksFromJournals,
	classifyFailures,
	classifyLuaFiles,
	createBaseWorktree,
	describeVerdict,
	redChecksFromJournals,
	watchTrackedFiles
};
