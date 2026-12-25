// tools/lib/platform-status.cjs

/**
 * ==============================================================================
 * MODULE: Platform Status
 * DESCRIPTION:
 * Reads the maturity of the app on one platform from the only place that
 * states it, the `[platform_status.<os>]` tables of platform_parity.toml, and
 * writes it between the markers of a Markdown text:
 *   <!-- platform-status:linux -->…<!-- /platform-status -->
 *
 * FEATURES & RATIONALE:
 * 1. No dependency: the release job and the Android build read the value before,
 *    or without, any npm install, so the two lines are read here rather than
 *    with the TOML parser. test-platform-status.cjs proves both agree.
 * 2. Fail fast: an unreadable table or an unknown platform stops the caller. A
 *    platform without a table has no maturity to state: the answer is null.
 *
 * USAGE:
 *   node {tools.lib}/platform-status.cjs <os>            # « alpha », or an empty line
 *   node {tools.lib}/platform-status.cjs <os> --title    # « Alpha »; fails when none is declared
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('./repo-paths.cjs');

/** The only file that states a maturity. */
const SOURCE = repoPaths.rel('ergoptia.shared', 'settings/data/features/platform_parity.toml');

/** Every platform the app is made for. */
const PLATFORMS = Object.freeze(['windows', 'macos', 'linux', 'android']);

/** A maturity is one lower-case word: a badge shows it and a version name ends with it. */
const WORD = /^[a-z]+$/;

const MARKER = /(<!-- platform-status:([a-z]+) -->)[^<]*(<!-- \/platform-status -->)/g;

/** Throws on a name that is no platform of the app. */
function requirePlatform(os) {
	if (!PLATFORMS.includes(os))
		throw new Error(`« ${os} » is no platform; expected one of ${PLATFORMS.join(', ')}`);
}

/**
 * The declared maturity of the app on one platform.
 * @param {string} os One of PLATFORMS.
 * @param {string} [toml] The text of the source, for tests.
 * @returns {string|null} Such as « alpha », null when none is declared.
 * @throws {Error} On an unknown platform or a table that is not one `status` word.
 */
function statusOf(os, toml = fs.readFileSync(path.join(repoPaths.REPO_ROOT, SOURCE), 'utf8')) {
	requirePlatform(os);
	const lines = toml.split(/\r?\n/);
	const start = lines.indexOf(`[platform_status.${os}]`);
	if (start < 0) return null;
	const match = /^status = "([^"]*)"$/.exec(lines[start + 1] ?? '');
	if (!match || !WORD.test(match[1]))
		throw new Error(`${SOURCE}: [platform_status.${os}] must be followed by status = "<word>"`);
	return match[1];
}

/**
 * Writes the current maturity between every marker of a text.
 * @param {string} text Markdown.
 * @param {(os: string) => string|null} [read] Where a maturity comes from.
 * @returns {string} The text, up to date.
 * @throws {Error} On a marker for a platform without a maturity: the sentence around it is then
 *   false and a person must reword it.
 */
function fillMarkers(text, read = statusOf) {
	return text.replace(MARKER, (_, open, os, close) => {
		requirePlatform(os);
		const status = read(os);
		if (status === null)
			throw new Error(`${os} has no platform_status any more: remove its platform-status markers`);
		return `${open}${status}${close}`;
	});
}

/**
 * The maturity as a sentence starts with it.
 * @param {string} os One of PLATFORMS.
 * @param {string} [toml] The text of the source, for tests.
 * @returns {string} Such as « Alpha ».
 * @throws {Error} When the platform declares none: the text around it is then false.
 */
function titleOf(os, toml) {
	const status = statusOf(os, toml);
	if (status === null) throw new Error(`${os} has no platform_status any more: reword its text`);
	return status.charAt(0).toUpperCase() + status.slice(1);
}

if (require.main === module) {
	const [os, option, ...rest] = process.argv.slice(2);
	if (!os || rest.length || (option !== undefined && option !== '--title'))
		throw new Error(`usage: ${path.basename(__filename)} <${PLATFORMS.join('|')}> [--title]`);
	console.log(option ? titleOf(os) : (statusOf(os) ?? ''));
}

module.exports = Object.freeze({ MARKER, PLATFORMS, SOURCE, fillMarkers, statusOf, titleOf });
