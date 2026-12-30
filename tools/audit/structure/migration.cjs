// tools/audit/structure/migration.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Migration Data
 * DESCRIPTION:
 * Reads the tables of one migration from docs/design/structure-plan/<date>/:
 * rules.json, the vocabulary that gives each file its feature folder, and
 * edits.json, the exact edits no rule can compute. The tools beside this file
 * hold the method, the data files hold what one rearrangement decided.
 *
 * FEATURES & RATIONALE:
 * 1. JSON has no regular expression: { "regex": "^menu_", "flags": "g" } is
 *    turned into one here, so no reader has to.
 * 2. Two files, because a step treats them apart: it follows the runtime sites
 *    rules.json names into their new folders, and leaves edits.json, a record of
 *    the text to replace, as it was written.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

// The migration the tools apply.
const CURRENT = '2026-11';
const FOLDER = repoPaths.abs('docs', 'design', 'structure-plan', CURRENT);

/** Turns each { regex, flags } object of the data into a regular expression. */
function revive(_key, value) {
	return typeof value?.regex === 'string' ? new RegExp(value.regex, value.flags) : value;
}

/**
 * Reads one table file of the migration.
 * @param {string} name "rules" or "edits".
 * @param {string} [folder] The migration's folder.
 * @returns {object} Its tables, by name.
 */
function readTables(name, folder = FOLDER) {
	return JSON.parse(fs.readFileSync(path.join(folder, `${name}.json`), 'utf8'), revive);
}

module.exports = { readTables };
