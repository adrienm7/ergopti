// tools/codegen/site/codegen-site-history.cjs

/**
 * ==============================================================================
 * MODULE: Site History Generator
 * DESCRIPTION:
 * Writes {site}/content/data/_history/site_history.json at site build: the
 * stable releases from the Git tags (version, date, prerelease count) and
 * the « last updated » date of each module and content source, and the
 * publication date of each Learn post (the first commit of the phrases its
 * front matter names, or the release of its changelog versions), from Git.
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

/** The written content whose posts carry a `history` front matter. */
const LEARN = repoPaths.rel('site', 'content/learn');

/** A release version a post names in `changelog`: « 2.1 » or « 2.1.0 ». */
const CHANGELOG_VERSION = /^\d+\.\d+(?:\.\d+)?$/;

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
 * Reads one front matter scalar, plain or quoted.
 * @param {string} raw The text after the key or the dash.
 * @returns {string} The value.
 */
function frontMatterScalar(raw) {
	const value = raw.trim();
	if (/^'.*'$/.test(value)) return value.slice(1, -1).replace(/''/g, "'");
	if (/^".*"$/.test(value)) return JSON.parse(value);
	return value;
}

/** Appends one line of a `changelog` block to its versions. */
function readChangelogLine(line, changelog, where) {
	const item = /^\s+-\s+(.+)$/.exec(line);
	if (!item) throw new Error(`${where}: unreadable changelog line « ${line} »`);
	changelog.push(frontMatterScalar(item[1]));
}

/** Reads one line of a `history` block: a new entry, or a field of the last one. `removed` is for
 *  the content's check: Git dates a file that is gone like any other. */
function readHistoryLine(line, history, where) {
	const item = /^\s+-\s+(path|text):\s*(.+)$/.exec(line);
	const field = /^\s+(path|text|removed):\s*(.+)$/.exec(line);
	if (item) history.push({ [item[1]]: frontMatterScalar(item[2]) });
	else if (field && history.length)
		history[history.length - 1][field[1]] = frontMatterScalar(field[2]);
	else throw new Error(`${where}: unreadable history line « ${line} »`);
}

/** Throws on a history entry without its path or text, or a changelog that is no version. */
function checkFrontMatterHistory({ history, changelog }, where) {
	for (const entry of history)
		if (typeof entry.path !== 'string' || typeof entry.text !== 'string')
			throw new Error(`${where}: a history entry needs both path and text`);
	for (const version of changelog)
		if (!CHANGELOG_VERSION.test(version))
			throw new Error(`${where}: changelog « ${version} » is not a version`);
}

/**
 * Reads the `history` and `changelog` blocks of a post's front matter: the
 * two shapes the Learn content writes, read strictly rather than through a
 * general YAML parser.
 * @param {string} text The post.
 * @param {string} where Its path, for errors.
 * @returns {{history: {path: string, text: string}[], changelog: string[]}} The blocks.
 * @throws {Error} On a block the reader cannot read.
 */
function frontMatterHistory(text, where) {
	const match = /^---\n([\s\S]*?)\n---\n/.exec(text.replace(/\r\n/g, '\n'));
	if (!match) throw new Error(`${where}: no front matter`);
	const history = [];
	const changelog = [];
	let block = null;
	for (const line of match[1].split('\n')) {
		const top = /^([a-z_]+):\s*(.*)$/.exec(line);
		if (top) {
			block = ['history', 'changelog'].includes(top[1]) ? top[1] : null;
			if (block === 'changelog' && top[2].startsWith('['))
				changelog.push(...JSON.parse(top[2]).map(String));
			else if (block && top[2]) throw new Error(`${where}: ${block} must be a list`);
		} else if (block && line.trim()) {
			if (block === 'changelog') readChangelogLine(line, changelog, where);
			else readHistoryLine(line, history, where);
		}
	}
	checkFrontMatterHistory({ history, changelog }, where);
	return { history, changelog };
}

/**
 * The publication date of every Learn post: the earliest of the commits that
 * first added each phrase of its `history` and of the releases its
 * `changelog` names.
 * @param {string} root The repository.
 * @param {{version: string, date: string}[]} releaseRows The stable releases.
 * @returns {Record<string, {published: string, evidence: object[]}>} By « locale/slug ».
 * @throws {Error} On a phrase no commit added or a version no release carries.
 */
function postDates(root, releaseRows) {
	const learn = path.join(root, LEARN);
	if (!fs.existsSync(learn)) return {};
	const out = {};
	for (const locale of fs.readdirSync(learn).sort()) {
		const posts = path.join(learn, locale, 'posts');
		if (!fs.existsSync(posts)) continue;
		for (const name of fs
			.readdirSync(posts)
			.filter((file) => file.endsWith('.md'))
			.sort()) {
			const rel = `${LEARN}/${locale}/posts/${name}`;
			const { history, changelog } = frontMatterHistory(
				fs.readFileSync(path.join(posts, name), 'utf8'),
				rel
			);
			const evidence = [];
			for (const entry of history) {
				// Newest first, the oldest read last: --reverse makes --follow lose the renames.
				const date = git(root, [
					'log',
					'--follow',
					'--date=iso-strict-local',
					'--format=%ad',
					'-S',
					entry.text,
					'--',
					entry.path
				])
					.split('\n')
					.at(-1);
				if (!date) throw new Error(`${rel}: no commit added « ${entry.text} » to ${entry.path}`);
				evidence.push({ path: entry.path, text: entry.text, date });
			}
			for (const version of changelog) {
				// « 2.1 » is its first release, 2.1.0 or the lowest 2.1.x tagged. The rows
				// come newest first: reversed, the stable sort leaves the lowest number
				// ahead of the others tagged at the same instant.
				const release = releaseRows
					.filter((row) => row.version === version || row.version.startsWith(`${version}.`))
					.reverse()
					.sort((a, b) => a.date.localeCompare(b.date))[0];
				if (!release) throw new Error(`${rel}: no stable release tag for version ${version}`);
				evidence.push({ version, tag: release.tag, date: release.date });
			}
			if (evidence.length === 0) continue;
			const published = evidence
				.map((entry) => entry.date)
				.reduce((a, b) => (Date.parse(b) < Date.parse(a) ? b : a));
			out[`${locale}/${name.slice(0, -3)}`] = { published, evidence };
		}
	}
	return out;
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
			: {},
		// A shallow clone would date every phrase at its graft: no post date then.
		posts: complete ? postDates(root, releaseRows) : {}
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
	LEARN,
	STABLE_TAG,
	PRERELEASE_TAG,
	buildHistory,
	frontMatterHistory,
	releases
});
