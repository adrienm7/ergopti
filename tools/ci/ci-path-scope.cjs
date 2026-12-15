// tools/ci/ci-path-scope.cjs

/**
 * ==============================================================================
 * MODULE: CI Path Scope
 * DESCRIPTION:
 * Decides whether a dev push may leave the three native OS lanes out because
 * every file it changes is documentation or site source that no native lane
 * reads. Every other run, main and any release included, runs every lane.
 *
 * FEATURES & RATIONALE:
 * 1. One owner of the native-free path lists, so a paths manifest can replace
 *    them in one place.
 * 2. The changes are counted from the last dev push whose CI run succeeded,
 *    not from the previous push: a newer push replaces a queued run, and the
 *    replaced push's changes would otherwise never reach a native lane.
 * 3. A native-free file that a native source reads in a string literal (a Lua
 *    test reading a TODO file, an analyser test reading a design note), or
 *    whose folder it reads, keeps every lane.
 * 4. No proven baseline (no green dev run, or one this commit does not
 *    descend from) keeps every lane; the decision is logged either way.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const { rel } = require('#paths');

/** Folders whose files no native lane builds, packages or tests by default. */
const NATIVE_FREE_DIRECTORIES = Object.freeze([rel('docs') + '/', rel('site') + '/']);
/** Markdown files at the repository root (README, TODO lists, contributor notes). */
const NATIVE_FREE_ROOT_FILE = /^[^/]+\.md$/;
/** The native lanes' own sources: a native-free path they read keeps every lane. */
const NATIVE_SOURCE_ROOTS = Object.freeze([
	rel('ergoptia'),
	rel('packages'),
	...['windows', 'macos', 'linux'].map((os) => rel('github.workflows', 'ci-' + os + '.yml'))
]);
const REPOSITORY_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*$/;
const SHA_PATTERN = /^[a-f0-9]{40}$/;

/**
 * Whether a path lies under the declared native-free sources.
 * @param {string} file Repository-relative path with forward slashes.
 * @returns {boolean}
 */
function inNativeFreeSources(file) {
	return (
		NATIVE_FREE_DIRECTORIES.some((directory) => file.startsWith(directory)) ||
		NATIVE_FREE_ROOT_FILE.test(file)
	);
}

/**
 * The strings a native source would use to read a file: the path and each of
 * its parent directories below the top one ('docs' alone is too common a word
 * to mean the folder).
 * @param {string} file Repository-relative path.
 * @returns {string[]}
 */
function namesOf(file) {
	const parts = file.split('/');
	return parts
		.map((_, index) => parts.slice(0, index + 1).join('/'))
		.filter((name, index) => index > 0 || name === file)
		.reverse();
}

/**
 * Selects the lanes of one run.
 * @param {object} input
 * @param {string} input.event GitHub event name.
 * @param {string} input.ref Git ref of the run.
 * @param {string} input.release 'true' when the run publishes.
 * @param {string[]|null} input.changed Files changed since the last green dev
 *   push, or null when no such baseline is proven.
 * @param {(name: string) => boolean} input.named Whether a native source names
 *   the given path.
 * @returns {{native: boolean, reason: string}}
 */
function selectScope({ event, ref, release, changed, named }) {
	if (event !== 'push' || ref !== 'refs/heads/dev')
		return { native: true, reason: 'only a dev push may leave the native lanes out' };
	if (release !== 'false') return { native: true, reason: 'a publishing run runs every lane' };
	if (changed === null)
		return { native: true, reason: 'no green dev push this commit descends from' };
	if (changed.length === 0)
		return { native: true, reason: 'no change since the last green dev push' };
	for (const file of changed) {
		if (!inNativeFreeSources(file))
			return { native: true, reason: file + ' is outside the docs and site sources' };
		const name = namesOf(file).find((candidate) => named(candidate));
		if (name !== undefined)
			return { native: true, reason: file + ' is read by a native source (' + name + ')' };
	}
	return {
		native: false,
		reason: changed.length + ' docs or site file(s) changed since the last green dev push'
	};
}

