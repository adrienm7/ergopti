// tools/lib/repo-paths.cjs

/**
 * ==============================================================================
 * MODULE: Repository Paths Resolver
 * DESCRIPTION:
 * Serves manifest/paths.json, the one definition of every repository path, to
 * the Node tools, gates and builds (`require('#paths')`, a subpath import
 * of the root manifest, so no relative hop reaches it). Roots and anchors resolve to
 * repository-relative POSIX paths; `{id}` templates in any string expand to the
 * same values.
 *
 * FEATURES & RATIONALE:
 * 1. Marker walk: the repository root is the first folder above this module
 *    that holds manifest/paths.json, so no `..` count breaks when tools move
 *    (the depth hops that broke at structure steps S36 and S37).
 * 2. Fail fast: an unknown id, a template cycle or a malformed manifest throws
 *    at load or call time instead of joining a path around `undefined`.
 * 3. Frozen: callers share one resolved table and cannot mutate it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** The bootstrap: the only literal repository path the path ratchet allows. */
const MANIFEST_REL = 'manifest/paths.json';

/**
 * Walks up from a folder to the first one holding the paths manifest.
 * @param {string} start Absolute folder to start from.
 * @returns {string} Absolute repository root.
 */
function findRepoRoot(start) {
	let dir = path.resolve(start);
	for (;;) {
		if (fs.existsSync(path.join(dir, MANIFEST_REL))) return dir;
		const parent = path.dirname(dir);
		if (parent === dir) throw new Error(`No ${MANIFEST_REL} above ${start}.`);
		dir = parent;
	}
}

/**
 * Resolves every root and anchor of a manifest to a repository-relative path.
 * @param {{roots: Record<string,string>, anchors: Record<string,string>}} manifest
 * @returns {Record<string,string>} Id to POSIX path, roots and anchors together.
 */
function resolveIds(manifest) {
	if (manifest.schema !== 1)
		throw new Error(`${MANIFEST_REL}: unsupported schema ${manifest.schema}.`);
	const raw = { ...manifest.roots };
	for (const [id, value] of Object.entries(manifest.anchors)) {
		if (Object.hasOwn(raw, id))
			throw new Error(`${MANIFEST_REL}: "${id}" is both a root and an anchor.`);
		raw[id] = value;
	}
	const resolved = {};
	const visit = (id, chain) => {
		if (Object.hasOwn(resolved, id)) return resolved[id];
		if (!Object.hasOwn(raw, id)) throw new Error(`${MANIFEST_REL}: unknown path id "${id}".`);
		if (chain.includes(id))
			throw new Error(`${MANIFEST_REL}: template cycle ${[...chain, id].join(' -> ')}.`);
		const value = raw[id];
		if (typeof value !== 'string' || value === '' || value.includes('\\') || value.endsWith('/'))
			throw new Error(
				`${MANIFEST_REL}: "${id}" must be a non-empty POSIX path without a trailing slash.`
			);
		resolved[id] = value.replace(/\{([\w.]+)\}/g, (_, ref) => visit(ref, [...chain, id]));
		return resolved[id];
	};
	for (const id of Object.keys(raw)) visit(id, []);
	return resolved;
}

const REPO_ROOT = findRepoRoot(__dirname);
const manifest = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, MANIFEST_REL), 'utf8'));
const ids = Object.freeze(resolveIds(manifest));

/**
 * The repository-relative POSIX path of a root or anchor, optionally extended.
 * @param {string} id Root or anchor id, e.g. "ergoptia.windows".
 * @param {...string} segments Path segments below it.
 * @returns {string} The folder of the id, then the parts below it.
 */
function rel(id, ...segments) {
	if (!Object.hasOwn(ids, id)) throw new Error(`${MANIFEST_REL}: unknown path id "${id}".`);
	return [ids[id], ...segments].join('/');
}

/**
 * What a Python program needs beside it to read its folders, relative to the
 * root: a run that copies one into a private folder copies these too.
 */
const PYTHON_FILES = Object.freeze([MANIFEST_REL, rel('tools.lib', '_generated/repo_paths.py')]);

/**
 * The absolute filesystem path of a root or anchor, optionally extended.
 * @param {string} id Root or anchor id.
 * @param {...string} segments Path segments below it.
 * @returns {string} Absolute path.
 */
