// src/verdict.cjs

/**
 * ==============================================================================
 * MODULE: Whose Red It Is
 * DESCRIPTION:
 * Decides which red results a change introduced. A red is, in order: of the host when
 * what it declares to need is missing here, passed alone when it passes run again by
 * itself, pre-existing when it is also red on the base, and otherwise blocking.
 *
 * FEATURES & RATIONALE:
 * 1. Every class comes from an execution or an explicit probe. No error text is read
 *    and nothing is called unstable.
 * 2. A check the base does not have cannot be pre-existing: its red blocks.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { isolatedGitEnvironment } = require('./git_environment.cjs');

/**
 * Splits red results into the classes of this module.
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
			env: isolatedGitEnvironment()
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

/**
 * Reads the check ids of the timing journals a run writes, one
 * for each runner. A check that started and has no result was interrupted and
 * counts as red. One that never started has no row at all: only a run that wrote
 * its last row (`complete`) says something about every check it was given.
 * @param {string} directory Folder that holds the journals, at any depth.
 * @returns {{red: string[], passed: string[], complete: boolean}} Check ids by
 *   outcome, and whether every runner reached its end.
 */
function checksFromJournals(directory) {
	const [seen, passed, failed] = [new Set(), new Set(), new Set()];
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
			if (row.check_id) seen.add(row.check_id);
			if (row.type === 'result') (row.status === 'PASS' ? passed : failed).add(row.check_id);
		}
	}
	// A red outlives any other row of its check.
	const isGreen = (id) => passed.has(id) && !failed.has(id);
	return {
		red: [...seen].filter((id) => !isGreen(id)),
		passed: [...seen].filter(isGreen),
		complete: ended.length > 0 && !ended.includes(false)
	};
}

module.exports = { checksFromJournals, classifyFailures, describeVerdict, watchTrackedFiles };
