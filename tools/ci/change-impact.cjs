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
 * 2. Safety rails: shared infrastructure (workflows, the manifests, the CI and
 *    library tools, the lockfile, toolchain pins) and every unclassified path run
 *    the full matrix. main, publishing runs and manual runs never narrow.
 * 3. A dev push counts each lane's changes from the newest dev push whose
 *    verdict for that lane was green, so a red lane runs again until a push
 *    makes it green, and a queued push a newer one replaced is never lost.
 * 4. A docs, site or driver file that another lane's sources read in a quoted
 *    string keeps that lane (the read guard of the former ci-path-scope).
 * 5. The plan is written to the run summary with the reason of every lane.
 * 6. Common's site chain (Shared UI and Studio E2E, both site builds, their
 *    browser tests, accessibility shards and judge) runs only when a changed
 *    file can reach a site page or a shared UI window: the site and web
 *    sources, the shared tree's UI, data and locales, the tools its jobs run,
 *    and any docs or driver file a site source reads. It counts from the
 *    newest dev push whose site judge passed, like a lane.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { manifest, rel, expand } = require('#paths');
const Features = require('../test/lib/change-features.cjs');
const UnitScope = require('./unit-scope.cjs');

const REPO_ROOT = require('../lib/repo-paths.cjs').REPO_ROOT;
const LANES = Object.freeze(['windows', 'macos', 'linux']);
const LANE_TITLES = Object.freeze({ windows: 'Windows', macos: 'macOS', linux: 'Linux' });
const APP = Features.APP_ROOT;
const SHARED_TREE = APP + '/_shared/';
const REPOSITORY_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*$/;
const SHA_PATTERN = /^[a-f0-9]{40}$/;
// A dev push older than this many runs is too far back to be a useful baseline.
const BASELINE_RUN_WINDOW = 30;
// Runs whose jobs are read together: the newest ones mostly answer for every lane.
const BASELINE_READ_AHEAD = 10;
const VERDICT_JOB = 'Verdict (All mandatory results)';
/**
 * The Common jobs of the site chain, in ci-common.yml order. Their success is
 * proven by the judge, which needs every one of them.
 */
const SITE_CHAIN_JOBS = Object.freeze([
	'common-e2e',
	'common-e2e-studio',
	'common-build',
	'common-site-a11y',
	'common-testbuild',
	'common-site-judge'
]);
/** The job whose success proves a run's whole site chain green. */
const SITE_BASELINE_JOB = 'Common / Install and launch (Site accessibility judge)';
/** The baseline keys: the three lanes and the site chain. */
const BASELINE_KEYS = Object.freeze([...LANES, 'site']);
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

// Files a browser loads as they are: one in a driver tree still reaches a page.
const WEB_ASSET = /\.(?:html?|css|m?js|cjs|svelte)$/;

/**
 * Whether a changed file can reach a site page or a shared UI window, so that
 * Common's site chain must run.
 * @param {string} file Repo-relative POSIX path.
 * @param {object} ports
 * @param {Set<string>} ports.siteClosure Tools files the site jobs run.
 * @param {(file: string) => boolean} ports.siteRead Whether a site or web
 *   source reads the file (a quoted path, a glob over it or its manifest id).
 * @returns {{site: boolean, reason: string}}
 */
