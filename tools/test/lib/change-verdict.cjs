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
 * 3. The base runs in a temporary detached worktree, in the main checkout's
 *    ignored .claude/worktrees folder, with the isolated Git
 *    environment; its node_modules junction is removed with rmdir before the
 *    worktree, so removing the worktree cannot follow the link into the
 *    shared dependencies.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { isolatedGitEnv } = require('./isolated-git-env.cjs');
const { UNNAMED } = require('./lua-shards.cjs');

// The ignored folder of the main checkout that holds temporary worktrees.
const BASE_WORKTREE_FOLDER = path.join('.claude', 'worktrees');

// ==================================================
// ==================================================
// ======= 1/ Classification ========================
// ==================================================
// ==================================================

/**
 * Splits red results into the classes above.
 * @param {object} input Classification inputs.
 * @param {string[]} input.failed Red identities (check ids or gate names).
 * @param {(id: string) => string[]} input.requiresOf Declared prerequisites of one.
 * @param {(names: string[]) => {name: string, why: string}[]} input.missing Missing prerequisites.
 * @param {((ids: string[]) => string[])|null} input.retry Re-runs ids alone; returns the still red.
 * @param {(ids: string[]) => {failed: string[], unknown: string[]}} input.baseline Runs ids on the base.
 * @param {() => string[]} [input.changedFiles] Tracked files changed since the gates
 *   started (watchTrackedFiles): a pass on such a tree says nothing about the commit.
 * @returns {{environment: object[], passedAlone: string[], preExisting: string[], blocking: string[], changedFiles: string[]}}
 */
function classifyFailures({
	failed,
	requiresOf,
	missing,
	retry,
	baseline,
	changedFiles = () => []
}) {
	const environment = [];
	const remaining = [];
	for (const id of failed) {
		const absent = missing(requiresOf(id));
		if (absent.length > 0) environment.push({ id, missing: absent });
		else remaining.push(id);
	}
	let stillRed = remaining.length > 0 && retry ? retry(remaining) : remaining;
	const changed = stillRed.length < remaining.length ? changedFiles() : [];
	if (changed.length > 0) stillRed = remaining;
	const passedAlone = remaining.filter((id) => !stillRed.includes(id));
	if (stillRed.length === 0)
		return { environment, passedAlone, preExisting: [], blocking: [], changedFiles: changed };
	const base = baseline(stillRed);
	const redOnBase = new Set(base.failed.filter((id) => !base.unknown.includes(id)));
	return {
		environment,
		passedAlone,
		preExisting: stillRed.filter((id) => redOnBase.has(id)),
		blocking: stillRed.filter((id) => !redOnBase.has(id)),
		changedFiles: changed
	};
}

/**
 * Remembers the tracked files of a checkout. A check that regenerates a stale
 * file in place turns the red that reported it green when it runs again.
 * @param {string} root Checkout the gates run in.
 * @returns {() => string[]} Tracked files whose content changed since the call.
 */
function watchTrackedFiles(root) {
	const read = () => {
		const edited = spawnSync('git', ['diff', '--name-only', '--no-renames', '-z', 'HEAD', '--'], {
			cwd: root,
			encoding: 'utf8',
			env: isolatedGitEnv()
		});
		if (edited.status !== 0)
			throw new Error(`the tracked files of ${root} cannot be read: ${edited.stderr}`);
		return new Map(
			edited.stdout
				.split('\0')
				.filter(Boolean)
				.map((file) => {
					const full = path.join(root, file);
					return [file, fs.existsSync(full) ? fs.readFileSync(full, 'base64') : null];
				})
		);
	};
	const before = read();
	return () => {
		const now = read();
		return [...new Set([...before.keys(), ...now.keys()])].filter(
			(file) => before.get(file) !== now.get(file)
		);
	};
}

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

/**
 * Describes a verdict in one line per class.
 * @param {object} verdict classifyFailures result.
 * @returns {string[]} Report lines.
 */
function describeVerdict(verdict) {
	const lines = [];
	for (const item of verdict.environment)
		lines.push(
			`not run here (runs in CI): ${item.id} — ${item.missing.map((entry) => `${entry.name}: ${entry.why}`).join('; ')}`
		);
	if (verdict.changedFiles?.length > 0)
		lines.push(
			`a re-run proves nothing: tracked files changed during the run: ${verdict.changedFiles.join(', ')}`
		);
	if (verdict.passedAlone.length > 0)
		lines.push(`passed when re-run alone: ${verdict.passedAlone.join(', ')}`);
	if (verdict.preExisting.length > 0)
		lines.push(`pre-existing (also red on the base): ${verdict.preExisting.join(', ')}`);
	if (verdict.blocking.length > 0)
		lines.push(
			`introduced by this change (green or absent on the base): ${verdict.blocking.join(', ')}`
		);
	return lines;
}

