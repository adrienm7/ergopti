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

// How many relative-require levels below a check script still count as the
// check reading a file. Deeper levels reach shared build libraries that name
// most data files, and would select most of the suite for any data edit.
const CHECK_REQUIRE_DEPTH = 1;
const checkSourceCache = new Map();
const SCRIPT = /\.(c?js|mjs|py|sh|ps1)$/;
const WILDCARD = /[*?[{]/;

/** The files a pattern finds, in one order on every system. */
const filesOf = (pattern) =>
	fs
		.globSync(pattern, { cwd: REPO_ROOT })
		.map((file) => file.replaceAll('\\', '/'))
		.sort();

/** The commands of a script of the package, each as its program and arguments. */
function commandsOf(name) {
	const { scripts } = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'package.json'), 'utf8'));
	return scripts[name].split('&&').map((command) => {
		const [cmd, ...args] = command.replaceAll(/['"]/g, '').trim().split(/\s+/);
		return { cmd, args };
	});
}

/**
 * The scripts a command executes. Until 2026-12-31 a pattern and a script of the package
 * gave none: the record never saw those thirteen checks change, and a push was refused.
 * @param {{cmd: string, args: string[]}} command A check, or a command of the package.
 * @returns {string[]} Repo-relative paths.
 */
function scriptsOf({ cmd, args }) {
	if (cmd === 'npm' && args[0] === 'run')
		return commandsOf(args.slice(1).find((argument) => !argument.startsWith('-'))).flatMap(
			scriptsOf
		);
	return args
		.filter((argument) => SCRIPT.test(argument))
		.flatMap((argument) => (WILDCARD.test(argument) ? filesOf(argument) : [argument]));
}

/**
 * Collects the local source a JS check executes: the scripts it runs and the
 * relative modules they require, transitively.
 * @param {object} check Inventory check.
 * @returns {{file: string, source: string, depth: number}[]} depth 0 is a script it runs.
 */
function checkSources(check) {
	if (checkSourceCache.has(check.id)) return checkSourceCache.get(check.id);
	const seen = new Set();
	const queue = scriptsOf(check).map((file) => ({ file, depth: 0 }));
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
