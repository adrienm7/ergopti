// tools/maintainer/renames/app-name-paths.cjs

/**
 * ==============================================================================
 * MODULE: Application Name Moves And Edits
 * DESCRIPTION:
 * What a step of rename-app-names.cjs does beside the occurrences it reads: the
 * files and folders it renames, and the edits written by hand in the rules file.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const rules = require('../../audit/product-name-rules.cjs');

/**
 * The new spelling of the name an occurrence starts with.
 * @param {string} segment The identifier from the hit to its end.
 * @param {[string, string][]} pairs What replacements() answers.
 * @returns {{from: string, to: string}}
 */
function renamed(segment, pairs) {
	const found = pairs.find(([from]) => segment.startsWith(from));
	if (!found) throw new Error(`"${segment}" starts with no spelling of the application.`);
	return { from: found[0], to: found[1] };
}

/** The one tracked file whose path ends as an edit says, wherever its folder is now. */
function editedFile(end, tracked) {
	const wanted = `/${rules.expandPath(end)}`;
	const files = tracked.filter((file) => `/${file}`.endsWith(wanted));
	if (files.length !== 1)
		throw new Error(`An edit names ${end}, which ${files.length} tracked files end with.`);
	return files[0];
}

/**
 * Makes the edits of the steps on the renamed texts; one made before is left alone.
 * @param {object[]} steps The steps of this run.
 * @param {{texts: Map<string, string>, originals: Map<string, string>, tracked: string[], root: string}} world
 */
function applyEdits(steps, { texts, originals, tracked, root }) {
	for (const edit of steps.flatMap((step) => step.edits || [])) {
		const file = editedFile(edit.file, tracked);
		if (!originals.has(file)) originals.set(file, fs.readFileSync(path.join(root, file), 'utf8'));
		const text = texts.get(file) ?? originals.get(file);
		const [before, after] = [edit.from, edit.to].map((part) => rules.expandNames(part));
		if (text.includes(after)) continue;
		const parts = text.split(before);
		if (parts.length !== 2)
			throw new Error(`${file} holds ${parts.length - 1} times the text of an edit: ${before}`);
		texts.set(file, parts.join(after));
	}
}

/**
 * The files and folders a step renames, from their path in the rules.
 * @returns {Map<string, string>} The new path of each one that exists.
 */
function pathMoves(steps, pairs, tracked, root) {
	const moves = new Map();
	for (const listed of steps.flatMap((step) => step.moves || [])) {
		const from = rules.expandPath(listed);
		if (!tracked.some((file) => file === from || file.startsWith(`${from}/`))) continue;
		const base = path.posix.basename(from);
		const { from: old, to } = renamed(base, pairs);
		const target = path.posix.join(path.posix.dirname(from), to + base.slice(old.length));
		if (fs.existsSync(path.join(root, target)))
			throw new Error(`${from} and ${target} both exist: one of them must go first.`);
		moves.set(from, target);
	}
	return moves;
}

module.exports = { applyEdits, pathMoves, renamed };