/** Runs git in the checkout and returns its output. */
function git(args) {
	return execFileSync('git', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
}

/**
 * The extended pattern of a quoted read of a path: the path alone, or the start
 * of a longer one, inside a quoted string. A comment that mentions a folder in
 * prose (project memory), or a Markdown code span, reads nothing.
 * @param {string} name Repository-relative path or folder.
 * @returns {string}
 */
function quotedReadPattern(name) {
	const quotes = '["\']';
	return quotes + name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '(/[^"\']*)?' + quotes;
}

/** Whether a native source reads the path in a string literal; any git failure stops the plan. */
function namedByNativeSource(name) {
	try {
		git([
			'grep',
			'--quiet',
			'--extended-regexp',
			'-e',
			quotedReadPattern(name),
			'--',
			...NATIVE_SOURCE_ROOTS,
			// The native folders' own notes and decision records are not sources.
			':(exclude,glob)**/*.md'
		]);
		return true;
	} catch (error) {
		if (error.status === 1) return false;
		throw error;
	}
}

/**
 * The head of the newest successful CI run of a dev push, or null when there is none.
 * @param {string} repository owner/name.
 * @param {(endpoint: string) => object} readApi Parsed GitHub API read (readGitHubApi).
 * @returns {string|null}
 */
function lastGreenDevSha(repository, readApi) {
	if (!REPOSITORY_PATTERN.test(repository)) throw new Error('Invalid repository: ' + repository);
	const listing = readApi(
		'/repos/' +
			repository +
			'/actions/workflows/ci.yml/runs?branch=dev&event=push&status=success&per_page=1'
	);
	if (!listing || !Array.isArray(listing.workflow_runs))
		throw new Error('The CI run listing is malformed.');
	if (listing.workflow_runs.length === 0) return null;
	const sha = listing.workflow_runs[0].head_sha;
	if (!SHA_PATTERN.test(sha)) throw new Error('The last green dev run has no valid head SHA.');
	return sha;
}

/** The files changed from the baseline to HEAD, or null when HEAD does not descend from it. */
function changedSince(base) {
	try {
		git(['merge-base', '--is-ancestor', base, 'HEAD']);
	} catch (error) {
		if (error.status === 1) return null;
		throw error;
	}
	return git(['diff', '--name-only', '--no-renames', base, 'HEAD'])
		.split('\n')
		.filter((line) => line !== '');
}

/** Writes lane_windows, lane_macos and lane_linux for the validate job. */
function main(env, output, log, readApi) {
	const manual = {
		windows: env.CI_LANE_WINDOWS,
		macos: env.CI_LANE_MACOS,
		linux: env.CI_LANE_LINUX
	};
	for (const [os, value] of Object.entries(manual))
		if (value !== 'true' && value !== 'false')
			throw new Error('Invalid selected lane for ' + os + ': ' + value);
	let scope = selectScope({
		event: env.CI_EVENT,
		ref: env.CI_REF,
		release: env.CI_RELEASE,
		changed: [],
		named: () => true
	});
	if (env.CI_EVENT === 'push' && env.CI_REF === 'refs/heads/dev' && env.CI_RELEASE === 'false') {
		const base = lastGreenDevSha(env.GITHUB_REPOSITORY, readApi);
		scope = selectScope({
			event: env.CI_EVENT,
			ref: env.CI_REF,
			release: env.CI_RELEASE,
			changed: base === null ? null : changedSince(base),
			named: namedByNativeSource
		});
		log('Native lanes ' + (scope.native ? 'run' : 'left out') + ': ' + scope.reason + '.');
	}
	for (const [os, value] of Object.entries(manual))
		output('lane_' + os + '=' + String(scope.native && value === 'true') + '\n');
}

if (require.main === module) {
	try {
		const { readGitHubApi } = require('./github-api-read.cjs');
		main(
			process.env,
			(text) => process.stdout.write(text),
			(line) => console.error('::notice::' + line),
			(endpoint) => readGitHubApi(endpoint)
		);
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}

module.exports = {
	NATIVE_FREE_DIRECTORIES,
	NATIVE_FREE_ROOT_FILE,
	NATIVE_SOURCE_ROOTS,
	inNativeFreeSources,
	namesOf,
	quotedReadPattern,
	selectScope,
	lastGreenDevSha,
	main
};