// ==================================================
// ==================================================
// ======= 2/ JS suite journals =====================
// ==================================================
// ==================================================

/**
 * Reads the check ids of the timing journals run-js-suite.cjs writes under
 * RUNNER_TEMP. A check that started and has no result was interrupted and
 * counts as red. One that never started has no row at all: only a run that wrote
 * its last row (`complete`) says something about every check it was given.
 * @param {string} directory The RUNNER_TEMP given to the runner.
 * @returns {{red: string[], passed: string[], complete: boolean}} Check ids by
 *   outcome, and whether every runner reached its end.
 */
function checksFromJournals(directory) {
	const outcomes = new Map();
	const ended = [];
	for (const entry of fs.existsSync(directory)
		? fs.readdirSync(directory, { recursive: true, withFileTypes: true })
		: []) {
		if (!entry.isFile() || entry.name !== 'timings.ndjson') continue;
		ended.push(false);
		for (const line of fs
			.readFileSync(path.join(entry.parentPath, entry.name), 'utf8')
			.split('\n')) {
			if (!line.trim()) continue;
			const row = JSON.parse(line);
			if (row.type === 'complete') ended[ended.length - 1] = true;
			// A red outlives any other row of its check.
			if (row.type === 'start' && !outcomes.has(row.check_id)) outcomes.set(row.check_id, 'open');
			if (row.type === 'result' && outcomes.get(row.check_id) !== 'red')
				outcomes.set(row.check_id, row.status === 'PASS' ? 'passed' : 'red');
		}
	}
	const ids = [...outcomes.keys()];
	return {
		red: ids.filter((id) => outcomes.get(id) !== 'passed'),
		passed: ids.filter((id) => outcomes.get(id) === 'passed'),
		complete: ended.length > 0 && !ended.includes(false)
	};
}

/**
 * The red check ids of the timing journals.
 * @param {string} directory The RUNNER_TEMP given to the runner.
 * @returns {string[]} Red check ids.
 */
function redChecksFromJournals(directory) {
	return checksFromJournals(directory).red;
}

// ==================================================
// ==================================================
// ======= 3/ The base worktree =====================
// ==================================================
// ==================================================

/**
 * Checks the base of a change out into a temporary detached worktree that
 * shares the checkout's dependencies.
 * @param {string} repoRoot The checkout running verify-change.
 * @param {string} baseRef The base commit.
 * @returns {{root: string, dispose: () => void}} The worktree and its remover.
 */
function createBaseWorktree(repoRoot, baseRef) {
	const env = isolatedGitEnv();
	const git = (args, cwd = repoRoot) => {
		const result = spawnSync('git', args, {
			maxBuffer: 64 * 1024 * 1024,
			cwd,
			env,
			encoding: 'utf8',
			windowsHide: true
		});
		if (result.error || result.status !== 0)
			throw new Error(`git ${args.join(' ')} failed: ${result.error?.message || result.stderr}`);
		return result.stdout;
	};
	// Beside the checkouts, on the repository's own drive, in the ignored
	// worktree folder: the system temporary drive may lack room for a checkout.
	const common = git(['rev-parse', '--path-format=absolute', '--git-common-dir']).trim();
	const parent = path.join(path.dirname(common), BASE_WORKTREE_FOLDER);
	fs.mkdirSync(parent, { recursive: true });
	const root = fs.mkdtempSync(path.join(parent, 'verify-change-base-'));
	try {
		git(['worktree', 'add', '--detach', '--quiet', root, baseRef]);
	} catch (error) {
		fs.rmSync(root, { recursive: true, force: true });
		throw error;
	}
	const link = path.join(root, 'node_modules');
	const dependencies = path.join(repoRoot, 'node_modules');
	if (fs.existsSync(dependencies))
		fs.symlinkSync(
			fs.realpathSync(dependencies),
			link,
			process.platform === 'win32' ? 'junction' : 'dir'
		);
	const dispose = () => {
		if (fs.existsSync(link)) {
			// rmdir removes the link alone; a recursive removal would follow it.
			if (process.platform === 'win32')
				spawnSync('cmd', ['/c', 'rmdir', link], { windowsHide: true });
			else fs.unlinkSync(link);
		}
		if (fs.existsSync(link))
			throw new Error(`the base dependencies link ${link} could not be removed`);
		git(['worktree', 'remove', '--force', root]);
	};
	return { root, dispose };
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
