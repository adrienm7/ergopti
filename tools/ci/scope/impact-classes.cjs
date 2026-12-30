// tools/ci/scope/impact-classes.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Classes
 * DESCRIPTION:
 * The path classes that can break less than a whole native lane: packaged
 * hotstrings, translations, shared window assets, unit tests, shared packages,
 * the site's sibling applications, workflows, package.json scripts, ratchet
 * baselines and repository settings. change-impact.cjs asks this module first
 * and falls back to its own rules, so a path no class knows still runs
 * everything.
 *
 * FEATURES & RATIONALE:
 * 1. A lane has two parts: its Unit rows, and its tail (Integration, E2E,
 *    Build, Install and launch). A class names the lanes whose rows it can
 *    break and, apart, those whose tail it can: a translation or a unit test
 *    never reaches a package or a launch.
 * 2. A packaged hotstring is data every driver reads through one shared
 *    grammar. Its format, schema, order, duplicates and the site's copy are
 *    checked once, in Common; a complete run replays it on every OS.
 * 3. A package reaches a driver through its generated mount, which changes with
 *    it (Common refuses a stale one) and is classified as the file it is.
 * 4. Settings of editors and formatters are listed by name: a new root file is
 *    unclassified until someone says what it can break.
 * ==============================================================================
 */

'use strict';

const { rel, manifest } = require('#paths');
const { APP_REL: APP, TREE_NAMES, TREES_REL, sharedRel } = require('../../lib/paths.cjs');
const { runnerPath } = require('../../lib/drivers/driver-tests.cjs');

const LANES = Object.freeze(['windows', 'macos', 'linux']);
const SHARED = sharedRel() + '/';
const WORKFLOWS = rel('github.workflows') + '/';
const ACTIONS = rel('github') + '/actions/';
const FORMS = rel('github') + '/ISSUE_TEMPLATE/';
const APPS = APP.slice(0, APP.lastIndexOf('/') + 1);

const HOTSTRING_DATA = new RegExp('^' + SHARED + 'hotstrings/data/.+\\.toml$');
const LOCALE = new RegExp(
	'^(?:' + rel('i18n') + '/data|' + rel('i18n.package') + ')/locales/[^/]+\\.json$'
);
const WINDOW_ASSET = new RegExp('^' + rel('lab.ui') + '/.+\\.(?:html?|css|m?js|cjs|json|svg|png)$');
const LANE_TEST = new RegExp('^' + TREES_REL + '/(windows|macos|linux)/tests/(?:unit|meta)/');
const BASELINE = new RegExp(
	'^' + rel('tools') + '/lint/baselines/[a-z0-9-]+-(?:baseline|exceptions)\\.json$'
);
// The versions of the formats and their shapes: one check of Common reads them.
const REGISTERS = Object.freeze([
	'manifest/formats.json',
	'manifest/format-shapes.json',
	// What each phone has and which test proves a Linux feature: tables of the parity checks.
	sharedRel('settings/data/features/phone_parity.toml'),
	sharedRel('settings/data/features/linux_evidence.json')
]);
const REGISTER_REASON = 'a register Common checks';
// The calls a driver resolves a manifest id with (repo_root.lua, repo_paths.ahk).
const RESOLVES_ID = String.raw`\b(?:Abs|id_from_tree|above)\([^)]*`;
// The generated site data that states how many tests there are, among the rest.
const COUNTED_DATA = Object.freeze(
	['site_content.json', 'data_keys.json'].map((name) =>
		rel('site', 'content/data/_generated/' + name)
	)
);
// The composite actions a lane's own jobs run.
const LANE_ACTIONS = Object.freeze({
	'build-windows': 'windows',
	'build-macos': 'macos',
	'build-managed-ollama': 'macos',
	'build-linux': 'linux'
});
// Workflows of the CI run itself; every other one runs on its own trigger.
const PLANNING_WORKFLOW = 'ci.yml';
/** The recorded shape of each versioned format: one gate of Common alone reads it. */
const FORMAT_SHAPES = 'manifest/format-shapes.json';
/** Root files no build, package or driver test reads. */
const SETTINGS_FILES = Object.freeze([
	'.commitlintrc.json',
	'.editorconfig',
	'.gitignore',
	'.luacheckrc',
	'.prettierignore',
	'.prettierrc',
	'CNAME',
	'stryker.config.mjs',
	'tsconfig.base.json',
	'vite.config.js'
]);
const SETTINGS_FOLDERS = Object.freeze(['.changeset/', '.vscode/', '.zed/', '.signpath/']);
/** Root files that choose a toolchain or how a checkout is written. */
const TOOLCHAIN_FILES = Object.freeze(['.gitattributes', '.npmrc', '.python-version', 'mise.toml']);

