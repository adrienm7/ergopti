// src/selection.cjs

/**
 * ==============================================================================
 * MODULE: Checks That Read A File
 * DESCRIPTION:
 * Says which checks a changed file concerns although their source does not name it:
 * they read its whole folder, or load it through a module.
 *
 * FEATURES & RATIONALE:
 * 1. An entry is complete for the very source it was recorded from and while its
 *    folders exist. A check without a valid entry is judged by its source as well (it
 *    lists folders and names the extension): too many checks rather than too few.
 * 2. A file of a folder or a kind that did not exist then is judged by the sources as
 *    well: the record also lists the folders it knew, by extension.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { Coverage, isPattern, placeOf } = require('./coverage.cjs');

/**
 * @typedef {object} Repository
 * @property {string} root Its checkout.
 * @property {(entry: string) => string} expand Turns an entry into a path.
 */

// Calls that list a folder rather than open a known file.
const LISTS = /readdirSync|readdir\(|ls-files|'grep'|globSync|opendirSync|os\.walk|rglob|\.glob\(/;

/**
 * The hash an entry is recorded under: the check's own scripts. An edited helper keeps
 * the entries of the checks that load it, up to 24 for one file: they are picked by
 * name for that very push, where the guard refuses any read their entry leaves out.
 * @param {{source: string, depth: number}[]} sources Sources of a check.
 */
function sourceHash(sources) {
	const hash = createHash('sha256');
	for (const { source, depth } of sources) if (depth === 0) hash.update(source);
	return hash.digest('hex').slice(0, 16);
}

/** Whether a source lists folders and names files of an extension. */
function mayScan(text, extension) {
	return LISTS.test(text) && new RegExp(`['"\`.|(\\\\]${extension.slice(1)}\\b`).test(text);
}

/**
 * Whether an entry still says what its check reads.
 * @param {{source: string, scans: string[]}|undefined} entry
 * @param {{source: string, depth: number}[]} sources Sources of the check.
 * @param {Repository} repository
 * @returns {boolean}
 */
function isValid(entry, sources, { root, expand }) {
	return (
		entry !== undefined &&
		entry.source === sourceHash(sources) &&
		entry.scans
			.filter(isPattern)
			.every((scan) => fs.existsSync(path.join(root, expand(path.posix.dirname(scan)))))
	);
}

/** Every check of a record under the files and folders it reads. */
function readersOf(record, expand) {
	const readers = new Coverage(expand);
	for (const [id, { scans }] of Object.entries(record.checks))
		for (const scan of scans) readers.add(scan, id);
	return readers;
}

/**
 * A selection over one record. The planner asks about one file at a time, thousands
 * of times in its own test, so each check's sources are read and judged once.
 * @param {{checks: object, known: string[]}} record The entries by check id, and the
 *   folders that existed.
 * @param {Repository} repository
 * @returns {(checks: object[], files: string[], sourcesOf: Function) => string[]}
 */
function createSelection(record, repository) {
	const readers = readersOf(record, repository.expand);
	const known = new Set(record.known.map((place) => repository.expand(place)));

	const judged = new Map();
	const judge = (check, sourcesOf) => {
		if (!judged.has(check.id)) {
			const sources = sourcesOf(check);
			const text = sources.map(({ source }) => source).join('\n');
			const byExtension = new Map();
			judged.set(check.id, {
				valid: isValid(record.checks[check.id], sources, repository),
				mayScan: (extension) => {
					if (!byExtension.has(extension)) byExtension.set(extension, mayScan(text, extension));
					return byExtension.get(extension);
				}
			});
		}
		return judged.get(check.id);
	};

	return (checks, files, sourcesOf) => {
		const reading = new Set();
		const extensions = new Set();
		const unseen = new Set();
		for (const file of files) {
			for (const id of readers.ownersOf(file) ?? []) reading.add(id);
			const extension = path.posix.extname(file);
			if (!extension) continue;
			extensions.add(extension);
			if (!known.has(placeOf(file))) unseen.add(extension);
		}
		return checks
			.filter((check) => {
				if (reading.has(check.id)) return true;
				const { valid, mayScan: may } = judge(check, sourcesOf);
				return [...(valid ? unseen : extensions)].some(may);
			})
			.map((check) => check.id);
	};
}

module.exports = { createSelection, isValid, mayScan, readersOf, sourceHash };
