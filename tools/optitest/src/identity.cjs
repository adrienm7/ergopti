// src/identity.cjs

/**
 * ==============================================================================
 * MODULE: Name Of The Tool
 * DESCRIPTION:
 * Derives every name the tool puts outside its own folder (environment variables,
 * temporary folders) from the name of its package.
 *
 * FEATURES & RATIONALE:
 * 1. One place holds the name, so a rename is one line of package.json.
 * 2. Read with fs, not require: read_watch.cjs reports the modules a process
 *    loaded, and this one is none of its own.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const { name: NAME } = JSON.parse(
	fs.readFileSync(path.join(__dirname, '..', 'package.json'), 'utf8')
);

/**
 * An environment variable of the tool.
 * @param {string} suffix What it holds, in capitals.
 * @returns {string}
 */
const variable = (suffix) => `${NAME.toUpperCase()}_${suffix}`;

/**
 * The start of a temporary folder's name.
 * @param {string} purpose What the folder holds.
 * @returns {string}
 */
const temporaryPrefix = (purpose) => `${NAME}-${purpose}-`;

module.exports = { NAME, temporaryPrefix, variable };
