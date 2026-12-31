// tools/ci/scope/script-requires.cjs

/**
 * ==============================================================================
 * MODULE: What A Script Runs
 * DESCRIPTION:
 * Follows a script to the files it requires and the scripts it starts, for the
 * planner (change-impact.cjs) to tell what a job runs from what its files name.
 *
 * FEATURES & RATIONALE:
 * 1. A path in a comment or a message runs nothing. A script's whole path alone in
 *    a string, or joined to __dirname, is one a runner starts: two Linux runners
 *    start a check of Common so, which no lane counted as its own (2026-12-29).
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('../../lib/repo-paths.cjs');
const { matching } = require('../../lib/path_pattern.cjs');
const fs = require('node:fs');
const path = require('node:path');
const { spelledIds } = require('../../lib/path-literals/spelled.cjs');

const CODE_FILE = /\.(?:cjs|mjs|js|sh|ps1|py)$/;
const RELATIVE_REQUIRE = /(?:require\(|import\(|from\s)\s*['"](\.{1,2}\/[^'"]+)['"]/g;
const DIRNAME_JOIN = /path\.(?:join|resolve)\(\s*__dirname\s*,([^)]*)\)/g;
// A script by its whole path, alone in a string: what a runner starts.
const LAUNCHED = matching.g`['"]({tools}/[^'"\s]+\.(?:cjs|mjs|js|sh|ps1|py))['"]`;

/** The files a script requires, and the scripts it starts by their path. */
function requiredBy(file, root) {
	const absolute = path.join(root, file);
	const text = fs.existsSync(absolute) ? spelledIds(fs.readFileSync(absolute, 'utf8')) : '';
	const folder = path.posix.dirname(file);
	const joined = [...text.matchAll(DIRNAME_JOIN)].map(([, parts]) =>
		path.posix.join(folder, ...[...parts.matchAll(/['"]([^'"]+)['"]/g)].map(([, part]) => part))
	);
	return [
		...[...text.matchAll(RELATIVE_REQUIRE)].map(([, target]) => path.posix.join(folder, target)),
		...[...text.matchAll(LAUNCHED)].map(([, target]) => target),
		...joined.filter((target) => CODE_FILE.test(target))
	].flatMap((target) => ['', '.cjs', '.js', '.mjs'].map((suffix) => target + suffix));
}

/**
 * Those files and what they require or start, transitively.
 * @param {string[]} files Repo-relative paths.
 * @param {string} root The checkout that holds them.
 * @returns {Set<string>}
 */
function requiredFrom(files, root) {
	const reached = new Set();
	const queue = [...files];
	while (queue.length > 0) {
		const file = queue.pop();
		if (reached.has(file)) continue;
		reached.add(file);
		if (!CODE_FILE.test(file)) continue;
		queue.push(
			...requiredBy(file, root).filter(
				(target) => path.posix.extname(target) && fs.existsSync(path.join(root, target))
			)
		);
	}
	return reached;
}

module.exports = { CODE_FILE, RELATIVE_REQUIRE, DIRNAME_JOIN, requiredFrom };
