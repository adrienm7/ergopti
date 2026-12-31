// tools/audit/structure/derive.cjs

/**
 * ==============================================================================
 * MODULE: Derived Pins
 * DESCRIPTION:
 * Computes the pins that are the identity of several sources, by path and content,
 * so no digest of one file. edits.cjs lists them. A step of the restructure plan and
 * every tool that moves a folder computes them before and after: a stale one
 * would stop the Windows builds, which no other system runs.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Edits = require('./edits.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

/**
 * The value of every derived pin (edits.cjs DERIVED_PINS) in the tree at
 * `root` as it stands, computed with that tree's own tools: the pre-step
 * value before the step, the post-step one after it. Before the step each
 * value must be the pin its holder holds.
 * @param {{root?: string, moves?: Map<string, string>, entries?: Array, pinned?: boolean}} [options]
 * @returns {Object<string, string>} Each holder, by its pre-step path, to its value.
 */
function deriveAll({
	root = repoPaths.REPO_ROOT,
	moves = new Map(),
	entries = Edits.DERIVED_PINS,
	pinned = false
} = {}) {
	const lib = (rel) => require(path.join(root, rel));
	const values = {};
	const at = (f) => path.join(root, moves.get(f) || f);
	// An entry names its files as the tree had them before the migration; an
	// earlier step may have moved them already. The plan moves each file once,
	// so the file is at its first place or at the last one the committed move
	// map gives (the plan run on a stepped tree no longer knows the first).
	let finals = null;
	const located = (first) => {
		const f = repoPaths.currentPath(first);
		if (fs.existsSync(at(f))) return f;
		const moveMap = repoPaths.rel('docs', 'design/structure-plan/move-map.tsv');
		finals ??= new Map(
			fs
				.readFileSync(path.join(root, moveMap), 'utf8')
				.split('\n')
				.map((line) => line.split('\t').map((f) => repoPaths.currentPath(f)))
		);
		const moved = finals.get(f);
		if (moved && fs.existsSync(at(moved))) return moved;
		throw new Error(`repin: derived pin names a missing file ${f}`);
	};
	for (const e of entries) {
		const file = located(e.file);
		const source = located(e.source);
		const holder = fs.readFileSync(at(file), 'utf8');
		const value = e.derive(fs.readFileSync(at(source), 'utf8'), holder, lib, at(source));
		if (!value) throw new Error(`repin: ${file} cannot be derived from ${source}`);
		if (pinned && !holder.includes(value))
			throw new Error(`repin: the derivation of ${file} no longer reproduces its pin`);
		// Keyed by the holder's place before the step, as the re-pin reads it.
		values[file] = value;
	}
	return values;
}

/**
 * Gives each derived pin its value after files moved.
 * @param {Record<string, string>} before What deriveAll gave before the move.
 * @param {{root: string, moves: Map<string, string>, entries?: Array}} options Each moved file, by
 *   its former path, and the pins to follow.
 * @returns {string[]} The holders, at their new place.
 */
function followDerived(before, { root, moves, entries = Edits.DERIVED_PINS }) {
	const target = (file) => moves.get(file) ?? file;
	for (const { file, settle } of entries) {
		if (!settle) continue;
		const holder = path.join(root, target(repoPaths.currentPath(file)));
		fs.writeFileSync(holder, settle(fs.readFileSync(holder, 'utf8')));
	}
	const after = deriveAll({ root, moves, entries });
	for (const [holder, value] of Object.entries(before)) {
		const now = path.join(root, target(holder));
		fs.writeFileSync(now, fs.readFileSync(now, 'utf8').replaceAll(value, after[holder]));
	}
	return Object.keys(before).map(target);
}

module.exports = { deriveAll, followDerived };
