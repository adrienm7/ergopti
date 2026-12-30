// tools/ci/scope/change-impact.cjs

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
 *    the full matrix. run-level.cjs says which runs may narrow at all.
 * 3. A dev push counts each part's changes (a Unit row, a lane's tail, a Common
 *    lot, the site chain) from the newest dev run that proved that part green
 *    (job-ledger.cjs). A part with a newer red runs again whole until a push
 *    makes it green, and the plan names that red; a queued push a newer one
 *    replaced is never lost. A branch run counts them all from the point where
 *    the branch left its base, and names what dev has red without running it more.
 * 4. A docs, site or driver file that another lane's sources read in a quoted
 *    string keeps that lane (the read guard of the former ci-path-scope).
 * 5. The plan is written to the run summary with the reason of every lane.
 * 6. Common's site chain (Shared UI and Studio E2E, both site builds, their
 *    browser tests, accessibility shards and judge) runs only when a changed
 *    file can reach a site page or a shared UI window: the site and web
 *    sources, the shared tree's UI, data and locales, the tools its jobs run,
 *    and any docs or driver file a site source reads.
 * 7. What can break less than a lane (packaged hotstrings, translations, window
 *    assets, unit tests, packages, workflows, npm scripts) is classed by
 *    impact-classes.cjs. A lane's tail (Integration, E2E, Build, Install and
 *    launch) runs only when a change can reach it.
 * 8. Each phone keyboard is a part of its own, beside the three lanes: only its
 *    folder and the data its build reads (android-app.cjs, ios-app.cjs) run it, and its
 *    folder runs no desktop lane.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { rel, expand } = require('#paths');
const Features = require('../../test/lib/change-features.cjs');
const UnitScope = require('./unit-scope.cjs');
const Classes = require('./impact-classes.cjs');
const Ledger = require('../verdicts/job-ledger.cjs');
const CommonScope = require('./common-scope.cjs');
const { narrowing } = require('./run-level.cjs');
const { comparedWith, redsOfDev } = require('./branch-run.cjs');
const PartPlan = require('./part-plan.cjs');
const { APP_REL } = require('../../lib/paths.cjs');
const { nearestMergeBase } = require('../../lib/host/merge-bases.cjs');
const {
	CODE_FILE,
	RELATIVE_REQUIRE,
	DIRNAME_JOIN,
	requiredFrom
} = require('./script-requires.cjs');
const { lotsOf } = require('./common-lots.cjs');
const { summaryTable } = require('./plan-summary.cjs');
const { idsByPath, manifestProjections } = require('./manifest-names.cjs');
const Android = require('../../lib/android-app.cjs');
const Ios = require('../../lib/ios-app.cjs');

/** The phone keyboards, each a part of its own: its scope, and how the reasons call it. */
const PHONES = Object.freeze({
	android: { scope: Android, title: 'Android app' },
	ios: { scope: Ios, title: 'iOS keyboard' }
});

const REPO_ROOT = require('../../lib/repo-paths.cjs').REPO_ROOT;
const LANES = Object.freeze(['windows', 'macos', 'linux']);
const APP = Features.APP_ROOT;
const SHARED_TREE = APP + '/common/';
const { SHA_PATTERN } = Ledger;
/**
 * The Common jobs of the site chain, in ci-common.yml order. Their success is
 * proven by the judge, which needs every one of them.
 */
const SITE_CHAIN_JOBS = Object.freeze([
	'common-e2e',
	'common-e2e-studio',
	'common-site-plan',
	'common-build',
	'common-site-a11y',
	'common-testbuild',
	'common-site-geometry',
	'common-site-judge'
]);
// The names a persisted plan field keeps, below publication-plan's bound.
const MAX_CARRIED = 3500;
// Past this many guarded files, the site chain counts as reading every one of them.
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
	expand('{ergoptia.docs}') + '/'
]);
/** Markdown and license files at the repository root. */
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
 * @returns {{kind: string, lanes: string[], tail: string[], full: boolean,
 *   features: string[], reason: string}} tail: the lanes whose later stages it can break.
 */
