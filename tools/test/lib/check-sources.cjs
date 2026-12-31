// tools/test/lib/check-sources.cjs

/**
 * ==============================================================================
 * MODULE: Sources Of A JS Check
 * DESCRIPTION:
 * Reads the scripts one check of the JS inventory executes, for the selections
 * that ask which files a check names and which folders it scans.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('#paths');
const { scriptsOf } = require('../../optitest/src/sources.cjs');

// How many relative-require levels below a check script still count as the
// check reading a file. Deeper levels reach shared build libraries that name
// most data files, and would select most of the suite for any data edit.
const CHECK_REQUIRE_DEPTH = 1;
const checkSourceCache = new Map();

/** A value made at its first use. */
const once = (make) => {
	let made;
	return () => (made ??= make());
};
const repository = {
	// Read from the disk, not from Git: some checks run in a copy of the tree that has none.
	// Such a copy may lack the folder, as it may lack a script: neither has a source then.
	filesUnder: (folder) => {
		const absolute = path.join(REPO_ROOT, folder);
		if (!fs.existsSync(absolute)) return [];
		return fs
			.readdirSync(absolute, { recursive: true })
			.map((file) => path.posix.join(folder, file.replaceAll(path.sep, '/')))
			.sort();
	},
	scripts: once(() => require(path.join(REPO_ROOT, 'package.json')).scripts)
};

/**
 * Collects the local source a JS check executes: its file arguments and the
 * relative modules they require, transitively.
 * @param {object} check Inventory check.
 * @returns {{file: string, source: string, depth: number}[]} depth 0 is an argument.
 */
function checkSources(check) {
	if (checkSourceCache.has(check.id)) return checkSourceCache.get(check.id);
	const seen = new Set();
	const queue = scriptsOf(check, repository).map((file) => ({ file, depth: 0 }));
	const sources = [];
	while (queue.length > 0) {
		const { file: raw, depth } = queue.shift();
		const file = path.posix.normalize(raw);
		if (seen.has(file)) continue;
		seen.add(file);
		const absolute = path.join(REPO_ROOT, file);
		const source = fs.existsSync(absolute) ? fs.readFileSync(absolute, 'utf8') : '';
		sources.push({ file, source, depth });
		if (depth >= CHECK_REQUIRE_DEPTH) continue;
		for (const match of source.matchAll(/require\(\s*['"](\.{1,2}\/[^'"]+)['"]\s*\)/g)) {
			const target = path.posix.join(path.posix.dirname(file), match[1]);
			queue.push({ file: /\.[a-z]+$/.test(target) ? target : `${target}.js`, depth: depth + 1 });
		}
	}
	checkSourceCache.set(check.id, sources);
	return sources;
}

/** The same source as one text, each file under its name. */
const checkSourceText = (check) =>
	checkSources(check)
		.map(({ file, source }) => `\n${file}\n${source}`)
		.join('');

module.exports = { checkSources, checkSourceText };