/** One class record; tail defaults to the lanes whose rows it can break. */
function record(kind, lanes, reason, extra = {}) {
	const ordered = LANES.filter((lane) => lanes.includes(lane));
	return { kind, lanes: ordered, tail: ordered, full: false, features: [], reason, ...extra };
}

/** The class of a GitHub configuration file, or null for one of the whole run. */
function githubClass(file) {
	if (file.startsWith(WORKFLOWS)) {
		const name = file.slice(WORKFLOWS.length);
		if (name === PLANNING_WORKFLOW) return null;
		const lane = LANES.find((candidate) => name === 'ci-' + candidate + '.yml');
		if (lane) return record('workflow', [lane], 'the ' + lane + ' lane workflow');
		if (name === 'ci-common.yml')
			return record('workflow', [], 'the Common workflow', { common: true });
		return record('workflow', [], 'a workflow no CI lane runs');
	}
	if (file.startsWith(ACTIONS)) {
		const action = file.slice(ACTIONS.length).split('/')[0];
		if (Object.hasOwn(LANE_ACTIONS, action))
			return record('workflow', [LANE_ACTIONS[action]], 'an action of the lane');
		return record('workflow', [], 'an action no CI lane runs');
	}
	return null;
}

/** A package, or one of the site's sibling applications: only what quotes it. */
function quotedOnly(kind, unread) {
	return (file, { readers }) => {
		const lanes = readers(file);
		return record(kind, lanes, lanes.length ? 'read by a lane source' : unread);
	};
}

/**
 * Whether a quoted name is a word of the source rather than a folder it reads. The
 * manifest names packages by plain words (actions, metrics, workflows), and each
 * driver line holding one of them as text ran its system for the whole package.
 * @param {string} name The quoted name.
 * @param {string} line The source line that holds it.
 * @returns {boolean}
 */
function isPlainWord(name, line) {
	if (!/^\w+$/.test(name) || !Object.hasOwn(manifest.anchors, name)) return false;
	return !new RegExp(RESOLVES_ID + `["']${name}["']`).test(line);
}

/** Data a lane's unit tests may read, which never reaches a package or launch. */
const testedData =
	(reason) =>
	(file, { featuresOf }) =>
		record('data', LANES, reason, { tail: [], features: featuresOf(file) });

