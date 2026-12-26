// tools/lib/host/cli-option.cjs

/**
 * ==============================================================================
 * MODULE: Command Line Options
 * DESCRIPTION:
 * Reads one `--name=value` argument of a repository script, or its default.
 * ==============================================================================
 */

'use strict';

/**
 * @param {string} name - The option, without its dashes.
 * @param {string} fallback - The value when the option is not given.
 * @returns {string} The last value given, or the default.
 */
function cliOption(name, fallback) {
	const prefix = `--${name}=`;
	const given = process.argv.slice(2).filter((argument) => argument.startsWith(prefix));
	return given.length ? given[given.length - 1].slice(prefix.length) : fallback;
}

module.exports = { cliOption };
