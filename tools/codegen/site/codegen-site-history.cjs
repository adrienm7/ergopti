// tools/codegen/site/codegen-site-history.cjs

/**
 * ==============================================================================
 * MODULE: Site History Generator
 * DESCRIPTION:
 * Writes {site}/content/data/_history/site_history.json at site build: the
 * stable releases from the Git tags (version, date, prerelease count) and
 * the « last updated » date of each module and content source, from Git.
 * The file is not tracked: it changes with every commit, so it lives beside
 * the drift-gated model (codegen-site-content.cjs) instead of inside it.
 *
 * FEATURES & RATIONALE:
 * 1. Git is the source: no release list or date is typed anywhere.
 * 2. Paris time: dates are written in Europe/Paris with their offset, the
 *    maintainer's time zone.
 * 3. Fail fast: a shallow clone or a clone without release tags gives wrong
 *    dates, so the run stops; `--allow-incomplete` writes the file with
 *    `complete: false` and each reason instead, for a build that chose to
 *    publish without history (the page then hides those dates).
 *
 * USAGE:
 *   node {tools.codegen}/site/codegen-site-history.cjs [--allow-incomplete]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const repoPaths = require('../../lib/repo-paths.cjs');
const { loadModules } = require('../../lib/modules/modules.cjs');
const { isolatedGitEnv } = require('../../test/lib/isolated-git-env.cjs');

const ROOT = repoPaths.REPO_ROOT;

/** This generator, as its output and its messages name it. */
const SCRIPT = repoPaths.rel('tools.codegen', 'site', path.basename(__filename));

/** The file this generator writes (ignored by Git). */
const OUTPUT = repoPaths.rel('site', 'content/data/_history/site_history.json');

/** A stable release tag. */
const STABLE_TAG = /^v(\d+)\.(\d+)\.(\d+)$/;

/** A prerelease tag, attached to the stable version it precedes. */
const PRERELEASE_TAG = /^v(\d+\.\d+\.\d+)-[\w.]+$/;

/** The sources whose last change the site quotes beside the modules. */
/** The legal pages, each of which shows the date of its last change. */
const LEGAL = repoPaths.rel('site', 'content/legal');

const SOURCES = Object.freeze([
	// The other modules' competitors.json files sit in folders already listed.
	`${repoPaths.expand('{ergoptia}')}/competitors.json`,
	...['en', 'fr'].flatMap((language) =>
		['notice', 'privacy', 'licences'].map((page) => `${LEGAL}/${language}/${page}.md`)
	),
	repoPaths.rel('site', 'content/data/catalog'),
	repoPaths.rel('layouts.registry'),
	repoPaths.rel('ergoptia.hotstrings_catalogue')
]);

/**
 * Runs Git in Paris time.
 * @param {string} root The repository.
 * @param {string[]} args The arguments.
 * @returns {string} The trimmed output.
 */
function git(root, args) {
	return execFileSync('git', args, {
		cwd: root,
		encoding: 'utf8',
		// A hook's GIT_DIR would point Git at the hook's repository, not at root.
		env: { ...isolatedGitEnv(process.env), TZ: 'Europe/Paris' },
		maxBuffer: 64 * 1024 * 1024
	}).trim();
}

/**
 * The stable releases, newest first, each with its prereleases counted.
 * @param {string} [root] The repository.
 * @returns {{version: string, tag: string, date: string, prereleases: number}[]} The releases.
 */
function releases(root = ROOT) {
	const lines = git(root, [
		'for-each-ref',
		'--format=%(refname:short)\t%(creatordate:iso-strict-local)',
		'refs/tags'
	])
		.split('\n')
		.filter(Boolean)
		.map((line) => line.split('\t'));
	const prereleases = new Map();
	for (const [tag] of lines) {
		const match = PRERELEASE_TAG.exec(tag);
		if (match) prereleases.set(match[1], (prereleases.get(match[1]) || 0) + 1);
	}
	return lines
		.filter(([tag]) => STABLE_TAG.test(tag))
		.map(([tag, date]) => ({
			version: tag.slice(1),
			tag,
			date,
			prereleases: prereleases.get(tag.slice(1)) || 0
		}))
		.sort((a, b) => {
			const [x, y] = [a, b].map((entry) => STABLE_TAG.exec(entry.tag).slice(1).map(Number));
			return y[0] - x[0] || y[1] - x[1] || y[2] - x[2];
		});
}

/**
 * The date of the last commit that touched a path.
 * @param {string} root The repository.
 * @param {string} rel The path.
 * @returns {string|null} The Paris-time date, null when no commit touched it.
 */
function lastUpdated(root, rel) {
	return git(root, ['log', '-1', '--date=iso-strict-local', '--format=%cd', '--', rel]) || null;
}

/**
 * Builds the history.
 * @param {{allowIncomplete?: boolean, root?: string, paths?: string[]}} [options] Whether a
 *   shallow or tagless clone may still write it, the repository, and the paths whose last
 *   change is recorded.
 * @returns {object} The history.
 * @throws {Error} On a shallow or tagless clone unless allowed.
 */
function buildHistory({ allowIncomplete = false, root = ROOT, paths } = {}) {
	const problems = [];
	if (git(root, ['rev-parse', '--is-shallow-repository']) === 'true')
		problems.push('shallow clone: last-updated dates would be the graft date');
	const releaseRows = releases(root);
	if (releaseRows.length === 0) problems.push('no stable release tag (vX.Y.Z) in this clone');
	if (problems.length && !allowIncomplete)
		throw new Error(
			`${problems.join('; ')}. Fetch the history and tags (git fetch --unshallow --tags) or pass --allow-incomplete.`
		);
	const complete = problems.length === 0;
	const tracked = paths || [...loadModules().map((module) => module.dir), ...SOURCES];
	return {
		schema_version: 1,
		generator: SCRIPT,
		time_zone: 'Europe/Paris',
		complete,
		problems,
		head: { commit: git(root, ['rev-parse', 'HEAD']), date: lastUpdated(root, '.') },
		releases: releaseRows,
		last_updated: complete
			? Object.fromEntries([...tracked].sort().map((rel) => [rel, lastUpdated(root, rel)]))
			: {}
	};
}

if (require.main === module) {
	const history = buildHistory({ allowIncomplete: process.argv.includes('--allow-incomplete') });
	const file = path.join(ROOT, OUTPUT);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, `${JSON.stringify(history, null, '\t')}\n`);
	if (!history.complete)
		console.warn(`[WARNING] ${OUTPUT} incomplete: ${history.problems.join('; ')}`);
}

module.exports = Object.freeze({
	OUTPUT,
	STABLE_TAG,
	PRERELEASE_TAG,
	buildHistory,
	releases
});
