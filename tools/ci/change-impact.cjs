// tools/ci/change-impact.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Planner
 * DESCRIPTION:
 * Decides, from the files a push or a pull request changes, which native OS
 * lanes CI must run and which product features the change touches. CI's
 * validate job and the pre-push hook (verify-change) read the same rules, so
 * the lanes a push will run are known before it leaves the machine.
 *
 * FEATURES & RATIONALE:
 * 1. No hand-kept file map. Driver trees and feature domains come from the
 *    paths manifest and change-features; the tools a lane runs are the closure
 *    of what its workflow names (scripts, npm scripts, their relative requires
 *    and the data files they read).
 * 2. Safety rails: shared infrastructure (workflows, manifest/, tools/ci,
 *    tools/lib, the lockfile, toolchain pins) and every unclassified path run
 *    the full matrix. main, publishing runs and manual runs never narrow.
 * 3. A dev push counts each lane's changes from the newest dev push whose
 *    verdict for that lane was green, so a red lane runs again until a push
 *    makes it green, and a queued push a newer one replaced is never lost.
 * 4. A docs, site or driver file that another lane's sources read in a quoted
 *    string keeps that lane (the read guard of the former ci-path-scope).
 * 5. The plan is written to the run summary with the reason of every lane.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { manifest, rel, expand } = require('#paths');
const Features = require('../test/lib/change-features.cjs');

const REPO_ROOT = path.resolve(__dirname, '..', '..');
const LANES = Object.freeze(['windows', 'macos', 'linux']);
const LANE_TITLES = Object.freeze({ windows: 'Windows', macos: 'macOS', linux: 'Linux' });
const APP = Features.APP_ROOT;
const SHARED_TREE = APP + '/_shared/';
const REPOSITORY_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*$/;
const SHA_PATTERN = /^[a-f0-9]{40}$/;
// A dev push older than this many runs is too far back to be a useful baseline.
const BASELINE_RUN_WINDOW = 30;
const VERDICT_JOB = 'Verdict (All mandatory results)';
// Past this many guarded path names, every guarded file counts as read by every lane.
const MAX_GUARDED_NAMES = 1500;

// ==================================================
// ==================================================
// ======= 1/ Path classes ==========================
// ==================================================
// ==================================================

/** Shared infrastructure: a change under one of these runs the full matrix. */
const INFRASTRUCTURE_PREFIXES = Object.freeze([
	rel('github') + '/',
	'manifest/',
	rel('tools.ci') + '/',
	rel('tools.lib') + '/'
]);
/** Root files every lane installs or resolves its toolchain from. */
const INFRASTRUCTURE_FILES = Object.freeze([
	'package.json',
	'package-lock.json',
	'.node-version',
	'pyproject.toml',
	'uv.lock'
]);
/** Folders no lane builds, packages or tests by default. */
const DOCS_PREFIXES = Object.freeze([
	rel('docs') + '/',
	rel('agents') + '/',
	'.claude/',
	'.husky/',
	rel('github') + '/ISSUE_TEMPLATE/',
	expand('{ergoptia.docs}') + '/'
]);
/** Markdown and licence files at the repository root. */
const DOCS_ROOT_FILE = /^(?:[^/]+\.md|LICENSE)$/;
const SITE_PREFIX = rel('site') + '/';

/**
 * The driver tree a path belongs to, or null.
 * @param {string} file Repo-relative POSIX path.
 * @returns {string|null} windows, macos or linux.
 */
function driverTreeOf(file) {
	return LANES.find((lane) => file.startsWith(APP + '/' + lane + '/')) || null;
}

/**
 * The lanes that execute an application file: shared AutoHotkey only Windows,
 * shared Lua macOS and Linux, a driver tree its own driver, anything else all.
 * verify-change selects its local driver suites through the same rule.
 * @param {string} file Repo-relative POSIX path.
 * @returns {string[]} Lane names.
 */
function lanesOfAppFile(file) {
	if (file.startsWith(SHARED_TREE) && file.endsWith('.ahk')) return ['windows'];
	if (file.startsWith(SHARED_TREE) && file.endsWith('.lua')) return ['macos', 'linux'];
	const own = driverTreeOf(file);
	return own ? [own] : [...LANES];
}

