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
 * 2. A script executed by a process where the module hook never saw it (read
 *    and evaluated, or started without the environment) is marked: its mutant
 *    must be written to the disk to be seen.
 * 3. A sandbox may compile a script with a line of its own at the end. V8 then
 *    reports a longer text, whose first ranges are still the script's.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { fileURLToPath } = require('node:url');

const PROCESS_ID = /^coverage-(\d+)-/;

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

/** Finds the repository file an executed script is, with its length, or null. */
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
	return (script, length) => {
		const candidates = byName.get(path.basename(script)) || [];
		const own = candidates.find((file) => path.join(root, file) === script);
		const owner = own || candidates.find((file) => script.endsWith(`${path.sep}${file}`));
		return owner && length >= lengthOf(owner) ? { file: owner, length: lengthOf(owner) } : null;
	};
}

/** The rows « process, script » the module hook wrote. */
function hookedScripts(log) {
	return new Set(fs.existsSync(log) ? fs.readFileSync(log, 'utf8').split('\n') : []);
}

/** The scripts one process executed, as V8 reports them. */
function scriptsOf(file) {
	fs.chmodSync(file, 0o600);
	return JSON.parse(fs.readFileSync(file, 'utf8')).result.filter(({ url }) =>
		url.startsWith('file:')
	);
}

/**
 * Reads the coverage of one check.
 * @param {{folder: string, log: string, owner: Function}} options The V8 folder, the hook's log and the owner finder.
 * @returns {Record<string, {ranges: number[][], disk: boolean}>} By repository path.
 */
function readNodeCoverage({ folder, log, owner }) {
	const found = new Map();
	const hooked = hookedScripts(log);
	if (!fs.existsSync(folder)) return {};
	// A check that tightens its umask leaves reports its owner cannot read.
	fs.chmodSync(folder, 0o700);
	for (const name of fs.readdirSync(folder)) {
		const [, id] = PROCESS_ID.exec(name);
		for (const { url, functions } of scriptsOf(path.join(folder, name))) {
			const script = owner(fileURLToPath(url), functions[0].ranges[0].endOffset);
			if (!script) continue;
			const { file, length } = script;
			const executed = new Uint8Array(length);
			paint(executed, functions);
			const entry = found.get(file) || { executed: new Uint8Array(length), disk: false };
			executed.forEach((value, index) => (entry.executed[index] |= value));
			entry.disk ||= !hooked.has(`${id}\t${url}`);
			found.set(file, entry);
		}
	}
	return Object.fromEntries(
		[...found].map(([file, { executed, disk }]) => [file, { ranges: intervals(executed), disk }])
	);
}

module.exports = { readNodeCoverage, scriptOwner };