function classifySiteFile(file, { siteClosure, siteRead }) {
	const verdict = (site, reason) => ({ site, reason });
	if (
		INFRASTRUCTURE_FILES.includes(file) ||
		INFRASTRUCTURE_PREFIXES.some((p) => file.startsWith(p))
	)
		return verdict(true, 'shared infrastructure');
	if (DOCS_PREFIXES.some((p) => file.startsWith(p)) || DOCS_ROOT_FILE.test(file))
		return siteRead(file) ? verdict(true, 'read by a site source') : verdict(false, 'docs');
	if (file.startsWith(SITE_PREFIX)) return verdict(true, 'site source');
	if (file.startsWith(APP + '/')) {
		if (driverTreeOf(file) !== null) {
			if (WEB_ASSET.test(file)) return verdict(true, 'web asset in a driver tree');
			return siteRead(file)
				? verdict(true, 'read by a site source')
				: verdict(false, 'driver source no site page reads');
		}
		if (file.endsWith('.ahk') || file.endsWith('.lua'))
			return siteRead(file)
				? verdict(true, 'read by a site source')
				: verdict(false, 'shared driver source no site page reads');
		return verdict(true, 'shared UI, data or locales');
	}
	if (file.startsWith(rel('tools') + '/'))
		return siteClosure.has(file)
			? verdict(true, 'run by the site jobs')
			: verdict(false, 'not run by the site jobs');
	return verdict(true, 'unclassified path');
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
 * Plans the lanes and the site chain of a set of changed files.
 * @param {string[]} files Changed repo-relative paths.
 * @param {object} ports See classifyFile and classifySiteFile.
 * @returns {{full: boolean, lanes: Record<string, boolean>, features: string[],
 *   reasons: Record<string, string>, site: boolean, siteReason: string, files: object[]}}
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
	let site = false;
	let siteReason = 'no changed file reaches a site page or a shared UI window';
	for (const file of files) {
		const decision = classifySiteFile(file, ports);
		if (decision.site) {
			site = true;
			siteReason = file + ' (' + decision.reason + ')';
			break;
		}
	}
	return {
		full: records.some((record) => record.full),
		lanes,
		features,
		reasons,
		site,
		siteReason,
		files: records
	};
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
		// A folder named as a whole (a fixtures folder of the tests) brings the
		// files under it; a top folder (the test tools) is prose, not a read.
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
 * The npm scripts a text runs, followed through package.json with the pre
 * and post hooks npm runs around each.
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
			// npm runs a script's pre and post hooks around it.
			for (const hook of ['pre' + name, name, 'post' + name])
				if (Object.hasOwn(scripts, hook)) {
					if (hook !== name) seen.add(hook);
					commands.push(scripts[hook]);
					visit(scripts[hook]);
				}
		}
	};
	visit(text);
	return commands;
}

/**
 * Builds the closure function shared by the lane and site closures: from seed
 * texts, the tools files they name, their npm scripts (with each script's pre
 * and post hooks, which npm runs around it), and the transitive requires of
 * every reached script. A data file a reached script names by its basename
 * joins too. Each script's own reads are computed once across closures.
 * @returns {(seeds: {text: string, from: string}[], options?: {through?: (file: string) => boolean}) => Set<string>}
 *   options.through decides whether a reached script's own reads join.
 */
function toolCloser() {
	const tools = toolsIndex(trackedUnder(rel('tools')));
	const scripts = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'package.json'), 'utf8')).scripts;
	const texts = new Map();
	const readOnce = (file) => {
		if (!texts.has(file)) texts.set(file, readRepoFile(file));
		return texts.get(file);
	};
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
	return (seeds, { through = () => true } = {}) => {
		const reached = new Set();
		const queue = [];
		const reach = (file) => {
			if (!reached.has(file)) {
				reached.add(file);
				queue.push(file);
			}
		};
		for (const { text, from } of seeds) {
			for (const file of toolsNamedBy(text, from, tools)) reach(file);
			for (const command of npmScriptsOf(text, scripts))
				for (const file of toolsNamedBy(command, 'package.json', tools)) reach(file);
		}
		while (queue.length > 0) {
			const file = queue.shift();
			if (!CODE_FILE.test(file) || !through(file)) continue;
			for (const named of depsOf(file)) reach(named);
		}
		const spelled = new Set();
		for (const file of reached)
			if (CODE_FILE.test(file)) for (const word of spelledIn(file)) spelled.add(word);
		for (const file of tools.files) {
			if (reached.has(file) || CODE_FILE.test(file)) continue;
			if (spelled.has(path.posix.basename(file))) reached.add(file);
		}
		return reached;
	};
}

