// tools/test/coverage/sources.cjs

/**
 * ==============================================================================
 * MODULE: Script Sources
 * DESCRIPTION:
 * Reads the units of a source by its kind: a script, or a component or a script with
 * runes with the texts it is compiled to.
 * ==============================================================================
 */

'use strict';

const { scriptUnits } = require('./script-units.cjs');
const { readComponent, readRunes } = require('./svelte-units.cjs');

/**
 * Reads a source.
 * @param {string} text Its text.
 * @param {string} file Its repository path.
 * @returns {{units: object, compiled: {code: string, segments: [number, number][]}[]}}
 */
function readSource(text, file) {
	if (file.endsWith('.svelte')) return readComponent(text, file);
	if (/\.svelte\.js$/.test(file)) return readRunes(text, file);
	return { units: scriptUnits(text, file), compiled: [] };
}

module.exports = { readSource };
