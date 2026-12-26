// tools/lint/audit-file-headers.cjs

/**
 * ==============================================================================
 * MODULE: File-Path Header Lint
 * DESCRIPTION:
 * Enforces convention 3: the first comment line of every driver source file is
 * its own path. The two in-driver suites (test_file_headers.ahk / .lua) only
 * warn on a mismatch, so a header that did not follow its file's move slipped
 * through silently.
 *
 * Canonical form (matches the in-driver tests' ``rel = abs - DRIVER_ROOT``):
 *   - under a driver folder → path relative to that folder
 *     (e.g. ``core/ui/engine/window_utils.ahk``, ``ui/menu/init.lua``).
 *   - under _shared/        → ``_shared/<rest>`` (it is shared by all drivers,
 *     so the header keeps the _shared/ identifier).
 *
 * SAFETY:
 * 1. Only a first comment line that is a path to the file's own name is
 *    treated as a path header and rewritten; anything else is reported as a
 *    missing header and never overwritten.
 * 2. A walk that finds no file fails: after a folder move this lint once read
 *    nothing and stayed green.
 *
 * USAGE: node tools/lint/audit-file-headers.cjs [--fix]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { mountList } = require('../build/mounts/build-module-mounts.cjs');

/** Each source tree, and what its headers write before the path inside it. */
const TREES = Object.freeze({
	[rel('ergoptia.windows')]: '',
	[rel('ergoptia.macos')]: '',
	[rel('ergoptia.linux')]: '',
	[rel('ergoptia.shared')]: `${path.posix.basename(rel('ergoptia.shared'))}/`
});
/** The comment marker of each extension that carries a path header. */
const MARKERS = Object.freeze({
	'.ahk': ';',
	'.lua': '---',
	'.py': '#',
	'.sh': '#',
	'.toml': '#',
	'.js': '//',
	'.cjs': '//',
	'.mjs': '//',
	'.swift': '//'
});
const SKIPPED_FOLDERS = new Set(['tests', 'vendor', '_generated', 'node_modules']);
// The Swift application and the install scripts write their headers from
// another root, and the files beside the modules are entry points.
const OTHER_ROOTS = new Set(['launcher', 'install']);
const BOM = '\uFEFF';
// A line the system or the compiler must read first, above the header.
const FIRST_LINE = /^#!|^\/\/\s*swift-tools-version/;

/** The folders of a tree whose headers follow the convention. */
const moduleFolders = (root, tree) =>
	fs
		.readdirSync(path.join(root, tree), { withFileTypes: true })
		.filter(({ name }) => !SKIPPED_FOLDERS.has(name) && !OTHER_ROOTS.has(name))
		.filter((entry) => entry.isDirectory())
		.map(({ name }) => `${tree}/${name}`);

/** The source files below a folder, as paths from the root. */
function sourceFiles(root, folder) {
	return fs.readdirSync(path.join(root, folder), { withFileTypes: true }).flatMap((entry) => {
		const file = `${folder}/${entry.name}`;
		if (entry.isDirectory()) return SKIPPED_FOLDERS.has(entry.name) ? [] : sourceFiles(root, file);
		return entry.isFile() && Object.hasOwn(MARKERS, path.extname(file)) ? [file] : [];
	});
}

/**
 * Finds the header of a source text.
 * @param {string[]} lines The lines.
 * @param {string} file The file's path.
 * @returns {{index: number, start: string, header: string}|null} Its line, what
 *   precedes the path once rewritten and the path; null without a path header.
 */
function readHeader(lines, file) {
	const name = path.posix.basename(file);
	const first = FIRST_LINE.test(lines[0]) ? 1 : 0;
	const inBlock = lines[first]?.trim() === '/**';
	const index = inBlock ? first + 1 : first;
	const match = (inBlock ? /^(\s*\*\s*)(\S+)\s*$/ : /^\s*(;+|#+|\/\/+|-{2,})\s*(\S+)\s*$/).exec(
		lines[index]
	);
	if (!match || path.posix.basename(match[2]) !== name) return null;
	const start = inBlock ? match[1] : `${MARKERS[path.extname(file)]} `;
	return { index, start, header: match[2] };
}

/**
 * Checks every header, and rewrites the stale ones when asked to.
 * @param {{root?: string, trees?: Record<string, string>, mounts?: string[], fix?: boolean}} [input]
 *   The checkout, its source trees, and the folders that are exact copies of a
 *   package's files: each header there names the package file to edit.
 * @returns {{checked: number, stale: {file: string, actual: string, expected: string}[],
 *   missing: {file: string, line: string}[]}}
 * @throws {Error} When a tree holds no source file.
 */
function auditHeaders(input = {}) {
	const { root = REPO_ROOT, trees = TREES, fix = false } = input;
	const mounts = input.mounts ?? mountList().map((mount) => mount.to);
	const result = { checked: 0, stale: [], missing: [] };
	for (const [tree, prefix] of Object.entries(trees)) {
		const files = moduleFolders(root, tree)
			.flatMap((folder) => sourceFiles(root, folder))
			.filter((file) => !mounts.some((mount) => file.startsWith(`${mount}/`)));
		if (files.length === 0) throw new Error(`${tree} holds no source file to check`);
		result.checked += files.length;
		for (const file of files) {
			const text = fs.readFileSync(path.join(root, file), 'utf8');
			const mark = text.startsWith(BOM) ? BOM : '';
			const lines = text.slice(mark.length).split('\n');
			const found = readHeader(lines, file);
			const expected = prefix + file.slice(tree.length + 1);
			if (!found) result.missing.push({ file, line: lines[0] });
			else if (found.header !== expected) {
				result.stale.push({ file, actual: found.header, expected });
				const [ending] = /\r?$/.exec(lines[found.index]);
				lines[found.index] = found.start + expected + ending;
				if (fix) fs.writeFileSync(path.join(root, file), mark + lines.join('\n'));
			}
		}
	}
	return result;
}

/**
 * Runs the lint from the command line.
 * @param {string[]} [argv] The command line; only `--fix` is read.
 * @param {object} [input] As for auditHeaders; this repository by default.
 * @returns {number} The exit status.
 */
function main(argv = process.argv, input = {}) {
	const fix = argv.includes('--fix');
	const { checked, stale, missing } = auditHeaders({ ...input, fix });
	for (const { file, actual, expected } of stale)
		console.log(
			`${fix ? 'FIXED' : 'STALE'}  ${file}\n   header: ${actual}\n   expect: ${expected}`
		);
	for (const { file, line } of missing)
		console.log(`MISSING ${file}\n   first comment is not a path header: ${line}`);
	console.log(`Checked ${checked} file(s): ${stale.length} stale, ${missing.length} missing.`);
	return missing.length > 0 || (stale.length > 0 && !fix) ? 1 : 0;
}

if (require.main === module) process.exitCode = main();

module.exports = { auditHeaders, main };