/**
 * Classifies one changed file.
 * @param {string} file Repo-relative POSIX path.
 * @param {object} ports
 * @param {string[]} ports.domains Feature domains (change-features).
 * @param {Record<string, Set<string>>} ports.closure Tools files each lane runs.
 * @param {(name: string, lane: string, shared?: boolean) => boolean} ports.named
 *   Whether a source the lane executes reads the path in a quoted string
 *   (with shared false, a driver tree or lane workflow source only).
 * @returns {{kind: string, lanes: string[], full: boolean, features: string[], reason: string}}
 */
function classifyFile(file, { domains, closure, named }) {
	const readers = (names) => LANES.filter((lane) => names.some((name) => named(name, lane)));
	if (
		INFRASTRUCTURE_FILES.includes(file) ||
		INFRASTRUCTURE_PREFIXES.some((p) => file.startsWith(p))
	)
		return result('infrastructure', [...LANES], true, [], 'shared infrastructure');
	if (DOCS_PREFIXES.some((p) => file.startsWith(p)) || DOCS_ROOT_FILE.test(file)) {
		const lanes = readers(namesOf(file));
		return result('docs', lanes, false, [], lanes.length ? 'read by a lane source' : 'docs');
	}
	if (file.startsWith(SITE_PREFIX)) {
		const lanes = readers(namesOf(file));
		return result('site', lanes, false, [], lanes.length ? 'read by a lane source' : 'site');
	}
	if (file.startsWith(APP + '/')) {
		const features = Features.domainsOfFile(file, domains);
		const own = driverTreeOf(file);
		if (own) {
			// Another driver reading this tree in a quoted string runs too; the
			// tree root itself is too broad a name to count as such a read.
			const deeper = namesOf(file).filter((name) => name.length > (APP + '/' + own).length);
			const others = LANES.filter(
				(lane) => lane !== own && deeper.some((name) => named(name, lane, false))
			);
			return result('driver', [own, ...others], false, features, own + ' driver tree');
		}
		const lanes = lanesOfAppFile(file);
		return result('shared', lanes, false, features, 'shared application tree');
	}
	if (file.startsWith(rel('tools') + '/')) {
		const lanes = LANES.filter((lane) => closure[lane].has(file));
		return result('tools', lanes, false, [], lanes.length ? 'run by the lane' : 'Common only');
	}
	return result('unclassified', [...LANES], true, [], 'unclassified path');
}

/** Builds one classification record. */
function result(kind, lanes, full, features, reason) {
	return { kind, lanes: LANES.filter((lane) => lanes.includes(lane)), full, features, reason };
}

/**
 * The strings a source would use to read a file: the path and each of its
 * parent directories below the top one.
 * @param {string} file Repo-relative path.
 * @returns {string[]} Longest first.
 */
function namesOf(file) {
	const parts = file.split('/');
	return parts
		.map((_, index) => parts.slice(0, index + 1).join('/'))
		.filter((name, index) => index > 0 || name === file)
		.reverse();
}

// ==================================================
// ==================================================
// ======= 2/ The plan ==============================
// ==================================================
// ==================================================

/**
 * Plans the lanes of a set of changed files.
 * @param {string[]} files Changed repo-relative paths.
 * @param {object} ports See classifyFile.
 * @returns {{full: boolean, lanes: Record<string, boolean>, features: string[],
 *   reasons: Record<string, string>, files: object[]}}
 */
function planImpact(files, ports) {
	const records = files.map((file) => ({ file, ...classifyFile(file, ports) }));
	const lanes = Object.fromEntries(LANES.map((lane) => [lane, false]));
	const reasons = Object.fromEntries(LANES.map((lane) => [lane, 'not affected']));
	for (const record of records)
		for (const lane of record.lanes)
			if (!lanes[lane]) {
				lanes[lane] = true;
				reasons[lane] = record.file + ' (' + record.reason + ')';
			}
	const features = [...new Set(records.flatMap((record) => record.features))].sort();
	return { full: records.some((record) => record.full), lanes, features, reasons, files: records };
}

