// tools/maintainer/derive-repo-paths.cjs

/**
 * ==============================================================================
 * MODULE: Repository Path Codemod
 * DESCRIPTION:
 * Replaces the literal repository paths the path ratchet counts by reads of
 * manifest/paths.json, in every language the repository holds. Dry run by
 * default. It commits nothing.
 *
 * FEATURES & RATIONALE:
 * 1. Replayable: every decision comes from the tracked tree, so the same command
 *    gives the same change on any later dev, and a second run changes nothing.
 * 2. Same files as the ratchet, and the workflows, which the ratchet still
 *    exempts as a whole: generated files are never edited, their generator is.
 * 3. What it cannot decide is listed with its reason, never guessed.
 *
 * USAGE:
 *   node <this file>                     dry run, counts by language and reason
 *   node <this file> --area=<folder>     only the files below it; may repeat
 *   node <this file> --lang=<language>   only that language; may repeat
 *   node <this file> --report=<f.json>   every path left, with its reason
 *   node <this file> --apply             writes the files; format them after
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { parseArgs } = require('node:util');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { readText, scannedFiles } = require('../lib/quality/literal-ratchet.cjs');
const { EXPANDED } = require('../lib/path-literals/data.cjs');
const { BY_EXTENSION } = require('../lib/path-literals/languages.cjs');
const { rewrite } = require('../lib/path-literals/rewrite.cjs');
const { EXEMPT_GLOBS, exemptFiles, find, findEvery } = require('../lib/path-literals/scope.cjs');

const ROOT = repoPaths.REPO_ROOT;
const TOOLS = `${repoPaths.rel('tools')}/`;
const TESTS = `${repoPaths.rel('tools.test')}/`;
const RESOLVER = repoPaths.rel('tools.lib', 'repo-paths.cjs');

/** The resolver and the codemod, which name path forms to read them. */
const OWN = [RESOLVER, `${repoPaths.rel('tools.lib')}/path-literals/`];

/** The language of a file, or « data » for a format no rule rewrites. */
const languageOf = (rel) =>
	BY_EXTENSION[path.posix.extname(rel)] ?? BY_EXTENSION[path.posix.basename(rel)] ?? 'data';

/**
 * How a JavaScript file imports the paths module. A tool names it relative to
 * itself, so that it still runs from a copy of the tools without the root
 * package.json; a test takes the root's import, which a package of its own hides.
 * @param {string} rel Repository-relative path of the file.
 * @returns {string} The specifier, or an empty text.
 */
function specifierOf(rel) {
	if (rel.startsWith(TOOLS) && !rel.startsWith(TESTS)) {
		const relative = path.posix.relative(path.posix.dirname(rel), RESOLVER);
		return relative.startsWith('.') ? relative : `./${relative}`;
	}
	for (let dir = path.posix.dirname(rel); dir !== '.'; dir = path.posix.dirname(dir))
		if (fs.existsSync(path.join(ROOT, dir, 'package.json'))) return '';
	return '#paths';
}

/** The files the ratchet reads, and the workflows and actions. */
function candidates() {
	const github = `${repoPaths.rel('github')}/`;
	const automation = gitPaths(ROOT, ['ls-files', '-z', '--', github]).filter(
		(file) => languageOf(file) === 'yaml'
	);
	const scanned = scannedFiles({ exemptGlobs: EXEMPT_GLOBS, exemptFiles: exemptFiles() });
	return [...new Set([...scanned, ...automation])]
		.filter((file) => !OWN.some((own) => file.startsWith(own)))
		.sort();
}

/** Adds one file's figures to the row of its language; `counted` is the ratchet's own count. */
function count(table, key, { counted, done, left }) {
	const row = (table[key] ??= { files: 0, counted: 0, found: 0, rewritten: 0, left: 0 });
	row.files++;
	row.counted += counted;
	row.found += done + left;
	row.rewritten += done;
	row.left += left;
}

/** The place of a hit as an editor opens it. */
const lineOf = (text, index) => text.slice(0, index).split('\n').length;

function main() {
	const { values } = parseArgs({
		options: {
			area: { type: 'string', multiple: true, default: [''] },
			lang: { type: 'string', multiple: true },
			report: { type: 'string' },
			apply: { type: 'boolean', default: false }
		}
	});
	const expanded = new Set(EXPANDED.map(repoPaths.expand));
	const repository = {
		find: findEvery,
		ids: repoPaths.ids,
		isExpanded: (rel) => expanded.has(rel),
		specifierOf
	};
	const languages = {};
	const reasons = {};
	const kept = [];
	let changed = 0;
	for (const rel of candidates()) {
		const language = languageOf(rel);
		if (values.lang && !values.lang.includes(language)) continue;
		if (!values.area.some((area) => rel.startsWith(area))) continue;
		const text = readText(rel);
		if (text === null) continue;
		const result = rewrite(rel, text, repository);
		if (!result.done && !result.left.length) continue;
		const counted = find(rel, text).length;
		count(languages, language, { counted, done: result.done, left: result.left.length });
		for (const { hit, reason } of result.left) {
			const key = `${language}: ${reason}`;
			reasons[key] = (reasons[key] ?? 0) + 1;
			kept.push({ file: rel, line: lineOf(text, hit.index), path: hit.match, reason });
		}
		if (result.text === text) continue;
		changed++;
		if (values.apply) fs.writeFileSync(path.join(ROOT, rel), result.text, 'utf8');
	}
	console.table(languages);
	console.log('Left, by reason:');
	for (const [reason, n] of Object.entries(reasons).sort((a, b) => b[1] - a[1]))
		console.log(`  ${String(n).padStart(5)}  ${reason}`);
	console.log(`${values.apply ? 'Rewrote' : 'Would rewrite'} ${changed} file(s).`);
	if (values.report) fs.writeFileSync(values.report, `${JSON.stringify(kept, null, '\t')}\n`);
}

if (require.main === module) main();

module.exports = { candidates, languageOf, specifierOf };