function classifyFile(file, { domains, closure, named, scriptLanes = null }) {
	const readers = (names, shared = true) =>
		LANES.filter((lane) => names.some((name) => named(name, lane, shared)));
	const phone = Object.values(PHONES).find(({ scope }) => file.startsWith(scope.APP));
	if (phone) {
		// As for a driver tree, the folders above the app are no read of it.
		const inside = namesOf(file).filter((name) => name.length >= phone.scope.APP.length);
		return result('phone', readers(inside, false), false, [], 'the ' + phone.title);
	}
	const narrower = Classes.impactClass(file, {
		// The top folders are too broad a name to count as a read of one file.
		readers: (path_) =>
			readers(
				namesOf(path_).filter((name) => name.split('/').length > 2),
				false
			),
		featuresOf: (path_) => Features.domainsOfFile(path_, domains),
		scriptLanes
	});
	if (narrower) return narrower;
	if (
		INFRASTRUCTURE_FILES.includes(file) ||
		INFRASTRUCTURE_PREFIXES.some((p) => file.startsWith(p))
	)
		return result('infrastructure', [...LANES], true, [], 'shared infrastructure');
	if (DOCS_PREFIXES.some((p) => file.startsWith(p)) || DOCS_ROOT_FILE.test(file)) {
		// The application's folder is too broad a name to count as a read of its docs.
		const lanes = readers(namesOf(file).filter((name) => name !== APP_REL));
		return result('docs', lanes, false, [], lanes.length ? 'read by a lane source' : 'docs');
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
	const ordered = LANES.filter((lane) => lanes.includes(lane));
	return { kind, lanes: ordered, tail: ordered, full, features, reason };
}

// The shared tree's tests build no page unless a site source names one.
const SHARED_TEST = new RegExp('^' + SHARED_TREE + 'tests/');
// Sources only a driver or a phone keyboard compiles or runs.
const NATIVE_SOURCE = /\.(?:ahk|lua|swift|java|kt)$/;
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
 * @param {string[]} [ports.testCounts] Generated site data where the number of tests
 *   alone changed. Every added test moves it; Common checks it against its generator.
 * @returns {{site: boolean, reason: string}}
 */
function classifySiteFile(
	file,
	{ siteClosure, siteRead, scriptLanes = null, siteScripts = false, testCounts = [] }
) {
	const verdict = (site, reason) => ({ site, reason });
	const known = Classes.impactClass(file, { readers: () => [], featuresOf: () => [], scriptLanes });
	if (known && ['workflow', 'settings'].includes(known.kind) && !known.common)
		return SITE_CONFIG_FILES.includes(file)
			? verdict(true, 'site build configuration')
			: verdict(false, known.reason);
	if (file === 'package.json' && scriptLanes)
		return verdict(siteScripts, siteScripts ? 'an npm script the site jobs run' : 'npm scripts');
	if (Classes.BASELINE.test(file)) return verdict(false, 'a ratchet Common checks');
	if (Classes.REGISTERS.includes(file)) return verdict(false, Classes.REGISTER_REASON);
	if (
		INFRASTRUCTURE_FILES.includes(file) ||
		INFRASTRUCTURE_PREFIXES.some((p) => file.startsWith(p))
	)
		return verdict(true, 'shared infrastructure');
	if (DOCS_PREFIXES.some((p) => file.startsWith(p)) || DOCS_ROOT_FILE.test(file))
		return siteRead(file) ? verdict(true, 'read by a site source') : verdict(false, 'docs');
	if (testCounts.includes(file)) return verdict(false, 'the number of tests the site states');
	if (file.startsWith(SITE_PREFIX)) return verdict(true, 'site source');
	if (Classes.HOTSTRING_DATA.test(file) || SHARED_TEST.test(file))
		return siteRead(file)
			? verdict(true, 'read by a site source')
			: verdict(false, 'shared data no site page reads');
	if (NATIVE_SOURCE.test(file) && file.startsWith(rel('packages') + '/'))
		return siteRead(file)
			? verdict(true, 'read by a site source')
			: verdict(false, 'package driver source no site page reads');
	if (Object.values(PHONES).some(({ scope }) => file.startsWith(scope.APP)))
		return siteRead(file)
			? verdict(true, 'read by a site source')
			: verdict(false, 'phone source no site page reads');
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
 * @returns {{full: boolean, lanes: Record<string, boolean>, tail: Record<string, string>, features: string[],
 *   reasons: Record<string, string>, site: boolean, siteReason: string, android: string, ios: string, files: object[]}}
 *   android and ios: the first file that reaches that phone keyboard, or an empty text.
 */
function planImpact(files, ports) {
	const records = files.map((file) => ({ file, ...classifyFile(file, ports) }));
	const lanes = Object.fromEntries(LANES.map((lane) => [lane, false]));
	const reasons = Object.fromEntries(LANES.map((lane) => [lane, 'not affected']));
	const tail = Object.fromEntries(
		LANES.map((lane) => [lane, records.find((record) => record.tail.includes(lane))?.file || ''])
	);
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
		tail,
		features,
		reasons,
		site,
		siteReason,
		android: files.find(Android.reaches) || '',
		ios: files.find(Ios.reaches) || '',
		files: records
	};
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

const TOOLS_MENTION = /\{tools(?:\.[a-z]+)?\}\/[A-Za-z0-9_./-]+|tools\/[A-Za-z0-9_./-]+/g;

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
 * @returns {(seeds: {text: string, from: string}[], options?: {through?: (file: string) => boolean,
 *   skipped?: (file: string) => boolean}) => Set<string>}
 *   options.through decides whether a reached script's own reads join;
 *   options.skipped names the files that never join, nor what they read.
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
	return (seeds, { through = () => true, skipped = () => false } = {}) => {
		const reached = new Set();
		const queue = [];
		const reach = (file) => {
			if (!reached.has(file) && !skipped(file)) {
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
			if (spelled.has(path.posix.basename(file)) && !skipped(file)) reached.add(file);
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
	const sharedMentions = mentionsIn([APP + '/common', rel('packages')]);
	const common = commonChecks();
	const closure = {};
	for (const lane of LANES) {
		const entries = [
			rel('github.workflows', 'ci-' + lane + '.yml'),
			rel('github') + '/actions/build-' + lane + '/action.yml'
		];
		closure[lane] = closeOver(
			[
				...entries.map((entry) => ({ text: readRepoFile(entry), from: entry })),
				{
					text: [...sharedMentions, ...mentionsIn([APP + '/' + lane])].join('\n'),
					from: 'package.json'
				}
			],
			{
				skipped: unexecuted(
					common,
					entries.flatMap((entry) => executedBy(readRepoFile(entry), entry))
				)
			}
		);
	}
	return closure;
}

/**
 * What Common runs: every check of the JS suite with its inventory and runner,
 * the pre-push selection and every browser test.
 * Sources and tools name them to say where a rule is held, which runs nothing:
 * a lane runs one only when its workflow does, or a script it runs requires it.
 * @returns {Set<string>}
 */
function commonChecks() {
	const { checks } = require('../../test/lib/js-feature-inventory.cjs').loadInventory(REPO_ROOT);
	return new Set([
		...checks.flatMap((check) => check.args.filter((arg) => CODE_FILE.test(arg))),
		...['features', 'run-js-suite.cjs', 'verify-change.cjs'].flatMap((name) =>
			trackedUnder(rel('tools.test') + '/' + name)
		),
		// The baselines beside the browser tests are read by those a job runs.
		...trackedUnder(rel('tools.test') + '/browser').filter((file) => CODE_FILE.test(file))
	]);
}

/** The tools files a workflow or action runs: its own words and its npm scripts'. */
function executedBy(text, from) {
	const tools = toolsIndex(trackedUnder(rel('tools')));
	const { scripts } = JSON.parse(readRepoFile('package.json'));
	return [
		...toolsNamedBy(text.replace(/^\s*#.*$/gm, ''), from, tools),
		...npmScriptsOf(text, scripts).flatMap((command) =>
			toolsNamedBy(command, 'package.json', tools)
		)
	];
}

/**
 * The checks of Common that some jobs do not run, though what they read names them.
 * @param {Set<string>} common From commonChecks.
 * @param {string[]} commands What the jobs run, from executedBy.
 * @returns {(file: string) => boolean}
 */
function unexecuted(common, commands) {
	const executed = requiredFrom(commands, REPO_ROOT);
	return (file) => common.has(file) && !executed.has(file);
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
	const jobs = siteJobsText(readRepoFile(workflow));
	return closeOver(
		[
			{ text: jobs, from: workflow },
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
			through: (file) => !INFRASTRUCTURE_PREFIXES.some((prefix) => file.startsWith(prefix)),
			// A web source names the selection of the checks in a comment, and through it
			// every driver test tool: each AutoHotkey test ran the whole site (2026-12-29).
			skipped: unexecuted(commonChecks(), executedBy(jobs, workflow))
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

/** A path and every folder above it, the longest first. */
function prefixesOf(name) {
	const prefixes = [name];
	for (let cut = name.lastIndexOf('/'); cut > 0; cut = name.lastIndexOf('/', cut - 1))
		prefixes.push(name.slice(0, cut));
	return prefixes;
}

/**
 * The quoted strings of a source text that read one of the spellings: the
 * spelling itself or a path below it, between two identical quotes on one
 * line, as quotedReadPattern matches them.
 * @param {string} text Source text.
 * @param {Set<string>} spellings The names and manifest ids looked for.
 * @returns {string[]} Each such string, without its quotes.
 */
function quotedReadsOf(text, spellings) {
	const reads = [];
	const quote = /["'\n]/g;
	let start = -1;
	let opening = '';
	for (let match = quote.exec(text); match; match = quote.exec(text)) {
		if (match[0] === opening && opening !== '\n') {
			const read = text.slice(start + 1, match.index);
			if (prefixesOf(read).some((name) => spellings.has(name))) reads.push(read);
		}
		start = match.index;
		opening = match[0];
	}
	return reads;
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
	const ids = idsByPath();
	const spelled = new Set(names.flatMap((name) => [name, ...(ids.get(name) || [])]));
	const roots = [
		...LANES.map((lane) => APP + '/' + lane),
		APP + '/common',
		rel('packages'),
		...LANES.map((lane) => rel('github.workflows', 'ci-' + lane + '.yml'))
	];
	// The grep looks for how the spellings start, in one pattern, and each hit
	// line's quoted strings are then looked up exactly. One pattern per spelling took
	// git grep six minutes on a change of 1,336 files (2026-12-24).
	const starts = new Set([...spelled].map((name) => escaped(/^\.?[^/.]*/.exec(name)[0])));
	let output = '';
	try {
		output = git([
			'grep',
			'-I',
			'-z',
			'-E',
			'["\'](' + [...starts].join('|') + ')',
			'--',
			...roots,
			':(exclude,glob)**/*.md',
			...manifestProjections(roots).map((file) => ':(exclude)' + file)
		]);
	} catch (error) {
		if (error.status !== 1) throw error;
	}
	const laneReads = new Map();
	for (const line of output.split('\n')) {
		const nul = line.indexOf('\0');
		if (nul < 0) continue;
		const { lanes, shared } = readerLanes(line.slice(0, nul));
		for (const read of quotedReadsOf(line.slice(nul + 1), spelled)) {
			// A read counts for the path it names and for every folder above it.
			for (const name of prefixesOf(read)) {
				if (Classes.isPlainWord(name, line)) continue;
				if (!laneReads.has(name)) laneReads.set(name, new Set());
				for (const lane of lanes) laneReads.get(name).add(lane + (shared ? ':shared' : ''));
			}
		}
	}
	return (name, lane, shared = true) =>
		[name, ...(ids.get(name) || [])].some((spelling) => {
			const reads = laneReads.get(spelling);
			return (reads?.has(lane) || (shared && reads?.has(lane + ':shared'))) === true;
		});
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
 * placeholder counts as a wildcard, a leading slash or ../ as the repository root).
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
		return require('../../lib/quality/literal-ratchet.cjs').globToRegExp(clean).test(file);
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
		...[WEB_ROOT, APP + '/common', rel('packages')].flatMap((root) =>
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

/** What the tools of this checkout run: the files of each lane and of the site jobs. */
function readClosures() {
	const closeOver = toolCloser();
	return { closure: laneToolClosure(closeOver), siteClosure: siteToolClosure(closeOver) };
}

let closures = null;
/**
 * The tools files each lane and the site jobs run. They depend on the checkout
 * alone, not on the changed files, so one process reads it once: a planner
 * check that plans forty pushes read every tool forty times.
 * @returns {{closure: Record<string, Set<string>>, siteClosure: Set<string>}}
 */
function treeClosures() {
	closures ??= readClosures();
	return closures;
}

/**
 * Reads the ports of several sets of changed files on one unchanged checkout.
 * What the lanes and the site run depends on the checkout alone, so it is read
 * once: a plan counts from up to one commit per part, and each repeated the
 * same searches of the whole tree. A checkout that changes needs a new reader.
 * @returns {(files: string[], base?: string|null) => object}
 */
function repositoryPortsReader() {
	let read = null;
	const checkout = () => {
		if (read === null) {
			read = { domains: Features.featureDomains(REPO_ROOT), ...readClosures() };
		}
		return read;
	};
	return (files, base = null) => portsOf(checkout(), files, base);
}

/**
 * The repository ports for a set of changed files.
 * @param {string[]} files Changed files.
 * @param {string|null} [base] The commit they are counted from.
 * @returns {object} classifyFile ports.
 */
function repositoryPorts(files, base = null) {
	return repositoryPortsReader()(files, base);
}

/**
 * The ports of a set of changed files.
 * @param {{domains: object, closure: object, siteClosure: Set<string>}} checkout What
 *   the checkout alone decides.
 * @param {string[]} files Changed files.
 * @param {string|null} base The commit they are counted from.
 * @returns {object} classifyFile ports.
 */
function portsOf({ domains, closure, siteClosure }, files, base) {
	if (base !== null) fetchOldFiles(base);
	const docs = (file) => DOCS_PREFIXES.some((p) => file.startsWith(p)) || DOCS_ROOT_FILE.test(file);
	const guarded = files.filter((file) =>
		!file.startsWith(SHARED_TREE) && !file.startsWith(rel('tools') + '/') && file.includes('/')
			? true
			: docs(file)
	);
	const siteGuarded = files.filter(
		(file) =>
			driverTreeOf(file) !== null ||
			docs(file) ||
			Classes.HOTSTRING_DATA.test(file) ||
			SHARED_TEST.test(file) ||
			(NATIVE_SOURCE.test(file) && file.startsWith(rel('packages') + '/')) ||
			(file.startsWith(SHARED_TREE) && (file.endsWith('.ahk') || file.endsWith('.lua')))
	);
	return {
		domains,
		closure,
		named: quotedReadPort(guarded),
		siteClosure,
		siteRead: siteReadPort(siteGuarded, siteClosure),
		...(files.includes('package.json') && base !== null ? scriptPorts(base) : {}),
		testCounts: base === null ? [] : files.filter((file) => testCountsAlone(file, base))
	};
}

/**
 * Brings the files of a base into a partial clone in one request. The plan reads the
 * changed lines file by file, and CI fetches without old file contents: each read was a
 * download of its own, 9,956 of them on 2026-12-30, for 27 minutes.
 * @param {string} base
 */
function fetchOldFiles(base) {
	const partial = git(['config', '--default', 'false', '--get', 'remote.origin.promisor']);
	// Git asks at once for all that one command misses, and this one reads every file.
	if (partial.trim() === 'true') git(['diff', '--numstat', '--no-renames', '-z', base, 'HEAD']);
}

/** Whether a site data file differs from a base by the number of tests alone. */
function testCountsAlone(file, base) {
	if (!Classes.COUNTED_DATA.includes(file) || !fs.existsSync(path.join(REPO_ROOT, file)))
		return false;
	if (git(['ls-tree', '--name-only', base, '--', file]) === '') return false;
	return Classes.sameButTestCounts(git(['show', base + ':' + file]), readRepoFile(file));
}

/**
 * For a package.json whose scripts alone changed, the lanes and whether the
 * site jobs run one of them; nothing when a dependency or a pin changed too.
 * @param {string} base
 * @returns {{scriptLanes?: string[], siteScripts?: boolean}}
 */
function scriptPorts(base) {
	const names = Classes.changedScripts(
		git(['show', base + ':package.json']),
		readRepoFile('package.json')
	);
	if (names === null) return {};
	const spells = (text) =>
		names.some((name) =>
			new RegExp('npm(?: run)?[^\\n]* ' + escaped(name) + '(?![\\w:-])').test(text)
		);
	const lane = (name) =>
		[
			rel('github.workflows', 'ci-' + name + '.yml'),
			rel('github') + '/actions/build-' + name + '/action.yml'
		]
			.map(readRepoFile)
			.join('\n');
	return {
		scriptLanes: LANES.filter((name) => spells(lane(name))),
		siteScripts: spells(siteJobsText(readRepoFile(rel('github.workflows', 'ci-common.yml'))))
	};
}

/** A literal text as a regular expression source. */
function escaped(text) {
	return text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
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

/** A branch name Git takes that is no option and holds no range. */
const BRANCH_NAME = /^(?!.*\.\.)[A-Za-z0-9][A-Za-z0-9._/-]*$/;

/**
 * Where HEAD left a branch of the remote.
 * @param {string} branch
 * @returns {string} The commit both hold, the closest when they left each other twice.
 */
function forkPoint(branch) {
	if (!BRANCH_NAME.test(branch)) throw new Error('Invalid base branch: ' + branch);
	return nearestMergeBase(git, 'refs/remotes/origin/' + branch, 'HEAD');
}

// ==================================================
// ==================================================
// ======= 4/ CI entry point ========================
// ==================================================
// ==================================================

/** The native lanes the event and the manual choice selected. */
function selectedLanes(env) {
	const selected = {};
	for (const lane of LANES) {
		const value = env['CI_LANE_' + lane.toUpperCase()];
		if (value !== 'true' && value !== 'false')
			throw new Error('Invalid selected lane for ' + lane + ': ' + value);
		selected[lane] = value === 'true';
	}
	return selected;
}

/**
 * Reads what proves each part: the base of a pull request or of a branch for
 * all of them, or the ledger of the last dev runs.
 */
function partLedger(env, io, repo, parts) {
	if (env.CI_EVENT === 'push')
		return Ledger.readLedger(env.GITHUB_REPOSITORY, parts, {
			readApi: io.readApi,
			readApis: io.readApis,
			descends: (sha) => repo.changedSince(sha) !== null
		});
	const base = comparedWith(env, repo);
	return Object.fromEntries(Object.keys(parts).map((part) => [part, { base, run: '', red: null }]));
}

/** Decides the site chain, and the run whose tested site a skipped one reuses. */
function planSite(entry, planOf, event) {
	const state = PartPlan.standing(entry, planOf);
	const reached = state.plan?.site === true;
	const site = {
		runs: state.whole || reached,
		reason: (reached ? state.plan.siteReason + ' — ' : '') + state.reason,
		run: '',
		sha: ''
	};
	if (site.runs) return site;
	site.reason =
		(state.plan === null ? '' : state.plan.siteReason + ', ') +
		state.reason +
		(event === 'workflow_dispatch' ? '' : '; the deployment reuses the site that run tested');
	// A pull request or a branch never deploys, so it names no run to reuse.
	if (event === 'push') Object.assign(site, { run: entry.run, sha: entry.base });
	return site;
}

/** Decides the job of a phone keyboard. */
function planPhone(phone, entry, planOf) {
	const state = PartPlan.standing(entry, planOf);
	const reaching = state.plan?.[phone] || '';
	return {
		runs: state.whole || reaching !== '',
		reason: (reaching && reaching + ' — ') + state.reason,
		reds: entry.red === null ? [] : [entry.red.job]
	};
}

/** The decisions of a run that does not narrow. */
function completePlan(selected, reason) {
	const lanes = {};
	for (const lane of LANES)
		lanes[lane] = {
			runs: selected[lane],
			tail: selected[lane],
			scope: UnitScope.fullScope(lane, reason),
			reason: selected[lane] ? reason : 'not selected',
			reds: []
		};
	return {
		lanes,
		site: { runs: true, reason, run: '', sha: '' },
		android: { runs: true, reason, reds: [] },
		ios: { runs: true, reason, reds: [] },
		common: { scope: CommonScope.fullScope(), reasons: ['every lot: ' + reason], reds: [] },
		features: []
	};
}

/** The decisions of a dev push, a pull request or a branch run. */
function narrowedPlan(env, io, repo, selected) {
	const lots = lotsOf(env.CI_REF);
	const parts = PartPlan.runParts(lots);
	const ledger = partLedger(env, io, repo, parts);
	// One changed-file set per distinct proof.
	const plans = new Map();
	const planOf = (base) => {
		if (!plans.has(base)) {
			const files = repo.changedSince(base);
			plans.set(base, files === null ? null : planImpact(files, repo.repositoryPorts(files, base)));
		}
		return plans.get(base);
	};
	const lanes = {};
	for (const lane of LANES)
		lanes[lane] = selected[lane]
			? PartPlan.planLane(lane, {
					rowEntry: (row) => ledger[lane + ':' + row],
					tailEntry: ledger[lane],
					planOf,
					unitScope: repo.unitScope
				})
			: {
					...completePlan(selected, '').lanes[lane],
					runs: false,
					tail: false,
					reason: 'not selected'
				};
	const site = planSite(ledger.site, planOf, env.CI_EVENT);
	const android = planPhone('android', ledger.android, planOf);
	const ios = planPhone('ios', ledger.ios, planOf);
	const common = PartPlan.planCommon(lots, {
		lotEntry: (feature) => ledger['common:' + feature],
		planOf,
		checksOf: repo.commonChecks
	});
	if (ledger.site.red !== null) common.reds.push(ledger.site.red.job);
	const features = [...plans.values()].flatMap((plan) => plan?.features || []);
	const plan = { lanes, site, android, ios, common, features: [...new Set(features)].sort() };
	if (env.CI_EVENT !== 'workflow_dispatch') return plan;
	return {
		...plan,
		base: { branch: env.CI_BASE_BRANCH, sha: ledger.site.base },
		devReds: redsOfDev(env, io, repo, parts, plan)
	};
}

/**
 * Plans one CI run: the Unit rows and the tail of each native lane, the lots of
 * Common and its site chain. Writes lane_<lane>, tail_<lane>, unit_scope_<lane>
 * (the JSON the lane receives), unit_rows_<lane> (its persisted summary),
 * common_site, common_scope (the JSON the Common jobs receive), common_checks
 * (its persisted summary), complete (whether the run is complete, which every
 * run that does not narrow is), carried_reds (the older reds this run runs again)
 * android and ios (whether the job of that phone keyboard runs)
 * and, when the site chain is skipped, site_source_run and site_source_sha: the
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
	const repo = io.repo || {
		changedSince,
		forkPoint,
		repositoryPorts: repositoryPortsReader(),
		unitScope: repositoryUnitScope,
		commonChecks: repositoryChecks
	};
	const selected = selectedLanes(env);
	const scope = narrowing({
		event: env.CI_EVENT,
		ref: env.CI_REF,
		release: env.CI_RELEASE,
		scope: env.CI_SCOPE
	});
	const plan = scope.narrow
		? narrowedPlan(env, io, repo, selected)
		: completePlan(selected, scope.reason);
	const { lanes, site, common } = plan;
	const phones = Object.keys(PHONES);
	const reds = [
		...new Set([
			...LANES.flatMap((lane) => lanes[lane].reds),
			...phones.flatMap((phone) => plan[phone].reds),
			...common.reds
		])
	];
	for (const lane of LANES)
		io.log(
			PartPlan.LANE_TITLES[lane] +
				' lane ' +
				(lanes[lane].runs ? 'runs' : 'skipped') +
				': ' +
				lanes[lane].reason +
				'.'
		);
	for (const phone of phones) {
		const { runs, reason } = plan[phone];
		io.log(PHONES[phone].title + ' ' + (runs ? 'runs' : 'skipped') + ': ' + reason + '.');
	}
	io.log('Common site chain ' + (site.runs ? 'runs' : 'skipped') + ': ' + site.reason + '.');
	for (const red of reds) io.log('Still red from an older run, run again whole: ' + red + '.');
	for (const { jobs, run } of (plan.devReds || []).filter(({ runs }) => runs))
		io.log('Red on dev too (run ' + run + '): ' + jobs.join(', ') + '.');
	io.summary(summaryTable(scope, plan, reds));
	for (const lane of LANES) io.output('lane_' + lane + '=' + String(lanes[lane].runs) + '\n');
	for (const lane of LANES) {
		const { mode, rows, whole, files } = lanes[lane].scope;
		io.output('tail_' + lane + '=' + String(lanes[lane].tail) + '\n');
		io.output('unit_scope_' + lane + '=' + JSON.stringify({ mode, rows, whole, files }) + '\n');
		io.output(
			'unit_rows_' +
				lane +
				'=' +
				(lanes[lane].runs ? UnitScope.summary(lanes[lane].scope) : UnitScope.FULL) +
				'\n'
		);
	}
	io.output('complete=' + String(!scope.narrow) + '\n');
	io.output('android=' + String(plan.android.runs) + '\n');
	io.output('ios=' + String(plan.ios.runs) + '\n');
	io.output('common_site=' + String(site.runs) + '\n');
	io.output('common_scope=' + JSON.stringify(common.scope) + '\n');
	io.output('common_checks=' + CommonScope.summary(common.scope) + '\n');
	io.output('carried_reds=' + carriedNames(reds) + '\n');
	io.output('site_source_run=' + site.run + '\n');
	io.output('site_source_sha=' + site.sha + '\n');
	return Object.fromEntries(LANES.map((lane) => [lane, lanes[lane].runs]));
}

/** The older reds as one plan field: their names, cut with a count past its bound. */
function carriedNames(reds) {
	const kept = [];
	for (const red of reds) {
		if ([...kept, red].join(', ').length > MAX_CARRIED) break;
		kept.push(red);
	}
	const more = reds.length - kept.length;
	return kept.join(', ') + (more > 0 ? ' and ' + more + ' more' : '');
}

/**
 * The JS checks a set of changes needs: the pre-push hook's own selection.
 * @param {{files: object[]}} plan planImpact of the changes.
 * @param {string} base Their base commit.
 * @returns {Set<string>}
 */
function repositoryChecks(plan, base) {
	const Verify = require('../../test/verify-change.cjs');
	return Verify.changeCheckIds(
		plan.files.map((record) => record.file),
		Verify.diffTextReader(base + '..HEAD')
	);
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
	const Verify = require('../../test/verify-change.cjs');
	const changedText = Verify.diffTextReader(base + '..HEAD');
	return UnitScope.unitScope(lane, plan, (files) => Verify.driverTestScope(files, changedText));
}

// Exported before the command line runs: verify-change, which a plan loads for its
// test selection, requires this module back.
module.exports = {
	LANES,
	SITE_CHAIN_JOBS,
	INFRASTRUCTURE_PREFIXES,
	INFRASTRUCTURE_FILES,
	DOCS_PREFIXES,
	classifyFile,
	classifySiteFile,
	WEB_ASSET,
	treeClosures,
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
	laneToolClosure,
	quotedReadPort,
	toolsIndex,
	repositoryPorts,
	repositoryPortsReader,
	summaryTable,
	carriedNames,
	main
};

if (require.main === module) {
	try {
		const { readGitHubApi, readGitHubApis } = require('../runner/github-api-read.cjs');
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
		} else if (command === 'plan' && rest.length === 1) {
			const files = changedSince(rest[0]);
			if (files === null) throw new Error('HEAD does not descend from ' + rest[0]);
			const plan = planImpact(files, repositoryPorts(files));
			process.stdout.write(JSON.stringify({ ...plan, files: undefined }, null, 2) + '\n');
		} else {
			throw new Error(`Usage: node ${path.relative(REPO_ROOT, __filename)} ci | plan <base>`);
		}
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}
