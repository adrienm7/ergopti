// tools/mutation/node-coverage.cjs

/**
 * ==============================================================================
 * MODULE: Coverage of the Node Mutation Lane
 * DESCRIPTION:
 * Reads what V8 recorded while a check ran (NODE_V8_COVERAGE): for each script
 * of the repository, the ranges the check and its child processes executed.
 *
 * FEATURES & RATIONALE:
 * 1. A script a check copied to a temporary folder counts as the repository's
 *    own when the name and the end of the path agree, unless it is shorter.
 * 2. A script a process evaluated more often than the module hook gave it was
 *    also read and evaluated (or started without the environment): its mutant
 *    must be written to the disk to be seen.
 * 3. The sandbox's own file evaluated from a shorter text (a loader that drops
 *    the first line) still counts. Its offsets no longer match the file, so
 *    the whole file counts as executed.
 * 4. A sandbox may compile a script with a line of its own at the end. V8 then
 *    reports a longer text, whose first ranges are still the script's.
 * 5. A process stopped while it wrote its report leaves it cut short. What it
 *    ran is then unknown, never nothing: the reading fails with a named error
 *    the lane can tell from its own faults.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { fileURLToPath } = require('node:url');

/** A V8 report that is no whole JSON text: what its process executed is unknown. */
class TruncatedCoverage extends Error {
	constructor(file, cause) {
		super(`truncated coverage report ${path.basename(file)} (${cause.message})`, { cause });
		this.name = 'TruncatedCoverage';
	}
}

/** Marks what one script's functions executed, inner ranges last. */
function paint(executed, functions) {
	for (const { ranges } of functions)
		for (const { startOffset, endOffset, count } of ranges)
			executed.fill(count > 0 ? 1 : 0, startOffset, endOffset);
}

/** The executed ranges, as [start, end[ pairs in order. */
function intervals(executed) {
	const found = [];
	for (let start = executed.indexOf(1); start !== -1; ) {
		const stop = executed.indexOf(0, start);
		found.push([start, stop === -1 ? executed.length : stop]);
		start = stop === -1 ? -1 : executed.indexOf(1, stop);
	}
	return found;
}

/**
 * Finds the repository file an executed script is, with its length, or null.
 * `whole` says the offsets of the report cannot be placed in the file.
 */
function scriptOwner(root, files) {
	const byName = new Map();
	for (const file of files) {
		const name = path.posix.basename(file);
		if (!byName.has(name)) byName.set(name, []);
		byName.get(name).push(file);
	}
	const lengths = new Map();
	const lengthOf = (file) => {
		if (!lengths.has(file))
			lengths.set(file, fs.readFileSync(path.join(root, file), 'utf8').length);
		return lengths.get(file);
	};
	return (name, length, sandbox) => {
		const candidates = byName.get(path.basename(name)) || [];
		let script = name;
		// A name from the repository says which file only when a single one ends with it.
		if (!path.isAbsolute(name)) {
			const named = candidates.filter((file) => file === name || file.endsWith(`/${name}`));
			if (named.length !== 1) return null;
			script = path.join(sandbox, named[0]);
		}
		const own = candidates.find((file) => path.join(root, file) === script);
		const owner = own || candidates.find((file) => script.endsWith(`${path.sep}${file}`));
		if (!owner) return null;
		const whole = length < lengthOf(owner);
		if (whole && script !== path.join(sandbox, owner)) return null;
		return { file: owner, length: lengthOf(owner), whole };
	};
}

const PROCESS_ID = /^coverage-(\d+)-/;
// A name that is no URL and names a script; `node:` and anonymous evaluations
// are no file of ours.
const SCRIPT_NAME = /^(?!node:|evalmachine\.).*\.[cm]?js$/;
// A file URL is kept whatever follows its path: « ?instance=1 » loads it anew.
const reported = (url) => url.startsWith('file:') || SCRIPT_NAME.test(url);

/** How often the module hook gave each « process, script » its source. */
function hookedLoads(log) {
	const loads = new Map();
	const rows = fs.existsSync(log) ? fs.readFileSync(log, 'utf8').split('\n') : [];
	for (const row of rows) loads.set(row, (loads.get(row) || 0) + 1);
	return loads;
}

/** The scripts one process executed, as V8 reports them. */
function scriptsOf(file) {
	fs.chmodSync(file, 0o600);
	const text = fs.readFileSync(file, 'utf8');
	let content;
	try {
		content = JSON.parse(text);
	} catch (error) {
		throw new TruncatedCoverage(file, error);
	}
	return content.result.filter(({ url }) => reported(url));
}

/**
 * The script a report names: a file URL for a loaded or `vm` script, and as it
 * was written for one a `sourceURL` comment or a bare `vm` name gives.
 */
const scriptName = (url) => (url.startsWith('file:') ? fileURLToPath(url) : url);

/** Adds what one report of a script executed to what is known of its file. */
function addExecution(found, { file, length, whole }, functions) {
	const executed = new Uint8Array(length);
	if (whole) executed.fill(1);
	else paint(executed, functions);
	const entry = found.get(file) || {
		executed: new Uint8Array(length),
		whole: false,
		runs: new Map()
	};
	executed.forEach((value, index) => (entry.executed[index] |= value));
	entry.whole ||= whole;
	found.set(file, entry);
	return entry;
}

/**
 * Reads the coverage of one check.
 * @param {{folder: string, log: string, owner: Function, root: string}} options The V8 folder, the hook's log, the owner finder and the sandbox the check ran in.
 * @returns {Record<string, {ranges: number[][], disk: boolean, loaded: boolean}>} By repository path: `disk` when the hook did not give every evaluation, `loaded` when it gave any.
 * @throws {TruncatedCoverage} When a report is cut short.
 */
function readNodeCoverage({ folder, log, owner, root }) {
	const found = new Map();
	if (!fs.existsSync(folder)) return {};
	const loads = hookedLoads(log);
	// V8 reports resolved paths, and the temporary folder can be behind a link.
	const sandbox = fs.realpathSync(root);
	// A check that tightens its umask leaves reports its owner cannot read.
	fs.chmodSync(folder, 0o700);
	for (const name of fs.readdirSync(folder)) {
		const [, id] = PROCESS_ID.exec(name);
		for (const { url, functions } of scriptsOf(path.join(folder, name))) {
			const script = owner(scriptName(url), functions[0].ranges[0].endOffset, sandbox);
			if (!script) continue;
			const { runs } = addExecution(found, script, functions);
			const key = `${id}\t${url}`;
			runs.set(key, (runs.get(key) || 0) + 1);
		}
	}
	return Object.fromEntries(
		[...found].map(([file, { executed, whole, runs }]) => {
			const beyond = [...runs].some(([key, count]) => count > (loads.get(key) || 0));
			const loaded = [...runs.keys()].some((key) => loads.has(key));
			return [file, { ranges: intervals(executed), disk: whole || beyond, loaded }];
		})
	);
}

module.exports = { readNodeCoverage, scriptOwner, TruncatedCoverage };
