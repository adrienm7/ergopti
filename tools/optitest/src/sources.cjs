// src/sources.cjs

/**
 * ==============================================================================
 * MODULE: Sources Of A Check
 * DESCRIPTION:
 * Reads the scripts a check runs: those its command names, by path or by pattern, and
 * the modules they load.
 *
 * FEATURES & RATIONALE:
 * 1. A pattern such as tests/*.test.cjs names every file it matches: read as no file,
 *    an edited test would leave the record of its check looking fresh.
 *    So does an npm script, whose command names them.
 * 2. One level of modules: deeper ones are shared libraries that name most files.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const SCRIPT = /\.(?:c?js|mjs|py|sh|ps1|rb|lua)$/;
const LOADED = /(?:require\(\s*|from\s+|import\s+)['"](\.{1,2}\/[^'"]+)['"]/g;
const DEPTH = 1;

/** The expression of a pattern: `*` stays in a folder, `**` goes through them. */
function expressionOf(pattern) {
	const text = pattern
		.replace(/[.+^${}()|[\]\\]/g, '\\$&')
		.replace(/\*\*\/|\*|\?/g, (part) => ({ '**/': '(?:.*/)?', '*': '[^/]*', '?': '[^/]' })[part]);
	return new RegExp(`^${text}$`);
}

/** The arguments of a check, with those of the npm script it runs in place of its name. */
function argumentsOf({ cmd, args }, scripts) {
	const [verb, ...words] = args;
	if (cmd !== 'npm' || verb !== 'run') return args;
	const name = words.find((word) => !word.startsWith('-'));
	return scripts()[name]?.split(/[\s'"]+/) ?? [];
}

/**
 * The scripts the command of a check names.
 * @param {{cmd: string, args: string[]}} check
 * @param {{filesUnder: (folder: string) => string[], scripts: () => Record<string, string>}} repository
 *   The files of a folder at any depth, and the scripts of package.json; each is asked for
 *   only when needed.
 * @returns {string[]} Repository-relative paths, those that do not exist included.
 */
const scriptsOf = (check, { filesUnder, scripts }) =>
	argumentsOf(check, scripts)
		.filter((argument) => SCRIPT.test(argument))
		.map((argument) => path.posix.normalize(argument))
		.flatMap((file) => {
			if (!/[*?]/.test(file)) return [file];
			const expression = expressionOf(file);
			const folder = path.posix.dirname(file.slice(0, file.search(/[*?]/)) + '_');
			return filesUnder(folder).filter((one) => expression.test(one));
		});

/**
 * What reads the sources of the checks of a checkout, each once.
 * @param {string} root Checkout.
 * @param {string[]} tracked Its files.
 * @returns {(check: {id: string, cmd: string, args: string[]}) => {file: string, source: string, depth: number}[]}
 *   Depth 0 is a file its command names.
 */
function createSources(root, tracked) {
	const read = new Map();
	const isFile = (file) => fs.statSync(path.join(root, file), { throwIfNoEntry: false })?.isFile();
	const manifest = path.join(root, 'package.json');
	const repository = {
		filesUnder: () => tracked,
		scripts: () =>
			fs.existsSync(manifest) ? (JSON.parse(fs.readFileSync(manifest)).scripts ?? {}) : {}
	};
	const collect = (check) => {
		const seen = new Set();
		const queue = scriptsOf(check, repository).map((file) => ({ file, depth: 0 }));
		const sources = [];
		for (const { file, depth } of queue) {
			if (seen.has(file) || !isFile(file)) continue;
			seen.add(file);
			const source = fs.readFileSync(path.join(root, file), 'utf8');
			sources.push({ file, source, depth });
			if (depth === DEPTH) continue;
			for (const [, target] of source.matchAll(LOADED)) {
				const module = path.posix.join(path.posix.dirname(file), target);
				queue.push({ file: isFile(module) ? module : `${module}.js`, depth: depth + 1 });
			}
		}
		return sources;
	};
	return (check) => {
		if (!read.has(check.id)) read.set(check.id, collect(check));
		return read.get(check.id);
	};
}

module.exports = { createSources, scriptsOf };
