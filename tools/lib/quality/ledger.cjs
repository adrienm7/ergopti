// tools/lib/quality/ledger.cjs

/**
 * ==============================================================================
 * MODULE: Ratchet Ledgers
 * DESCRIPTION:
 * Reads and writes the JSON ledgers that hold a count per file. On disk a file is
 * named by the id of its folder, so a ledger spells no repository path and a moved
 * folder keeps its counts; a caller sees repository-relative paths.
 *
 * FEATURES & RATIONALE:
 * 1. Only keys are translated: a value or a comment is text, and stays as written.
 * 2. A key without a slash is a kind or a file of the root folder, never a folder
 *    that happens to share its name.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../repo-paths.cjs');

/** The same document with each key that is a path translated, at every level. */
function mapPaths(value, translate) {
	if (value === null || typeof value !== 'object' || Array.isArray(value)) return value;
	return Object.fromEntries(
		Object.entries(value).map(([key, child]) => [
			key.includes('/') ? translate(key) : key,
			mapPaths(child, translate)
		])
	);
}

/**
 * Reads a ledger.
 * @param {string} file Absolute path.
 * @returns {*} The document, its files named by repository-relative path.
 */
const readLedger = (file) => mapPaths(JSON.parse(fs.readFileSync(file, 'utf8')), repoPaths.expand);

/**
 * Writes a ledger, its files named by the id of their folder.
 * @param {string} file Absolute path.
 * @param {*} value The document, its files named by repository-relative path.
 */
function writeLedger(file, value) {
	const document = mapPaths(value, repoPaths.toTemplate);
	fs.writeFileSync(file, `${JSON.stringify(document, null, '\t')}\n`, 'utf8');
}

module.exports = { readLedger, writeLedger };