/** Reads a repository file, or an empty text when it does not exist. */
function readRepoFile(file) {
	const absolute = path.join(REPO_ROOT, file);
	return fs.existsSync(absolute) ? fs.readFileSync(absolute, 'utf8') : '';
}

/**
 * Computes, for each lane, the tools files its run reads: what its workflow,
 * its composite action and its driver tree name, and their closure.
 * @param {(seeds: object[]) => Set<string>} [closeOver] A shared toolCloser.
 * @returns {Record<string, Set<string>>}
 */
function laneToolClosure(closeOver = toolCloser()) {
	const sharedMentions = mentionsIn([APP + '/_shared', rel('packages')]);
	const closure = {};
	for (const lane of LANES) {
		const entries = [
			rel('github.workflows', 'ci-' + lane + '.yml'),
			rel('github') + '/actions/build-' + lane + '/action.yml'
		];
		closure[lane] = closeOver([
			...entries.map((entry) => ({ text: readRepoFile(entry), from: entry })),
			{
				text: [...sharedMentions, ...mentionsIn([APP + '/' + lane])].join('\n'),
				from: 'package.json'
			}
		]);
	}
	return closure;
}

/** The web source root: the site and the shared web modules beside it. */
const WEB_ROOT = path.posix.dirname(rel('site'));
/** Root files the site build reads besides the web sources. */
const SITE_CONFIG_FILES = Object.freeze(['vite.config.js']);

/**
 * The text of the site chain jobs of ci-common.yml, each job from its key to
 * the next job key.
 * @param {string} text Workflow text.
 * @returns {string}
 */
function siteJobsText(text) {
	const lines = text.split('\n');
	const parts = [];
	for (const job of SITE_CHAIN_JOBS) {
		const start = lines.indexOf('  ' + job + ':');
		if (start < 0) throw new Error('ci-common.yml has no site chain job ' + job + '.');
		let end = start + 1;
		while (end < lines.length && !/^ {2}[a-z0-9-]+:$/.test(lines[end])) end += 1;
		parts.push(lines.slice(start, end).join('\n'));
	}
	return parts.join('\n');
}

/**
 * The tools files the site chain runs: what its jobs and the site build
 * configuration name and the tools the web sources name, with their closure.
 * @param {(seeds: object[]) => Set<string>} [closeOver] A shared toolCloser.
 * @returns {Set<string>}
 */