/**
 * Whether a run may narrow its lanes: a non-publishing dev push or a pull
 * request. main, releases and manual runs keep their full selection.
 * @param {{event: string, ref: string, release: string}} run
 * @returns {{narrow: boolean, reason: string}}
 */
function narrowing({ event, ref, release }) {
	if (release !== 'false') return { narrow: false, reason: 'a publishing run runs every lane' };
	if (event === 'pull_request') return { narrow: true, reason: 'pull request' };
	if (event === 'push' && ref === 'refs/heads/dev') return { narrow: true, reason: 'dev push' };
	return { narrow: false, reason: 'only a dev push or a pull request narrows the lanes' };
}

// ==================================================
// ==================================================
// ======= 3/ Repository ports ======================
// ==================================================
// ==================================================

/** Runs git in the checkout and returns its output. */
function git(args, options = {}) {
	return execFileSync('git', args, {
		cwd: REPO_ROOT,
		encoding: 'utf8',
		maxBuffer: 1 << 28,
		stdio: ['ignore', 'pipe', 'pipe'],
		...options
	});
}

/** Lists the tracked files under a folder. */
function trackedUnder(prefix) {
	return git(['ls-files', '-z', '--', prefix])
		.split('\0')
		.filter((line) => line !== '');
}

const CODE_FILE = /\.(?:cjs|mjs|js|sh|ps1|py)$/;
const TOOLS_MENTION = /\{tools(?:\.[a-z]+)?\}\/[A-Za-z0-9_./-]+|tools\/[A-Za-z0-9_./-]+/g;
const RELATIVE_REQUIRE = /(?:require\(|import\(|from\s)\s*['"](\.{1,2}\/[^'"]+)['"]/g;
const DIRNAME_JOIN = /path\.(?:join|resolve)\(\s*__dirname\s*,([^)]*)\)/g;

/**
 * The tools files a text names: tools/ paths, manifest placeholders, and
 * relative requires or __dirname joins resolved from the file's folder.
 * @param {string} text File text.
 * @param {string} from Repo-relative path of the text, for relative paths.
 * @param {{files: Set<string>, folders: Map<string, string[]>}} tools Tracked tools files.
 * @returns {string[]}
 */
function toolsNamedBy(text, from, tools) {
	const found = new Set();
	const admit = (candidate) => {
		const clean = path.posix.normalize(candidate).replace(/[.,;:)/]+$/, '');
		for (const suffix of ['', '.cjs', '.js', '.mjs', '.json', '/index.cjs', '/index.js'])
			if (tools.files.has(clean + suffix)) return found.add(clean + suffix);
		// A folder named as a whole (tools/test/fixtures/x) brings the files
		// under it; a top folder (tools/test) is prose, not a read.
		if (clean.split('/').length >= 3)
			for (const file of tools.folders.get(clean) || []) found.add(file);
	};
	for (const match of text.matchAll(TOOLS_MENTION)) {
		let mention = match[0];
		if (mention.startsWith('{')) {
			try {
				mention = expand(mention);
			} catch {
				continue;
			}
		}
		admit(mention);
	}
	const folder = path.posix.dirname(from);
	for (const match of text.matchAll(RELATIVE_REQUIRE)) admit(path.posix.join(folder, match[1]));
	for (const match of text.matchAll(DIRNAME_JOIN)) {
		const parts = [...match[1].matchAll(/['"]([^'"]+)['"]/g)].map((part) => part[1]);
		if (parts.length > 0) admit(path.posix.join(folder, ...parts));
	}
	return [...found];
}

/**
 * The npm scripts a text runs, followed through package.json.
 * @param {string} text Workflow or script text.
 * @param {Record<string, string>} scripts package.json scripts.
 * @returns {string[]} Script command lines.
 */
function npmScriptsOf(text, scripts) {
	const commands = [];
	const seen = new Set();
	const visit = (body) => {
		for (const match of body.matchAll(
			/npm(?:\s+run(?:-script)?|\s+(test))\s*([A-Za-z0-9:_.-]*)/g
		)) {
			const name = match[1] ? 'test' : match[2];
			if (!name || seen.has(name) || !Object.hasOwn(scripts, name)) continue;
			seen.add(name);
			commands.push(scripts[name]);
			visit(scripts[name]);
		}
	};
	visit(text);
	return commands;
}