function abs(id, ...segments) {
	return path.join(REPO_ROOT, rel(id), ...segments);
}

/**
 * Expands every `{id}` placeholder of a string to its repository-relative path.
 * @param {string} template e.g. "{ergoptia.windows}/tests/**".
 * @returns {string} The expanded string.
 */
function expand(template) {
	return template.replace(/\{([\w.]+)\}/g, (_, id) => rel(id));
}

/** An id a text starts with, or one that a folder follows further on. */
const DATA_PATH = /^\{[a-z][\w.]*\}(?=\/|$)|\{[a-z][\w.]*\}(?=\/)/g;

/**
 * Expands the ids of a data document, in every text and every key: an unknown id is
 * refused, and a pattern such as `a{2}` or a `{word}` alone in a sentence is no path.
 * @param {*} value A parsed document.
 * @returns {*} The same document with its paths.
 */
function expandData(value) {
	if (typeof value === 'string') return value.replace(DATA_PATH, expand);
	if (Array.isArray(value)) return value.map(expandData);
	if (value === null || typeof value !== 'object') return value;
	return Object.fromEntries(
		Object.entries(value).map(([key, child]) => [expandData(key), expandData(child)])
	);
}

/**
 * Writes a path by the deepest id that holds it, the inverse of expand.
 * @param {string} target Repository-relative POSIX path.
 * @returns {string} e.g. "{ergoptia.windows}/tests"; the path itself when no id holds it.
 */
function toTemplate(target) {
	const [id] = Object.keys(ids)
		.filter((each) => target === ids[each] || target.startsWith(`${ids[each]}/`))
		.sort((a, b) => ids[b].length - ids[a].length);
	return id ? `{${id}}${target.slice(ids[id].length)}` : target;
}

/**
 * Reads a JSON file whose paths are written by id.
 * @param {string} file Absolute path.
 * @returns {*} The document, with repository-relative paths.
 */
const readData = (file) => expandData(JSON.parse(fs.readFileSync(file, 'utf8')));

/**
 * Every former path of a manifest with the current place of its id, longest first.
 * @param {object} source A paths manifest.
 * @param {Object<string, string>} places Its resolved ids.
 * @returns {Array<{old: string, now: string|undefined}>} No current place for an id
 *   the manifest no longer has.
 */
function formerPaths(source, places) {
	return Object.entries(source.former || {})
		.flatMap(([id, olds]) => [].concat(olds).map((old) => ({ old, now: places[id] })))
		.sort((a, b) => b.old.length - a.old.length);
}
const FORMERS = formerPaths(manifest, ids);

/**
 * Where a path recorded before a folder move sits now: a path below a former
 * value of a root or anchor (manifest `former`, the longest match) is carried
 * to that id's current value, and again when that place moved too; any other
 * path is returned as it is. History files keep the paths of their day (the
 * structure plan's move map), and their readers locate the files through this,
 * never through a spelled former root.
 * @param {string} file Repository-relative POSIX path, as recorded.
 * @param {Array<{old: string, now: string}>} [formers] The moves to follow.
 * @returns {string} The path in the current tree.
 */
function currentPath(file, formers = FORMERS) {
	const seen = new Set();
	let at = file;
	while (!seen.has(at)) {
		seen.add(at);
		const from = at;
		const hit = formers.find(({ old }) => from === old || from.startsWith(`${old}/`));
		// The manifest keeps the former paths of an id it no longer has: nothing
		// replaced them, so what was recorded there stays as it was written.
		if (hit && hit.now !== undefined) at = hit.now + from.slice(hit.old.length);
	}
	return at;
}

/**
 * The path id of the application: the root of the anchor every driver shares. It is
 * no product name: a rename changes the names and leaves the ids.
 */
const APP_ID = Object.keys(manifest.anchors)
	.find((id) => id.endsWith('.shared'))
	.split('.')[0];

module.exports = Object.freeze({
	APP_ID,
	MANIFEST_REL,
	PYTHON_FILES,
	REPO_ROOT,
	manifest: Object.freeze(manifest),
	ids,
	rel,
	abs,
	expand,
	expandData,
	readData,
	toTemplate,
	currentPath,
	formerPaths,
	findRepoRoot,
	resolveIds
});
