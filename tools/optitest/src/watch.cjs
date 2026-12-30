// src/watch.cjs

/**
 * ==============================================================================
 * MODULE: Watched Runs Of A Check
 * DESCRIPTION:
 * Makes a check and its Node children write which repository files they read, and
 * reads those lists back.
 *
 * FEATURES & RATIONALE:
 * 1. Node alone is seen: the record made under strace holds the other programs.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { variable } = require('./identity.cjs');

const WATCH = path.join(__dirname, 'read_watch.cjs').split(path.sep).join('/');
const FOLDER_VARIABLE = variable('READ_WATCH');
const ROOTS_VARIABLE = variable('READ_WATCH_ROOTS');

/**
 * The environment that makes a check and its Node children write what they read.
 * @param {string} folder Existing folder of the lists.
 * @param {string[]} roots Folders that hold the repository's files.
 * @param {NodeJS.ProcessEnv} [environment]
 * @returns {NodeJS.ProcessEnv}
 */
function watchedEnvironment(folder, roots, environment = process.env) {
	return {
		...environment,
		[FOLDER_VARIABLE]: folder,
		[ROOTS_VARIABLE]: roots.join(path.delimiter),
		NODE_OPTIONS: [environment.NODE_OPTIONS, `--require "${WATCH}"`].filter(Boolean).join(' ')
	};
}

/** Every path the lists of a folder hold. */
function watchedReads(folder) {
	const files = new Set();
	for (const name of fs.readdirSync(folder).filter((entry) => entry.endsWith('.json')))
		for (const file of JSON.parse(fs.readFileSync(path.join(folder, name)))) files.add(file);
	return [...files];
}

module.exports = { FOLDER_VARIABLE, ROOTS_VARIABLE, watchedEnvironment, watchedReads };