/**
 * Computes, for each lane, the tools files its run reads: what its workflow,
 * its composite action and its driver tree name, their npm scripts, and the
 * transitive requires of every reached script. A data file a reached script
 * names by its basename joins too.
 * @returns {Record<string, Set<string>>}
 */
function laneToolClosure() {
	const tools = toolsIndex(trackedUnder(rel('tools')));
	const scripts = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'package.json'), 'utf8')).scripts;
	const read = (file) => {
		const absolute = path.join(REPO_ROOT, file);
		return fs.existsSync(absolute) ? fs.readFileSync(absolute, 'utf8') : '';
	};
	const sharedMentions = mentionsIn([APP + '/_shared', rel('packages')]);
	const texts = new Map();
	const readOnce = (file) => {
		if (!texts.has(file)) texts.set(file, read(file));
		return texts.get(file);
	};
	// A script's own reads do not depend on the lane: computed once.
	const deps = new Map();
	const depsOf = (file) => {
		if (!deps.has(file)) {
			const text = readOnce(file);
			const named = toolsNamedBy(text, file, tools);
			for (const command of npmScriptsOf(text, scripts))
				named.push(...toolsNamedBy(command, 'package.json', tools));
			deps.set(file, named);
		}
		return deps.get(file);
	};
	const spellings = new Map();
	const spelledIn = (file) => {
		if (!spellings.has(file))
			spellings.set(
				file,
				readOnce(file)
					.split(/[^A-Za-z0-9_.-]+/)
					.filter((word) => word.includes('.'))
			);
		return spellings.get(file);
	};
	const closure = {};
	for (const lane of LANES) {
		const entries = [
			rel('github.workflows', 'ci-' + lane + '.yml'),
			rel('github') + '/actions/build-' + lane + '/action.yml'
		];
		const reached = new Set();
		const queue = [];
		const reach = (file) => {
			if (!reached.has(file)) {
				reached.add(file);
				queue.push(file);
			}
		};
		for (const entry of entries) {
			const text = read(entry);
			for (const file of toolsNamedBy(text, entry, tools)) reach(file);
			for (const command of npmScriptsOf(text, scripts))
				for (const file of toolsNamedBy(command, 'package.json', tools)) reach(file);
		}
		for (const file of toolsNamedBy(
			[...sharedMentions, ...mentionsIn([APP + '/' + lane])].join('\n'),
			'package.json',
			tools
		))
			reach(file);
		while (queue.length > 0) {
			const file = queue.shift();
			if (!CODE_FILE.test(file)) continue;
			for (const named of depsOf(file)) reach(named);
		}
		const spelled = new Set();
		for (const file of reached)
			if (CODE_FILE.test(file)) for (const word of spelledIn(file)) spelled.add(word);
		for (const file of tools.files) {
			if (reached.has(file) || CODE_FILE.test(file)) continue;
			if (spelled.has(path.posix.basename(file))) reached.add(file);
		}
		closure[lane] = reached;
	}
	return closure;
}

/**
 * Indexes the tracked tools files and, for each folder, the files under it.
 * @param {string[]} files Tracked tools files.
 * @returns {{files: Set<string>, folders: Map<string, string[]>}}
 */
function toolsIndex(files) {
	const folders = new Map();
	for (const file of files) {
		const parts = file.split('/');
		for (let depth = 1; depth < parts.length; depth += 1) {
			const folder = parts.slice(0, depth).join('/');
			if (!folders.has(folder)) folders.set(folder, []);
			folders.get(folder).push(file);
		}
	}
	return { files: new Set(files), folders };
}

/** The distinct tools/ mentions inside tracked folders, read through git grep. */
function mentionsIn(roots) {
	try {
		return [
			...new Set(
				git(['grep', '-h', '-o', '-E', 'tools/[A-Za-z0-9_./-]+', '--', ...roots])
					.split('\n')
					.filter((line) => line !== '')
			)
		];
	} catch (error) {
		if (error.status === 1) return [];
		throw error;
	}
}