function siteToolClosure(closeOver = toolCloser()) {
	const workflow = rel('github.workflows', 'ci-common.yml');
	return closeOver(
		[
			{ text: siteJobsText(readRepoFile(workflow)), from: workflow },
			// Its comments name maintainer tools a folder move uses; the build runs none.
			...SITE_CONFIG_FILES.map((file) => ({
				text: readRepoFile(file).replace(/\/\*[\s\S]*?\*\/|\/\/[^\n]*/g, ''),
				from: file
			})),
			// The web sources execute the tools they name at build time; the shared
			// tree and the packages run in the browser and name tools only in prose.
			{ text: mentionsIn([WEB_ROOT]).join('\n'), from: 'package.json' }
		],
		{
			// The shared infrastructure's path tables name every maintainer tool in
			// prose, and a change to it runs the chain whatever it reads.
			through: (file) => !INFRASTRUCTURE_PREFIXES.some((prefix) => file.startsWith(prefix))
		}
	);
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
 * The quoted strings of a source line that read one of the spellings: the
 * spelling itself or a path below it, between two identical quotes, as
 * quotedReadPattern matches them.
 * @param {string} line One source line.
 * @param {Set<string>} spellings The names and manifest ids looked for.
 * @returns {string[]} Each such string, without its quotes.
 */
function quotedReadsOf(line, spellings) {
	const reads = [];
	const quote = /["']/g;
	const starts = [];
	for (let match = quote.exec(line); match; match = quote.exec(line)) starts.push(match.index);
	for (let i = 0; i + 1 < starts.length; i++) {
		if (line[starts[i]] !== line[starts[i + 1]]) continue;
		const text = line.slice(starts[i] + 1, starts[i + 1]);
		const parts = text.split('/');
		for (let k = parts.length; k > 0; k--) {
			if (spellings.has(parts.slice(0, k).join('/'))) {
				reads.push(text);
				break;
			}
		}
	}
	return reads;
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
	// A fixed-string grep for the opening quote and each spelling stays fast
	// with thousands of patterns, where one extended regular expression per
	// spelling made git grep run for hours on a restructure-sized change; the
	// quoted strings of each hit line are then matched exactly in JS.
	const patternFile = path.join(os.tmpdir(), 'change-impact-' + process.pid + '.txt');
	fs.writeFileSync(
		patternFile,
		spellings.flatMap((name) => ['"' + name, "'" + name]).join('\n') + '\n',
		'utf8'
	);
	let output = '';
	try {
		output = git([
			'grep',
			'-I',
			'-z',
			'-F',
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
	const spelled = new Set(spellings);
	const reads = [];
	for (const line of output.split('\n')) {
		const nul = line.indexOf('\0');
		if (nul < 0) continue;
		const lanes = readerLanes(line.slice(0, nul));
		for (const read of quotedReadsOf(line.slice(nul + 1), spelled)) reads.push({ read, ...lanes });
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
 * The folder a guarded file's reads must go below to count: its driver or
 * shared tree for an application file, its top folder otherwise. A string
 * naming only that folder (repo_paths' table of tree roots) reads no file.
 * @param {string} file Repo-relative path.
 * @returns {string}
 */
function siteGuardRoot(file) {
	if (file.startsWith(APP + '/'))
		return file
			.split('/')
			.slice(0, APP.split('/').length + 1)
			.join('/');
	return file.includes('/') ? file.split('/')[0] : '';
}

/**
 * Whether a quoted string a site source holds reads a file: the file itself, a
 * folder above it below its guard root, or a glob over it (a template
 * placeholder counts as a wildcard, a leading slash or ./ as the repository root).
 * @param {string} read The quoted string, without its quotes.
 * @param {string} file Repo-relative path.
 * @returns {boolean}
 */
function siteStringReads(read, file) {
	const clean = read.replace(/^\.?\//, '').replace(/\$\{[^}]*\}/g, '*');
	if (clean === '') return false;
	// Required here: the scratch copies of verify-change, which requires this
	// module, carry the lane rule's dependencies, not the site guard's.
	if (/[*?]/.test(clean))
		return require('../lib/literal-ratchet.cjs').globToRegExp(clean).test(file);
	const folder = clean.replace(/\/+$/, '');
	if (file === folder) return true;
	const root = siteGuardRoot(file);
	return folder.length > root.length && file.startsWith(folder + '/');
}

/**
 * Builds the site read port: one git grep over the web sources, the shared
 * tree, the packages, the site build configuration and the code the site jobs
 * run, for every quoted string that starts with the top folder of a guarded
 * changed file, and for the quoted manifest ids of its folders.
 * @param {string[]} files Changed files the guard applies to.
 * @param {Set<string>} siteClosure Tools files the site jobs run.
 * @returns {(file: string) => boolean}
 */
function siteReadPort(files, siteClosure) {
	if (files.length === 0) return () => false;
	if (files.length > MAX_GUARDED_NAMES) return () => true;
	const ids = idsByPath();
	// Like a quoted folder, an id counts only below the file's guard root, and
	// only for an application file: the site tools name docs ids to write
	// their generated pages (repo-paths.md), never to read one.
	const idsOf = (file) =>
		file.startsWith(APP + '/')
			? namesOf(file)
					.filter((name) => name.length > siteGuardRoot(file).length)
					.flatMap((name) => ids.get(name) || [])
			: [];
	const escape = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	const tops = [
		...new Set(files.map((file) => (file.startsWith(APP + '/') ? APP : file.split('/')[0])))
	];
	const quote = '["\'`]';
	const patterns = [
		...tops.map((top) => quote + '(\\.?/)?' + escape(top) + '(/[^"\'`]*)?' + quote),
		...[...new Set(files.flatMap(idsOf))].map((id) => quote + escape(id) + quote)
	];
	// Code a browser or the site build runs; the shared tree's Lua and
	// AutoHotkey, corpus texts and package manifests (whose paths are their
	// package's own) read nothing for a page.
	const code = ['js', 'cjs', 'mjs', 'ts', 'svelte', 'html'];
	const roots = [
		...[WEB_ROOT, APP + '/_shared', rel('packages')].flatMap((root) =>
			code.map((extension) => ':(glob)' + root + '/**/*.' + extension)
		),
		...SITE_CONFIG_FILES,
		// A unit check the closure reaches names files to assert on them, and a
		// path table (generated, or the shared infrastructure, whose change runs
		// the chain anyway) spells every folder: none builds a page.
		...[...siteClosure].filter(
			(file) =>
				CODE_FILE.test(file) &&
				!/^test[-_]/.test(path.posix.basename(file)) &&
				!file.includes('/_generated/') &&
				!INFRASTRUCTURE_PREFIXES.some((prefix) => file.startsWith(prefix))
		)
	];
	const patternFile = path.join(os.tmpdir(), 'change-impact-site-' + process.pid + '.txt');
	fs.writeFileSync(patternFile, patterns.join('\n') + '\n', 'utf8');
	let output = '';
	try {
		output = git([
			'grep',
			'-h',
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
	const reads = [
		...new Set(
			output
				.split('\n')
				.filter((line) => line.length > 2)
				.map((line) => line.slice(1, -1))
		)
	];
	return (file) => reads.some((read) => siteStringReads(read, file) || idsOf(file).includes(read));
}

/**
 * The repository ports for a set of changed files.
 * @param {string[]} files Changed files.
 * @returns {object} classifyFile ports.
 */
function repositoryPorts(files) {
	const docs = (file) => DOCS_PREFIXES.some((p) => file.startsWith(p)) || DOCS_ROOT_FILE.test(file);
	const guarded = files.filter(
		(file) => file.startsWith(SITE_PREFIX) || driverTreeOf(file) !== null || docs(file)
	);
	const siteGuarded = files.filter(
		(file) =>
			driverTreeOf(file) !== null ||
			docs(file) ||
			(file.startsWith(SHARED_TREE) && (file.endsWith('.ahk') || file.endsWith('.lua')))
	);
	const closeOver = toolCloser();
	const siteClosure = siteToolClosure(closeOver);
	return {
		domains: Features.featureDomains(REPO_ROOT),
		closure: laneToolClosure(closeOver),
		named: quotedReadPort(guarded),
		siteClosure,
		siteRead: siteReadPort(siteGuarded, siteClosure)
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
 * For each lane and for the site chain, the head of the newest dev push whose
 * verdict for that lane (whose site judge, for the site chain) succeeded, or
 * null when none of the last runs proves it green.
 * @param {string} repository owner/name.
 * @param {(endpoint: string) => object} readApi Parsed GitHub API read.
 * @param {(sha: string) => boolean} descends Whether HEAD descends from a commit.
 * @param {Record<string, string>} [runs] Filled with the run id of each baseline found.
 * @param {(endpoints: string[]) => object[]} [readApis] Several reads at once.
 * @returns {Record<string, string|null>} Keyed by lane and site.
 */
function laneBaselines(
	repository,
	readApi,
	descends,
	runs = {},
	readApis = (endpoints) => endpoints.map(readApi)
) {
	if (!REPOSITORY_PATTERN.test(repository)) throw new Error('Invalid repository: ' + repository);
	const prefix = '/repos/' + repository + '/actions';
	const listing = readApi(
		prefix +
			'/workflows/ci.yml/runs?branch=dev&event=push&status=completed&per_page=' +
			BASELINE_RUN_WINDOW
	);
	if (!listing || !Array.isArray(listing.workflow_runs))
		throw new Error('The CI run listing is malformed.');
	const baselines = Object.fromEntries(BASELINE_KEYS.map((key) => [key, null]));
	if (listing.workflow_runs.some((run) => !SHA_PATTERN.test(run.head_sha)))
		throw new Error('A dev run has no valid head SHA.');
	const candidates = listing.workflow_runs.filter((run) => run.conclusion !== 'cancelled');
	for (let at = 0; at < candidates.length; at += BASELINE_READ_AHEAD) {
		if (BASELINE_KEYS.every((key) => baselines[key] !== null)) break;
		const ahead = candidates
			.slice(at, at + BASELINE_READ_AHEAD)
			.filter((run) => descends(run.head_sha));
		const verdicts = greenLaneVerdicts(
			ahead.map((run) => prefix + '/runs/' + run.id + '/jobs?filter=latest'),
			readApis
		);
		// Newest first: a key keeps the first run that proves it.
		ahead.forEach((run, index) => {
			for (const key of BASELINE_KEYS)
				if (baselines[key] === null && verdicts[index].has(key)) {
					baselines[key] = run.head_sha;
					runs[key] = String(run.id);
				}
		});
	}
	return baselines;
}

/**
 * For each run, the lanes whose verdict job succeeded, and site when its judge
 * did. The first pages are read together, then every page they announce.
 * @param {string[]} listings Job listing endpoint of each run.
 * @param {(endpoints: string[]) => object[]} readApis Several reads at once.
 * @returns {Set<string>[]} In the order of the listings.
 */
function greenLaneVerdicts(listings, readApis) {
	const { API_PAGE_SIZE } = require('./github-api-page.cjs');
	const pageOf = (endpoint, page) => endpoint + '&per_page=' + API_PAGE_SIZE + '&page=' + page;
	const read = (endpoints) => {
		const answers = readApis(endpoints);
		for (const answer of answers)
			if (!answer || !Array.isArray(answer.jobs) || typeof answer.total_count !== 'number')
				throw new Error('The CI job listing is malformed.');
		return answers;
	};
	const green = listings.map(() => new Set());
	const record = (index, answer) => {
		for (const job of answer.jobs) {
			if (job.conclusion !== 'success') continue;
			for (const lane of LANES)
				if (job.name === LANE_TITLES[lane] + ' / ' + VERDICT_JOB) green[index].add(lane);
			if (job.name === SITE_BASELINE_JOB) green[index].add('site');
		}
	};
	const rest = [];
	read(listings.map((endpoint) => pageOf(endpoint, 1))).forEach((answer, index) => {
		record(index, answer);
		for (let page = 2; page <= Math.ceil(answer.total_count / API_PAGE_SIZE); page += 1)
			rest.push({ index, endpoint: pageOf(listings[index], page) });
	});
	read(rest.map((entry) => entry.endpoint)).forEach((answer, at) => record(rest[at].index, answer));
	return green;
}

// ==================================================
// ==================================================
// ======= 5/ CI entry point ========================
// ==================================================
// ==================================================

/**
 * Plans one CI run: the native lanes, each running lane's Unit scope, and
 * Common's site chain. Writes lane_<lane>, unit_scope_<lane> (the JSON the
 * lane receives), unit_rows_<lane> (its persisted summary), common_site, and,
 * when the site chain is skipped, site_source_run and site_source_sha: the
 * run whose tested site the deployment reuses, since its site inputs are the
 * same. A lane the manual selection left out stays out.
 * @param {object} env Process environment.
 * @param {object} io
 * @param {(text: string) => void} io.output GITHUB_OUTPUT writer.
 * @param {(text: string) => void} io.summary Run summary writer.
 * @param {(line: string) => void} io.log Annotation writer.
 * @param {(endpoint: string) => object} io.readApi Parsed GitHub API read.
 * @param {(endpoints: string[]) => object[]} [io.readApis] Several reads at once.
 * @param {object} [io.repo] Repository seams for the tests.
 */
function main(env, io) {
	const repo = io.repo || { changedSince, repositoryPorts, unitScope: repositoryUnitScope };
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
	const scopes = Object.fromEntries(
		LANES.map((lane) => [lane, UnitScope.fullScope(lane, scope.reason)])
	);
	const site = { runs: true, reason: scope.reason, run: '', sha: '' };
	if (!scope.narrow) {
		for (const lane of LANES)
			rows.push([lane, selected[lane], selected[lane] ? scope.reason : 'not selected']);
	} else {
		// One changed-file set per distinct baseline: a pull request has one,
		// a dev push one per lane and one for the site chain.
		let bases;
		const baseRuns = {};
		if (env.CI_EVENT === 'pull_request') {
			if (!SHA_PATTERN.test(env.CI_PR_BASE || '')) throw new Error('Invalid pull request base.');
			bases = Object.fromEntries(BASELINE_KEYS.map((key) => [key, env.CI_PR_BASE]));
		} else {
			bases = laneBaselines(
				env.GITHUB_REPOSITORY,
				io.readApi,
				(sha) => repo.changedSince(sha) !== null,
				baseRuns,
				io.readApis
			);
		}
		const plans = new Map();
		const planOf = (base) => {
			if (!plans.has(base)) {
				const files = repo.changedSince(base);
				plans.set(
					base,
					files === null ? null : { files, plan: planImpact(files, repo.repositoryPorts(files)) }
				);
			}
			return plans.get(base);
		};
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
			const entry = planOf(base);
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
			if (lanes[lane]) scopes[lane] = repo.unitScope(lane, entry.plan, base);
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
		const siteBase = bases.site;
		if (siteBase === null) site.reason = 'no green site judge among the last dev pushes';
		else {
			const entry = planOf(siteBase);
			const since = ' since ' + siteBase.slice(0, 12);
			if (entry === null) site.reason = 'HEAD does not descend from ' + siteBase.slice(0, 12);
			else if (entry.files.length > 0 && entry.plan.site)
				site.reason = entry.plan.siteReason + ' — ' + entry.files.length + ' file(s)' + since;
			else {
				site.runs = false;
				site.reason =
					(entry.files.length === 0 ? 'no change' : entry.plan.siteReason) +
					since +
					'; the deployment reuses the site that run tested';
				// A pull request never deploys, so it names no run to reuse.
				if (env.CI_EVENT !== 'pull_request') {
					site.run = baseRuns.site;
					site.sha = siteBase;
				}
			}
		}
	}
	for (const [lane, runs, reason] of rows)
		io.log(LANE_TITLES[lane] + ' lane ' + (runs ? 'runs' : 'skipped') + ': ' + reason + '.');
	for (const lane of LANES)
		if (lanes[lane])
			io.log(
				LANE_TITLES[lane] + ' Unit stage ' + scopes[lane].mode + ': ' + scopes[lane].reason + '.'
			);
	io.log('Common site chain ' + (site.runs ? 'runs' : 'skipped') + ': ' + site.reason + '.');
	io.summary(summaryTable(scope, rows, features, { lanes, scopes, site }));
	for (const lane of LANES) io.output('lane_' + lane + '=' + String(lanes[lane]) + '\n');
	for (const lane of LANES) {
		const { mode, rows: unitRows, files } = scopes[lane];
		io.output('unit_scope_' + lane + '=' + JSON.stringify({ mode, rows: unitRows, files }) + '\n');
		io.output('unit_rows_' + lane + '=' + UnitScope.summary(scopes[lane]) + '\n');
	}
	io.output('common_site=' + String(site.runs) + '\n');
	io.output('site_source_run=' + site.run + '\n');
	io.output('site_source_sha=' + site.sha + '\n');
	return lanes;
}

/**
 * The Unit scope of one lane from the repository: verify-change's test
 * selection over the changes since the lane's baseline, with the changed
 * lines of multi-feature data files read from that range.
 * @param {string} lane
 * @param {object} plan planImpact of the lane's changes.
 * @param {string} base The lane's baseline commit.
 * @returns {object} unitScope result.
 */
function repositoryUnitScope(lane, plan, base) {
	// Required here: verify-change requires this module for its lane rule.
	const Verify = require('../test/verify-change.cjs');
	const changedText = Verify.diffTextReader(base + '..HEAD');
	return UnitScope.unitScope(lane, plan, (files) => Verify.driverTestScope(files, changedText));
}

/**
 * The nightly backstop: dispatches a full CI run of dev unless a run on the
 * current dev head already passed every native lane verdict and the site judge.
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
		const [green] = greenLaneVerdicts(
			[prefix + '/actions/runs/' + run.id + '/jobs?filter=latest'],
			(endpoints) => endpoints.map(readApi)
		);
		if (BASELINE_KEYS.every((key) => green.has(key))) {
			log(
				'Run ' +
					run.id +
					' already passed every lane and the site chain on ' +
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

/**
 * Renders the plan for the run summary.
 * @param {{narrow: boolean, reason: string}} scope
 * @param {Array<[string, boolean, string]>} rows Lane decisions.
 * @param {string[]} features Features touched.
 * @param {object} [details] Lane results, Unit scopes and the site decision.
 * @returns {string}
 */
function summaryTable(scope, rows, features, details = null) {
	const escape = (text) => String(text).replace(/\|/g, '\\|');
	const lines = [
		'## Change impact plan',
		'',
		'Scope: ' +
			(scope.narrow
				? 'narrowed to the changed files (' + scope.reason + ')'
				: 'full (' + scope.reason + ')') +
			'.',
		'Common always runs its Unit and Integration stages. A nightly full run on dev catches what a narrowed run left out.',
		'',
		'| Job | Decision | Why |',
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
		)
	];
	if (details) {
		for (const lane of LANES)
			if (details.lanes[lane]) {
				const unit = details.scopes[lane];
				lines.push(
					'| ' +
						LANE_TITLES[lane] +
						' Unit tests | ' +
						(unit.mode === UnitScope.FULL
							? 'every row'
							: 'rows: ' +
								(unit.rows.join(', ') || 'none') +
								' (' +
								unit.files.length +
								' file(s))') +
						' | ' +
						escape(unit.reason) +
						' |'
				);
			}
		lines.push(
			'| Common site chain | ' +
				(details.site.runs ? 'runs' : 'skipped') +
				' | ' +
				escape(details.site.reason) +
				' |'
		);
	}
	lines.push(
		'',
		features.length
			? 'Features touched: ' + features.join(', ') + '.'
			: 'No feature domain touched.',
		''
	);
	return lines.join('\n');
}

// Exported before the command line runs: verify-change, which a plan loads for its
// test selection, requires this module back.
module.exports = {
	LANES,
	SITE_CHAIN_JOBS,
	SITE_BASELINE_JOB,
	INFRASTRUCTURE_PREFIXES,
	INFRASTRUCTURE_FILES,
	DOCS_PREFIXES,
	classifyFile,
	classifySiteFile,
	siteStringReads,
	siteReadPort,
	siteToolClosure,
	siteJobsText,
	repositoryUnitScope,
	lanesOfAppFile,
	namesOf,
	quotedReadPattern,
	quotedReadsOf,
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

if (require.main === module) {
	try {
		const { readGitHubApi, readGitHubApis } = require('./github-api-read.cjs');
		const [command, ...rest] = process.argv.slice(2);
		if (command === 'ci' && rest.length === 0) {
			main(process.env, {
				output: (text) => process.stdout.write(text),
				summary: (text) =>
					process.env.GITHUB_STEP_SUMMARY &&
					fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, text),
				log: (line) => console.error('::notice::' + line),
				readApi: (endpoint) => readGitHubApi(endpoint),
				readApis: readGitHubApis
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
			throw new Error(
				`Usage: node ${path.relative(REPO_ROOT, __filename)} ci | nightly | plan <base>`
			);
		}
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}
