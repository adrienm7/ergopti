// tools/lib/commit-scopes.cjs

/**
 * ==============================================================================
 * MODULE: Commit Scope List
 * DESCRIPTION:
 * Derives the closed list of Conventional Commit scopes (restructure plan
 * section 9.10 item 2) and checks a commit subject against it. The list is
 * the root scopes of manifest/commit-scopes.json, every module name of the
 * module registry, and the transition scopes derived from the paths manifest
 * while areas still wait for their module.json.
 *
 * FEATURES & RATIONALE:
 * 1. No hand-kept list: modules come from their module.json, transition
 *    scopes from existing folders, so a moved folder drops its scopes and a
 *    new module adds its name without an edit here.
 * 2. One subject rule for every consumer: the commit-msg hook, the CI range
 *    check and the generated editor lists all read this module.
 * 3. A subject without a scope, or one that is not a Conventional Commit
 *    header (a merge or revert subject Git writes), carries no scope to check.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('./repo-paths.cjs');
const modules = require('./modules.cjs');
const { childrenOf } = require('./module-structure.cjs');

/** The scope source, beside the paths manifest. */
const SOURCE_REL = path.posix.join(
	path.posix.dirname(repoPaths.MANIFEST_REL),
	'commit-scopes.json'
);

/** The shape of a scope. */
const SCOPE_PATTERN = /^[a-z][a-z0-9]*(-[a-z0-9]+)*$/;

/** A Conventional Commit header: type, optional scopes, optional bang. */
const HEADER = /^([a-z]+)(?:\(([^)]*)\))?!?: \S/;

/**
 * Reads the scope source.
 * @param {string} [root] The repository root.
 * @returns {{root: string[], max_scopes: number, transition?: {paths: string[], areas: string[]}}}
 */
function readSource(root = repoPaths.REPO_ROOT) {
	const source = JSON.parse(fs.readFileSync(path.join(root, SOURCE_REL), 'utf8'));
	if (source.schema !== 1) throw new Error(`${SOURCE_REL}: unsupported schema ${source.schema}`);
	if (!Array.isArray(source.root) || !source.root.every((s) => SCOPE_PATTERN.test(s)))
		throw new Error(`${SOURCE_REL}: root must list kebab-case scopes`);
	if (!Number.isInteger(source.max_scopes) || source.max_scopes < 1)
		throw new Error(`${SOURCE_REL}: max_scopes must be a positive integer`);
	return source;
}

/**
 * Turns a folder name into a scope, or null when it cannot be one.
 * @param {string} name A folder name.
 * @returns {string | null} The scope.
 */
function folderScope(name) {
	if (name.startsWith('_') || name.startsWith('.')) return null;
	const scope = name.toLowerCase().replace(/_/g, '-');
	return SCOPE_PATTERN.test(scope) ? scope : null;
}

/**
 * Derives the transition scopes from the folders that exist.
 * @param {{paths: string[], areas: string[]}} transition The transition block.
 * @param {string[]} files The repository's files.
 * @param {{rel: (id: string) => string, expand: (t: string) => string}} paths
 * The path resolver.
 * @returns {Set<string>} The scopes.
 */
function transitionScopes(transition, files, paths) {
	const scopes = new Set();
	const exists = (dir) => files.some((f) => f.startsWith(`${dir}/`));
	for (const id of transition.paths || [])
		if (exists(paths.rel(id))) {
			const scope = folderScope(id.split('.')[0]);
			if (!scope) throw new Error(`${SOURCE_REL}: path id « ${id} » names no valid scope`);
			scopes.add(scope);
		}
	for (const template of transition.areas || []) {
		const dir = paths.expand(template);
		if (!exists(dir)) continue;
		for (const name of [dir.split('/').pop(), ...childrenOf(files, dir).dirs]) {
			const scope = folderScope(name);
			if (scope) scopes.add(scope);
		}
	}
	return scopes;
}