/**
 * The extended pattern of a quoted read of a path: the path alone, or the start
 * of a longer one, inside a quoted string. Prose and Markdown code spans read nothing.
 * @param {string} name Repository-relative path or folder.
 * @returns {string}
 */
function quotedReadPattern(name) {
	const quotes = '["\']';
	return quotes + name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '(/[^"\']*)?' + quotes;
}

/**
 * The manifest anchor ids of each repository path. A driver reads a
 * folder through its id (repo_paths.dir('docs.memory')) as well as its path.
 * @returns {Map<string, string[]>} Path to ids.
 */
function idsByPath() {
	const byPath = new Map();
	// A bare root id (site, docs, tools) is a common word, not a read of the folder.
	for (const id of Object.keys(manifest.anchors)) {
		const target = rel(id);
		if (!byPath.has(target)) byPath.set(target, []);
		byPath.get(target).push(id);
	}
	return byPath;
}

/** The generated projections of the manifest, which spell every path without reading it. */
function manifestProjections(roots) {
	try {
		return git(['grep', '-l', '-F', 'AUTO-GENERATED from manifest/paths.json', '--', ...roots])
			.split('\n')
			.filter((line) => line !== '');
	} catch (error) {
		if (error.status === 1) return [];
		throw error;
	}
}

/**
 * The lanes that execute a file reading a path, and whether it is shared code.
 * @param {string} reader Repo-relative path of the reading file.
 * @returns {{lanes: string[], shared: boolean}}
 */
function readerLanes(reader) {
	for (const lane of LANES)
		if (reader === rel('github.workflows', 'ci-' + lane + '.yml'))
			return { lanes: [lane], shared: false };
	if (reader.startsWith(APP + '/'))
		return { lanes: lanesOfAppFile(reader), shared: driverTreeOf(reader) === null };
	return { lanes: [...LANES], shared: true };
}

/**
 * Builds the quoted-read port: one git grep over the lanes' sources (the
 * driver trees and lane workflows, the shared tree and packages) for every
 * name of the candidate files and every manifest id of those names. A read
 * counts for the lanes that execute the reading file.
 * @param {string[]} files Changed files the guard applies to.
 * @returns {(name: string, lane: string, shared?: boolean) => boolean} With
 *   shared false, only a read from a driver tree or a lane workflow counts.
 */
