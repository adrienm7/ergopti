// tools/mutation/ahk-tree.cjs

/**
 * ==============================================================================
 * MODULE: Driver Tree Guard
 * DESCRIPTION:
 * Puts back the driver files a mutant deleted or rewrote in its worker's copy.
 *
 * FEATURES & RATIONALE:
 * 1. A mutant of code that deletes, moves or writes files can do it to the
 *    copy the next mutants are judged in. Every one of them would then fail
 *    for want of a file and count as killed.
 * 2. Each run is followed by a look at the size and date of every file, which
 *    costs a few milliseconds; only a changed file is copied again.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** What tells a file apart from an altered one, or null when it is missing. */
function markOf(file) {
	const stat = fs.lstatSync(file, { throwIfNoEntry: false });
	return stat ? `${stat.size} ${stat.mtimeMs}` : null;
}

/** Watches the same files in every worker's copy. */
class TreeGuard {
	/**
	 * @param {string} origin The untouched checkout.
	 * @param {string[]} roots One copy per worker, all whole at this moment.
	 * @param {string[]} files Repository-relative paths.
	 */
	constructor(origin, roots, files) {
		this.origin = origin;
		this.roots = roots;
		this.files = files;
		this.marks = roots.map(
			(root) => new Map(files.map((file) => [file, markOf(path.join(root, file))]))
		);
	}

	/**
	 * Writes the text of some files: a mutant, or the source again.
	 * @param {number} worker Whose copy.
	 * @param {string[]} files The source and its mounts.
	 * @param {string} text Their new content.
	 */
	write(worker, files, text) {
		for (const file of files) {
			const target = path.join(this.roots[worker], file);
			fs.mkdirSync(path.dirname(target), { recursive: true });
			fs.writeFileSync(target, text);
			if (this.marks[worker].has(file)) this.marks[worker].set(file, markOf(target));
		}
	}

	/**
	 * Copies again every file that changed since it was last written.
	 * @param {number} worker Whose copy.
	 * @returns {string[]} The files put back.
	 */
	mend(worker) {
		const marks = this.marks[worker];
		const changed = this.files.filter(
			(file) => markOf(path.join(this.roots[worker], file)) !== marks.get(file)
		);
		for (const file of changed) {
			const target = path.join(this.roots[worker], file);
			fs.rmSync(target, { recursive: true, force: true });
			fs.mkdirSync(path.dirname(target), { recursive: true });
			fs.copyFileSync(path.join(this.origin, file), target);
			marks.set(file, markOf(target));
		}
		return changed;
	}
}

module.exports = { TreeGuard };
