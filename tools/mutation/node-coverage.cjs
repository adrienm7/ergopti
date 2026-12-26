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
 * 2. The sandbox's own file evaluated from a shorter text (a loader that drops
 *    the first line) still counts. Its offsets no longer match the file, so
 *    the whole file counts as executed.
 * 3. A sandbox may compile a script with a line of its own at the end. V8 then
 *    reports a longer text, whose first ranges are still the script's.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { fileURLToPath } = require('node:url');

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
	return (script, length, sandbox) => {
		const candidates = byName.get(path.basename(script)) || [];
		const own = candidates.find((file) => path.join(root, file) === script);
		const owner = own || candidates.find((file) => script.endsWith(`${path.sep}${file}`));
		if (!owner) return null;
		const whole = length < lengthOf(owner);
		if (whole && script !== path.join(sandbox, owner)) return null;
		return { file: owner, length: lengthOf(owner), whole };
	};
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
 * @param {{folder: string, owner: Function, root: string}} options The V8 folder, the owner finder and the sandbox the check ran in.
 * @returns {Record<string, {ranges: number[][]}>} By repository path.
 */
function readNodeCoverage({ folder, owner, root }) {
	const found = new Map();
	if (!fs.existsSync(folder)) return {};
	// V8 reports resolved paths, and the temporary folder can be behind a link.
	const sandbox = fs.realpathSync(root);
	// A check that tightens its umask leaves reports its owner cannot read.
	fs.chmodSync(folder, 0o700);
	for (const name of fs.readdirSync(folder)) {
		for (const { url, functions } of scriptsOf(path.join(folder, name))) {
			const script = owner(fileURLToPath(url), functions[0].ranges[0].endOffset, sandbox);
			if (!script) continue;
			const { file, length, whole } = script;
			const executed = new Uint8Array(length);
			if (whole) executed.fill(1);
			else paint(executed, functions);
			const entry = found.get(file) || new Uint8Array(length);
			executed.forEach((value, index) => (entry[index] |= value));
			found.set(file, entry);
		}
	}
	return Object.fromEntries(
		[...found].map(([file, executed]) => [file, { ranges: intervals(executed) }])
	);
}

module.exports = { readNodeCoverage, scriptOwner };