/**
 * Derives the closed scope list.
 * @param {{source?: ReturnType<typeof readSource>, files?: string[],
 * registry?: {name: string}[], paths?: object}} [input] Overrides for tests.
 * @returns {{scopes: string[], root: string[], modules: string[],
 * transition: string[], maxScopes: number}} The sorted list and its parts.
 */
function deriveScopes(input = {}) {
	const source = input.source || readSource();
	const files = input.files || modules.repositoryFiles(repoPaths.REPO_ROOT);
	const registry = input.registry || modules.loadModules(repoPaths.REPO_ROOT, files);
	const paths = input.paths || repoPaths;
	const moduleNames = registry.map((m) => m.name);
	for (const name of moduleNames)
		if (source.root.includes(name))
			throw new Error(`module « ${name} » takes the name of a root scope of ${SOURCE_REL}`);
	const derived = source.transition ? transitionScopes(source.transition, files, paths) : new Set();
	const transition = [...derived].filter(
		(s) => !source.root.includes(s) && !moduleNames.includes(s)
	);
	const scopes = [...new Set([...source.root, ...moduleNames, ...transition])].sort();
	return {
		scopes,
		root: [...source.root].sort(),
		modules: moduleNames,
		transition: transition.sort(),
		maxScopes: source.max_scopes
	};
}

/**
 * Checks one commit subject against the scope list.
 * @param {string} subject The first line of a commit message.
 * @param {string[]} scopes The allowed scopes.
 * @param {number} maxScopes The most scopes one subject may name.
 * @returns {string[]} The problems, empty when the subject passes.
 */
function checkSubject(subject, scopes, maxScopes) {
	const match = HEADER.exec(subject);
	if (!match || match[2] === undefined) return [];
	const named = match[2].split(',');
	const problems = [];
	if (named.some((s) => s === '' || s.trim() !== s))
		return [`« ${match[2]} »: separate scopes with a comma and no space`];
	if (named.length > maxScopes) problems.push(`${named.length} scopes, at most ${maxScopes}`);
	const sorted = [...named].sort();
	if (new Set(named).size !== named.length) problems.push('a scope is repeated');
	else if (sorted.join(',') !== named.join(','))
		problems.push(`scopes must be in alphabetical order: (${sorted.join(',')})`);
	for (const s of named) if (!scopes.includes(s)) problems.push(`unknown scope « ${s} »`);
	return problems;
}

/**
 * Lists the subjects of a revision range.
 * @param {string} range Revision range such as `base..head`.
 * @param {typeof execFileSync} [run] The process runner; verify-change passes its own.
 * @returns {{sha: string, subject: string}[]} One entry per commit.
 */
function rangeSubjects(range, run = execFileSync) {
	const raw = run('git', ['log', '--format=%H%x1f%s', range], {
		cwd: repoPaths.REPO_ROOT,
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	});
	return raw
		.split('\n')
		.filter((line) => line.includes('\x1f'))
		.map((line) => {
			const [sha, subject] = line.split('\x1f');
			return { sha, subject };
		});
}

/**
 * Checks commit subjects against the derived list.
 * @param {{sha: string, subject: string}[]} commits The commits.
 * @param {ReturnType<typeof deriveScopes>} [list] The list; derived when absent.
 * @returns {string[]} One refusal per problem, prefixed with the short commit id.
 */
function refuseSubjects(commits, list) {
	if (commits.length === 0) return [];
	const { scopes, maxScopes } = list || deriveScopes();
	const refusals = [];
	for (const { sha, subject } of commits)
		for (const problem of checkSubject(subject, scopes, maxScopes))
			refusals.push(`${sha.slice(0, 10)} « ${subject} »: ${problem}`);
	return refusals;
}

module.exports = Object.freeze({
	SOURCE_REL,
	SCOPE_PATTERN,
	readSource,
	folderScope,
	transitionScopes,
	deriveScopes,
	checkSubject,
	rangeSubjects,
	refuseSubjects
});