/** The classes in order, each with the paths it takes. */
const CLASSES = Object.freeze([
	[
		(file, { scriptLanes }) => file === 'package.json' && Boolean(scriptLanes),
		(file, { scriptLanes }) =>
			record(
				'tools',
				scriptLanes,
				scriptLanes.length ? 'an npm script the lane runs' : 'npm scripts Common runs'
			)
	],
	[
		(file) => TOOLCHAIN_FILES.includes(file),
		() => record('infrastructure', LANES, 'toolchain or checkout setting', { full: true })
	],
	// The report windows name a form in an address; a test that reads its file would run.
	[
		(file) => file.startsWith(FORMS),
		(file, ports) => ({
			...quotedOnly('data', 'a form of the issue tracker')(file, ports),
			tail: []
		})
	],
	[(file) => file.startsWith(rel('github') + '/'), githubClass],
	[
		(file) => file === FORMAT_SHAPES,
		() => record('data', [], 'format shapes: checked once, in Common')
	],
	[
		(file) => HOTSTRING_DATA.test(file),
		(file, { featuresOf }) =>
			record('data', [], 'packaged hotstrings: checked once, in Common', {
				features: featuresOf(file)
			})
	],
	[
		(file) => LOCALE.test(file) && file.startsWith(APP + '/'),
		testedData('translations: the tests that read them')
	],
	[(file) => WINDOW_ASSET.test(file), testedData('shared window: the tests that name it')],
	[
		(file) => LANE_TEST.test(runnerPath(file)),
		(file, { featuresOf }) => {
			const [, lane] = LANE_TEST.exec(runnerPath(file));
			return record('driver', [lane], lane + ' unit test', {
				tail: [],
				features: featuresOf(file)
			});
		}
	],
	[(file) => BASELINE.test(file), () => record('tools', [], 'a ratchet Common checks')],
	[(file) => REGISTERS.includes(file), () => record('tools', [], REGISTER_REASON)],
	[
		(file) => file.startsWith(rel('packages') + '/'),
		quotedOnly('package', 'a package: its mounts carry it to the drivers')
	],
	[
		(file) => file.startsWith(APPS) && !file.startsWith(APP + '/'),
		quotedOnly('site', 'a web application')
	],
	// Its documentation has a rule of its own in change-impact.
	[
		(file) =>
			file.startsWith(APP + '/') &&
			!file.startsWith(rel('ergoptia.docs') + '/') &&
			!TREE_NAMES.some((tree) => file.startsWith(TREES_REL + '/' + tree + '/')),
		quotedOnly('application', 'the application outside its driver trees')
	],
	[
		(file) =>
			SETTINGS_FILES.includes(file) || SETTINGS_FOLDERS.some((folder) => file.startsWith(folder)),
		() => record('settings', [], 'repository settings')
	]
]);

/**
 * The narrower class of a changed file, or null when change-impact's own rules
 * decide.
 * @param {string} file Repo-relative POSIX path.
 * @param {object} ports
 * @param {(file: string) => string[]} ports.readers Lanes whose own sources
 *   read the file, or a folder of it, in a quoted string.
 * @param {(file: string) => string[]} ports.featuresOf Feature domains of a file.
 * @param {string[]|null} ports.scriptLanes For a package.json whose scripts
 *   alone changed, the lanes that run one of them; null otherwise.
 * @returns {object|null}
 */
function impactClass(file, ports) {
	const found = CLASSES.find(([takes]) => takes(file, ports));
	return found ? found[1](file, ports) : null;
}

/**
 * The npm scripts that differ between two package.json texts, or null when
 * anything else does: a dependency, an engine or the module map.
 * @param {string} before
 * @param {string} after
 * @returns {string[]|null}
 */
function changedScripts(before, after) {
	const [old, now] = [before, after].map((text) => JSON.parse(text));
	const rest = ({ scripts, ...others }) => JSON.stringify(others);
	if (rest(old) !== rest(now)) return null;
	const names = new Set([...Object.keys(old.scripts || {}), ...Object.keys(now.scripts || {})]);
	return [...names].filter((name) => old.scripts?.[name] !== now.scripts?.[name]).sort();
}

/**
 * Whether two texts of the site data say the same but for the number of tests.
 * @param {string} before
 * @param {string} after
 * @returns {boolean}
 */
function sameButTestCounts(before, after) {
	const rest = (text) => {
		const data = JSON.parse(text);
		if (data.counts) delete data.counts.tests;
		for (const key of Object.keys(data.keys ?? {}))
			if (key.startsWith('counts.tests.')) delete data.keys[key];
		return JSON.stringify(data);
	};
	return rest(before) === rest(after);
}

module.exports = {
	COUNTED_DATA,
	REGISTERS,
	REGISTER_REASON,
	isPlainWord,
	sameButTestCounts,
	BASELINE,
	HOTSTRING_DATA,
	impactClass,
	changedScripts
};
