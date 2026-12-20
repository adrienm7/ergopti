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
 *    red blocks. When a scoped file list mixes such new files with files
 *    the base has, the halves are judged apart (classifyNewFiles): the new
 *    files must pass alone, and only the base's own files can be pre-existing.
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
 * @returns {{environment: object[], passedAlone: string[], preExisting: string[], blocking: string[]}}
 */
function classifyFailures({ failed, requiresOf, missing, retry, baseline }) {
	const environment = [];
	const remaining = [];
	for (const id of failed) {
		const absent = missing(requiresOf(id));
		if (absent.length > 0) environment.push({ id, missing: absent });
		else remaining.push(id);
	}
	const stillRed = remaining.length > 0 && retry ? retry(remaining) : remaining;
	const passedAlone = remaining.filter((id) => !stillRed.includes(id));
	if (stillRed.length === 0) return { environment, passedAlone, preExisting: [], blocking: [] };
	const base = baseline(stillRed);
	const redOnBase = new Set(base.failed.filter((id) => !base.unknown.includes(id)));
	return {
		environment,
		passedAlone,
		preExisting: stillRed.filter((id) => redOnBase.has(id)),
		blocking: stillRed.filter((id) => !redOnBase.has(id))
	};
}

/**
 * Judges a red file-scoped gate whose file list holds files the base lacks.
 * The new files run alone on the change and must pass. The files the base
 * has run alone on the change; still red there, they run on the base, where
 * red is pre-existing and green (or a base that cannot run them) blocks. Two
 * halves that pass apart while the whole run was red fail only together,
 * which the change introduced: that blocks.
 * @param {object} input Classification inputs.
 * @param {string} input.gate Gate name.
 * @param {string[]} input.files The scoped file list of the red run.
 * @param {string[]} input.newFiles Those the base lacks (non-empty).
 * @param {(files: string[]) => boolean} input.redAlone Runs files on the change; true when red.
 * @param {(files: string[]) => {failed: string[], unknown: string[]}} input.baseline Runs files on the base.
 * @returns {{environment: object[], passedAlone: string[], preExisting: string[], blocking: string[]}}
 */
function classifyNewFiles({ gate, files, newFiles, redAlone, baseline }) {
	if (newFiles.length === 0)
		throw new Error(`classifyNewFiles(${gate}) needs at least one new file`);
	const fresh = new Set(newFiles);
	const existing = files.filter((file) => !fresh.has(file));
	const verdict = (classes) => ({
		environment: [],
		passedAlone: [],
		preExisting: [],
		blocking: [],
		...classes
	});
	const newId = `${gate} (files the base lacks: ${newFiles.join(', ')})`;
	if (redAlone(newFiles)) return verdict({ blocking: [newId] });
	if (existing.length === 0 || !redAlone(existing))
		return verdict({ blocking: [`${gate} (red only when its files run together)`] });
	const existingId = `${gate} (files the base has)`;
	const base = baseline(existing);
	const redOnBase = base.unknown.length === 0 && base.failed.length > 0;
	return verdict({
		passedAlone: [newId],
		...(redOnBase ? { preExisting: [existingId] } : { blocking: [existingId] })
	});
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
 * Reads the red check ids from the timing journals run-js-suite.cjs writes
 * under RUNNER_TEMP. A check that started and has no result was interrupted
 * and counts as red.
 * @param {string} directory The RUNNER_TEMP given to the runner.
 * @returns {string[]} Red check ids.
 */
function redChecksFromJournals(directory) {
	const red = new Set();
	const walk = (folder) => {
		for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
			const full = path.join(folder, entry.name);
			if (entry.isDirectory()) walk(full);
			else if (entry.name === 'timings.ndjson') {
				const started = new Set();
				const finished = new Set();
				for (const line of fs.readFileSync(full, 'utf8').split('\n')) {
					if (!line.trim()) continue;
					const row = JSON.parse(line);
					if (row.type === 'start') started.add(row.check_id);
					if (row.type === 'result') {
						finished.add(row.check_id);
						if (row.status !== 'PASS') red.add(row.check_id);
					}
				}
				for (const id of started) if (!finished.has(id)) red.add(id);
			}
		}
	};
	if (fs.existsSync(directory)) walk(directory);
	return [...red];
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
		const result = spawnSync('git', args, { cwd, env, encoding: 'utf8', windowsHide: true });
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
	classifyFailures,
	classifyNewFiles,
	createBaseWorktree,
	describeVerdict,
	redChecksFromJournals
};