function quotedReadPort(files) {
	const names = [...new Set(files.flatMap(namesOf))];
	if (names.length === 0) return () => false;
	// git grep slows down sharply past a few thousand patterns: a change that
	// large counts as read by every lane rather than stall the plan.
	if (names.length > MAX_GUARDED_NAMES) return () => true;
	const ids = idsByPath();
	const spellings = names.flatMap((name) => [name, ...(ids.get(name) || [])]);
	const roots = [
		...LANES.map((lane) => APP + '/' + lane),
		APP + '/_shared',
		rel('packages'),
		...LANES.map((lane) => rel('github.workflows', 'ci-' + lane + '.yml'))
	];
	const patternFile = path.join(os.tmpdir(), 'change-impact-' + process.pid + '.txt');
	fs.writeFileSync(patternFile, spellings.map(quotedReadPattern).join('\n') + '\n', 'utf8');
	let output = '';
	try {
		output = git([
			'grep',
			'-o',
			'-E',
			'-f',
			patternFile,
			'--',
			...roots,
			':(exclude,glob)**/*.md',
			...manifestProjections(roots).map((file) => ':(exclude)' + file)
		]);
	} catch (error) {
		if (error.status !== 1) throw error;
	} finally {
		fs.rmSync(patternFile, { force: true });
	}
	const reads = [];
	for (const line of output.split('\n')) {
		const match = line.match(/^(.+?):(["'])(.*)\2$/);
		if (match) reads.push({ read: match[3], ...readerLanes(match[1]) });
	}
	const under = (name, read) => read === name || read.startsWith(name + '/');
	return (name, lane, shared = true) =>
		reads.some(
			(entry) =>
				entry.lanes.includes(lane) &&
				(shared || !entry.shared) &&
				(under(name, entry.read) || (ids.get(name) || []).some((id) => under(id, entry.read)))
		);
}

/**
 * The repository ports for a set of changed files.
 * @param {string[]} files Changed files.
 * @returns {object} classifyFile ports.
 */
function repositoryPorts(files) {
	const guarded = files.filter(
		(file) =>
			file.startsWith(SITE_PREFIX) ||
			driverTreeOf(file) !== null ||
			DOCS_PREFIXES.some((p) => file.startsWith(p)) ||
			DOCS_ROOT_FILE.test(file)
	);
	return {
		domains: Features.featureDomains(REPO_ROOT),
		closure: laneToolClosure(),
		named: quotedReadPort(guarded)
	};
}

/** The files changed from a base to HEAD, or null when HEAD does not descend from it. */
function changedSince(base) {
	try {
		git(['merge-base', '--is-ancestor', base, 'HEAD']);
	} catch (error) {
		if (error.status === 1 || error.status === 128) return null;
		throw error;
	}
	return git(['diff', '--name-only', '--no-renames', '-z', base, 'HEAD'])
		.split('\0')
		.filter((line) => line !== '');
}

// ==================================================
// ==================================================
// ======= 4/ Lane baselines ========================
// ==================================================
// ==================================================

/**
 * For each lane, the head of the newest dev push whose verdict for that lane
 * succeeded, or null when none of the last runs proves the lane green.
 * @param {string} repository owner/name.
 * @param {(endpoint: string) => object} readApi Parsed GitHub API read.
 * @param {(sha: string) => boolean} descends Whether HEAD descends from a commit.
 * @returns {Record<string, string|null>}
 */
function laneBaselines(repository, readApi, descends) {
	if (!REPOSITORY_PATTERN.test(repository)) throw new Error('Invalid repository: ' + repository);
	const prefix = '/repos/' + repository + '/actions';
	const listing = readApi(
		prefix +
			'/workflows/ci.yml/runs?branch=dev&event=push&status=completed&per_page=' +
			BASELINE_RUN_WINDOW
	);
	if (!listing || !Array.isArray(listing.workflow_runs))
		throw new Error('The CI run listing is malformed.');
	const baselines = Object.fromEntries(LANES.map((lane) => [lane, null]));
	for (const run of listing.workflow_runs) {
		if (LANES.every((lane) => baselines[lane] !== null)) break;
		if (!SHA_PATTERN.test(run.head_sha)) throw new Error('A dev run has no valid head SHA.');
		if (run.conclusion === 'cancelled' || !descends(run.head_sha)) continue;
		const green = greenLaneVerdicts(prefix + '/runs/' + run.id + '/jobs?filter=latest', readApi);
		for (const lane of LANES)
			if (baselines[lane] === null && green.has(lane)) baselines[lane] = run.head_sha;
	}
	return baselines;
}

/** The lanes whose verdict job succeeded in one run, read page by page. */
function greenLaneVerdicts(endpoint, readApi) {
	const { API_PAGE_SIZE } = require('./github-api-page.cjs');
	const green = new Set();
	for (let page = 1, seen = 0; ; page += 1) {
		const answer = readApi(endpoint + '&per_page=' + API_PAGE_SIZE + '&page=' + page);
		if (!answer || !Array.isArray(answer.jobs) || typeof answer.total_count !== 'number')
			throw new Error('The CI job listing is malformed.');
		for (const job of answer.jobs)
			for (const lane of LANES)
				if (job.name === LANE_TITLES[lane] + ' / ' + VERDICT_JOB && job.conclusion === 'success')
					green.add(lane);
		seen += answer.jobs.length;
		if (answer.jobs.length === 0 || seen >= answer.total_count) return green;
	}
}

// ==================================================
// ==================================================
// ======= 5/ CI entry point ========================
// ==================================================
// ==================================================

/**
 * Plans the lanes of one CI run and writes lane_windows, lane_macos and
 * lane_linux; a lane the manual selection left out stays out.
 * @param {object} env Process environment.
 * @param {object} io
 * @param {(text: string) => void} io.output GITHUB_OUTPUT writer.
 * @param {(text: string) => void} io.summary Run summary writer.
 * @param {(line: string) => void} io.log Annotation writer.
 * @param {(endpoint: string) => object} io.readApi Parsed GitHub API read.
 * @param {object} [io.repo] Repository seams for the tests.
 */
function main(env, io) {
	const repo = io.repo || { changedSince, repositoryPorts };
	const selected = {};
	for (const lane of LANES) {
		const value = env['CI_LANE_' + lane.toUpperCase()];
		if (value !== 'true' && value !== 'false')
			throw new Error('Invalid selected lane for ' + lane + ': ' + value);
		selected[lane] = value === 'true';
	}
	const scope = narrowing({ event: env.CI_EVENT, ref: env.CI_REF, release: env.CI_RELEASE });
	const rows = [];
	let features = [];
	const lanes = { ...selected };
	if (!scope.narrow) {
		for (const lane of LANES)
			rows.push([lane, selected[lane], selected[lane] ? scope.reason : 'not selected']);
	} else {
		// One changed-file set per distinct baseline: a pull request has one,
		// a dev push one per lane.
		let bases;
		if (env.CI_EVENT === 'pull_request') {
			if (!SHA_PATTERN.test(env.CI_PR_BASE || '')) throw new Error('Invalid pull request base.');
			bases = Object.fromEntries(LANES.map((lane) => [lane, env.CI_PR_BASE]));
		} else {
			bases = laneBaselines(
				env.GITHUB_REPOSITORY,
				io.readApi,
				(sha) => repo.changedSince(sha) !== null
			);
		}
		const plans = new Map();
		for (const lane of LANES) {
			if (!selected[lane]) {
				rows.push([lane, false, 'not selected']);
				continue;
			}
			const base = bases[lane];
			if (base === null) {
				rows.push([
					lane,
					true,
					'no green ' + LANE_TITLES[lane] + ' verdict among the last dev pushes'
				]);
				continue;
			}
			if (!plans.has(base)) {
				const files = repo.changedSince(base);
				plans.set(
					base,
					files === null ? null : { files, plan: planImpact(files, repo.repositoryPorts(files)) }
				);
			}
			const entry = plans.get(base);
			if (entry === null) {
				rows.push([lane, true, 'HEAD does not descend from ' + base.slice(0, 12)]);
				continue;
			}
			if (entry.files.length === 0) {
				lanes[lane] = false;
				rows.push([lane, false, 'not affected (no change since ' + base.slice(0, 12) + ')']);
				continue;
			}
			features = [...new Set([...features, ...entry.plan.features])].sort();
			lanes[lane] = entry.plan.lanes[lane];
			rows.push([
				lane,
				lanes[lane],
				(lanes[lane] ? entry.plan.reasons[lane] : 'not affected') +
					' — ' +
					entry.files.length +
					' file(s) since ' +
					base.slice(0, 12)
			]);
		}
	}
	for (const [lane, runs, reason] of rows)
		io.log(LANE_TITLES[lane] + ' lane ' + (runs ? 'runs' : 'skipped') + ': ' + reason + '.');
	io.summary(summaryTable(scope, rows, features));
	for (const lane of LANES) io.output('lane_' + lane + '=' + String(lanes[lane]) + '\n');
	return lanes;
}

/**
 * The nightly backstop: dispatches a full CI run of dev unless a run on the
 * current dev head already passed every native lane verdict.
 * @param {string} repository owner/name.
 * @param {object} io
 * @param {(endpoint: string) => object} io.readApi Parsed GitHub API read.
 * @param {() => void} io.dispatch Starts `ci.yml` on dev with every lane.
 * @param {(line: string) => void} io.log Annotation writer.
 * @returns {boolean} Whether a run was dispatched.
 */
function nightly(repository, { readApi, dispatch, log }) {
	if (!REPOSITORY_PATTERN.test(repository)) throw new Error('Invalid repository: ' + repository);
	const prefix = '/repos/' + repository;
	const head = readApi(prefix + '/commits/dev');
	if (!head || !SHA_PATTERN.test(head.sha)) throw new Error('The dev head is malformed.');
	const listing = readApi(
		prefix + '/actions/workflows/ci.yml/runs?branch=dev&head_sha=' + head.sha + '&per_page=20'
	);
	if (!listing || !Array.isArray(listing.workflow_runs))
		throw new Error('The CI run listing is malformed.');
	for (const run of listing.workflow_runs) {
		if (run.status !== 'completed' && run.event === 'workflow_dispatch') {
			log(
				'A manual full run of ' +
					head.sha.slice(0, 12) +
					' is already in progress: nothing dispatched.'
			);
			return false;
		}
		if (run.status !== 'completed') continue;
		const green = greenLaneVerdicts(
			prefix + '/actions/runs/' + run.id + '/jobs?filter=latest',
			readApi
		);
		if (LANES.every((lane) => green.has(lane))) {
			log(
				'Run ' +
					run.id +
					' already passed every lane on ' +
					head.sha.slice(0, 12) +
					': nothing dispatched.'
			);
			return false;
		}
	}
	dispatch();
	log('Dispatched a full CI run of dev at ' + head.sha.slice(0, 12) + '.');
	return true;
}

/** Renders the plan for the run summary. */
function summaryTable(scope, rows, features) {
	const escape = (text) => String(text).replace(/\|/g, '\\|');
	return [
		'## Change impact plan',
		'',
		'Scope: ' +
			(scope.narrow
				? 'narrowed to the changed files (' + scope.reason + ')'
				: 'full (' + scope.reason + ')') +
			'.',
		'Common always runs. A nightly full run on dev catches what a narrowed run left out.',
		'',
		'| Lane | Decision | Why |',
		'| --- | --- | --- |',
		...rows.map(
			([lane, runs, reason]) =>
				'| ' +
				LANE_TITLES[lane] +
				' | ' +
				(runs ? 'runs' : 'skipped') +
				' | ' +
				escape(reason) +
				' |'
		),
		'',
		features.length
			? 'Features touched: ' + features.join(', ') + '.'
			: 'No feature domain touched.',
		''
	].join('\n');
}

if (require.main === module) {
	try {
		const { readGitHubApi } = require('./github-api-read.cjs');
		const [command, ...rest] = process.argv.slice(2);
		if (command === 'ci' && rest.length === 0) {
			main(process.env, {
				output: (text) => process.stdout.write(text),
				summary: (text) =>
					process.env.GITHUB_STEP_SUMMARY &&
					fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, text),
				log: (line) => console.error('::notice::' + line),
				readApi: (endpoint) => readGitHubApi(endpoint)
			});
		} else if (command === 'nightly' && rest.length === 0) {
			nightly(process.env.GITHUB_REPOSITORY, {
				readApi: (endpoint) => readGitHubApi(endpoint),
				dispatch: () =>
					execFileSync('gh', ['workflow', 'run', 'ci.yml', '--ref', 'dev', '-f', 'os_lanes=all'], {
						stdio: 'inherit'
					}),
				log: (line) => console.error('::notice::' + line)
			});
		} else if (command === 'plan' && rest.length === 1) {
			const files = changedSince(rest[0]);
			if (files === null) throw new Error('HEAD does not descend from ' + rest[0]);
			const plan = planImpact(files, repositoryPorts(files));
			process.stdout.write(JSON.stringify({ ...plan, files: undefined }, null, 2) + '\n');
		} else {
			throw new Error('Usage: node tools/ci/change-impact.cjs ci | nightly | plan <base>');
		}
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}

module.exports = {
	LANES,
	INFRASTRUCTURE_PREFIXES,
	INFRASTRUCTURE_FILES,
	DOCS_PREFIXES,
	classifyFile,
	lanesOfAppFile,
	namesOf,
	quotedReadPattern,
	toolsNamedBy,
	npmScriptsOf,
	planImpact,
	narrowing,
	laneBaselines,
	nightly,
	laneToolClosure,
	quotedReadPort,
	MAX_GUARDED_NAMES,
	toolsIndex,
	repositoryPorts,
	summaryTable,
	main
};
