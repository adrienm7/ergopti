// tools/test/lib/common-job-tools.cjs

/**
 * ==============================================================================
 * MODULE: Native Tools Of The Common Jobs
 * DESCRIPTION:
 * What the two jobs that run the shared JS lots install, for the wiring check of the
 * pipeline: a lot that misses its tool turns the whole lane red.
 *
 * FEATURES & RATIONALE:
 * 1. The needs come from the checks themselves: the "requires" of every check the lots
 *    of a job hold. A list kept by hand had no LuaJIT for Unit when two of its checks
 *    began to replay the words on it, and only the CI could tell.
 * 2. Every prerequisite says who provides it on the runner, its image or a package. One
 *    this module does not know is refused, never taken for present.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const YAML = require('yaml');
const { stageOf } = require('../../ci/scope/js-feature-matrix.cjs');

/** The job of ci-common.yml that runs the JS lots of each stage. */
const STAGE_JOBS = { unit: 'shared-validation', integration: 'common-integration' };
const LOT_PLATFORM = 'linux';
/** The prerequisites the image of the Ubuntu runner holds. */
const RUNNER_IMAGE = new Set(
	[
		[
			'python',
			'python3',
			'pwsh',
			'javac',
			'cc',
			'go',
			'cargo',
			'bzip2',
			'zstd',
			'sqlite3',
			'dpkg-deb'
		],
		['symlink', 'git-long-paths']
	].flat()
);
/** The packages that provide each of the others. */
const PACKAGES = {
	lua: ['lua5.4'],
	'lua5.4': ['lua5.4'],
	luajit: ['luajit'],
	makensis: ['nsis'],
	xmllint: ['libxml2-utils'],
	'7z': ['p7zip-full'],
	llvm: ['clang', 'lld', 'llvm'],
	zsh: ['zsh']
};
// What the lots reach without a check that declares it. npm run gen, which the no-drift
// and drift-guard gates start, generates the installer stub with makensis. The replays of
// the shared engines say a missing interpreter and go on, except on CI, where they fail:
// a declaration would read their real reds on a host without it as « not run here ».
const REPLAY = 'the replay of the shared engines on both interpreters of the drivers';
const INDIRECT = { makensis: 'npm run gen', 'lua5.4': REPLAY, luajit: REPLAY };

/**
 * What the lots of one stage need, each with one check that says so.
 * @param {{id: string, feature: string, platforms?: string[], requires?: string[]}[]} checks
 * @param {string} stage unit or integration.
 * @returns {Map<string, string>} Prerequisite to who asks for it.
 */
function neededBy(checks, stage) {
	const needs = new Map(Object.entries(INDIRECT));
	for (const { id, feature, platforms, requires = [] } of checks) {
		if (stageOf({ suite: 'js', feature }) !== stage) continue;
		if (platforms && !platforms.includes(LOT_PLATFORM)) continue;
		for (const name of requires) if (!needs.has(name)) needs.set(name, id);
	}
	return needs;
}

/**
 * What is missing from the installation steps of these jobs.
 * @param {string} source The text of ci-common.yml.
 * @param {object[]} checks The checks of the JS inventory.
 * @returns {string[]} One sentence for each tool or step.
 */
function commonGeneratorToolProblems(source, checks) {
	const problems = [];
	const jobs = YAML.parse(source, { uniqueKeys: true }).jobs;
	for (const [stage, id] of Object.entries(STAGE_JOBS)) {
		const installs = (jobs[id]?.steps || []).filter(
			(step) => typeof step.run === 'string' && step.run.includes('/ubuntu_apt.py')
		);
		if (installs.length !== 1) {
			problems.push(`Common ${id} must install its native tools through one ubuntu_apt.py step`);
			continue;
		}
		const installed = installs[0].run.split('ubuntu_apt.py')[1].split(/\s+/);
		for (const [name, asker] of neededBy(checks, stage)) {
			if (RUNNER_IMAGE.has(name)) continue;
			if (!Object.hasOwn(PACKAGES, name)) {
				problems.push(`${asker} requires ${name}: say here who provides it to Common ${id}`);
				continue;
			}
			for (const pack of PACKAGES[name])
				if (!installed.includes(pack))
					problems.push(`Common ${id} must install ${pack}: ${asker} requires ${name}`);
		}
	}
	return problems;
}

/**
 * Fails unless a check that begins to need a tool its job lacks is refused before the CI
 * runs it: a tool with a known package, and one nobody here provides.
 * @param {string} source The text of ci-common.yml.
 * @param {object[]} checks The checks of the JS inventory.
 */
function mustRefuseUnprovidedTools(source, checks) {
	const text = source.replaceAll(' libxml2-utils ', ' ');
	for (const [name, problem] of [
		['xmllint', 'Common common-integration must install libxml2-utils: planted requires xmllint'],
		['new-tool', 'planted requires new-tool: say here who provides it to Common common-integration']
	]) {
		const planted = { id: 'planted', feature: 'integration-planted', requires: [name] };
		assert.ok(commonGeneratorToolProblems(text, [...checks, planted]).includes(problem), name);
	}
}

module.exports = { commonGeneratorToolProblems, mustRefuseUnprovidedTools };
