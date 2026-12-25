// tools/ci/publishing/package-publication-plan.cjs

/**
 * ==============================================================================
 * MODULE: Package Publication Plan
 * DESCRIPTION:
 * Lists the modules the « Publish packages » workflow releases to npm and to
 * PyPI (restructure plan section 9.5), and with --unpublished only the ones
 * whose version the registry does not hold yet. The workflow publishes
 * exactly this list, with trusted publishing (OIDC) and no stored token.
 *
 * FEATURES & RATIONALE:
 * 1. One source: the module registry (modules.cjs) names every
 *    package; its package.json says whether it goes to npm (no "private"),
 *    and a pyproject.toml beside it says whether it goes to PyPI (a
 *    [project] table without the « Private :: Do Not Upload » classifier).
 *    No package list is kept in the workflow.
 * 2. Fail fast: a package that leaves private without the provenance
 *    settings, a version, its README or the repository npm compares with the
 *    provenance, or a registry answer other than found or not found, stops the
 *    plan rather than publishing half of it. A prepared package (a
 *    publishConfig, still private) is held to the same rules before its day.
 * 3. Version-driven releases: a package is published once per version, when
 *    that version reaches main; bumping the version is the release request.
 * 4. A first version is no failure: npm accepts a trusted publisher only on a
 *    package it knows, so one it does not know is left out of the list with a
 *    notice, and the maintainer publishes it by hand (GUIDE). PyPI needs no
 *    such exception, as its pending publishers create the project.
 * 5. Pure core: planPublication() takes the registry and a file reader, so
 *    the gate's self-tests feed it planted modules without touching the tree.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { loadModules } = require('../../lib/modules/modules.cjs');

// The PyPI classifier that marks a project as never to upload, as PyPI itself refuses it.
const PRIVATE_CLASSIFIER = 'Private :: Do Not Upload';

// The registries the plan reads to tell a released version from a new one.
const NPM_REGISTRY = 'https://registry.npmjs.org';
const PYPI_JSON = 'https://pypi.org/pypi';

// How the maintainer publishes the first version of a package.
const GUIDE = repoPaths.rel('docs', 'howto', 'publish-a-package.md');

// A SemVer 2.0 version, the form both registries accept from this repository.
const SEMVER = /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(-[0-9A-Za-z.-]+)?$/;

// The repository npm and its provenance name, read from the one URL that spells it.
const REPOSITORY_URL = `git+${repoPaths.manifest.release_download.split('/releases/')[0]}.git`;

/**
 * Lists what a package.json lacks to be published.
 * @param {object} pkg The package.json.
 * @param {string} dir The package's repository-relative folder.
 * @returns {string[]} The problems, each naming the file.
 */
function npmProblems(pkg, dir) {
	const where = `${dir}/package.json`;
	const { publishConfig = {}, repository = {} } = pkg;
	const problems = [];
	if (!SEMVER.test(String(pkg.version)))
		problems.push(`${where}: version « ${pkg.version} » is not SemVer`);
	if (publishConfig.access !== 'public' || publishConfig.provenance !== true)
		problems.push(
			`${where}: a public package declares publishConfig { access: "public", provenance: true }`
		);
	if (!publishConfig.exports)
		problems.push(`${where}: a public package names what npm receives in publishConfig.exports`);
	if (typeof pkg.license !== 'string' || pkg.license === '')
		problems.push(`${where}: a public package names its license`);
	if (!Array.isArray(pkg.files) || !pkg.files.includes('README.md'))
		problems.push(`${where}: a public package ships its README.md through "files"`);
	if (repository.url !== REPOSITORY_URL || repository.directory !== dir)
		problems.push(
			`${where}: a public package declares repository { url: "${REPOSITORY_URL}", directory: "${dir}" }, which npm compares with the provenance`
		);
	return problems;
}

/**
 * Reads the [project] table of a pyproject.toml: its name, version and
 * classifiers. Only the keys the plan needs, written one per line or as a
 * one-line or multi-line string array, as every pyproject.toml of the
 * repository writes them.
 * @param {string} text The pyproject.toml content.
 * @returns {{name: string|null, version: string|null, classifiers: string[]}|null}
 *   The table, or null when the file has no [project] table.
 */
function readPyProject(text) {
	const lines = text.split('\n');
	const start = lines.findIndex((line) => line.trim() === '[project]');
	if (start < 0) return null;
	const project = { name: null, version: null, classifiers: [] };
	let inClassifiers = false;
	for (const raw of lines.slice(start + 1)) {
		const line = raw.trim();
		if (/^\[/.test(line) && !inClassifiers) break;
		if (inClassifiers) {
			for (const match of line.matchAll(/"([^"]*)"/g)) project.classifiers.push(match[1]);
			if (line.includes(']')) inClassifiers = false;
			continue;
		}
		const pair = /^(name|version)\s*=\s*"([^"]*)"\s*$/.exec(line);
		if (pair) project[pair[1]] = pair[2];
		const list = /^classifiers\s*=\s*\[(.*)$/.exec(line);
		if (list) {
			for (const match of list[1].matchAll(/"([^"]*)"/g)) project.classifiers.push(match[1]);
			inClassifiers = !list[1].includes(']');
		}
	}
	return project;
}

/**
 * Builds the publication plan from the module registry.
 * @param {Array<{name: string, dir: string, kind: string}>} modules The module registry.
 * @param {(rel: string) => string|null} readFile Reads a repository file, null when absent.
 * @returns {{npm: Array<{name: string, dir: string, version: string}>,
 *   pypi: Array<{name: string, dir: string, version: string}>}} What each registry receives.
 */
function planPublication(modules, readFile) {
	const plan = { npm: [], pypi: [] };
	const problems = [];
	for (const module of modules) {
		if (module.kind === 'app') continue;
		const pkgText = readFile(`${module.dir}/package.json`);
		const pkg = pkgText === null ? null : JSON.parse(pkgText);
		if (pkg && (pkg.private !== true || pkg.publishConfig))
			problems.push(...npmProblems(pkg, module.dir));
		if (pkg && pkg.private !== true)
			plan.npm.push({ name: pkg.name, dir: module.dir, version: String(pkg.version) });
		const pyText = readFile(`${module.dir}/pyproject.toml`);
		const project = pyText === null ? null : readPyProject(pyText);
		if (project && !project.classifiers.includes(PRIVATE_CLASSIFIER)) {
			const where = `${module.dir}/pyproject.toml`;
			if (!project.name) problems.push(`${where}: [project] names the distribution`);
			if (!project.version || !SEMVER.test(project.version))
				problems.push(`${where}: version « ${project.version} » is not SemVer`);
			plan.pypi.push({ name: project.name, dir: module.dir, version: String(project.version) });
		}
	}
	if (problems.length) throw new Error(`package publication plan:\n  ${problems.join('\n  ')}`);
	return plan;
}

/**
 * Whether a registry already holds a version, read from its HTTP status.
 * @param {string} url The registry document of that exact version.
 * @returns {Promise<boolean>} True on 200, false on 404; any other answer throws.
 */
async function registryHolds(url) {
	const response = await fetch(url, { headers: { accept: 'application/json' } });
	if (response.status === 200) return true;
	if (response.status === 404) return false;
	throw new Error(`registry answered ${response.status} for ${url}`);
}

/**
 * Keeps only the entries whose version their registry does not hold.
 * @param {ReturnType<typeof planPublication>} plan The whole plan.
 * @returns {Promise<ReturnType<typeof planPublication> & {byHand: string[]}>} The versions
 *   still to publish, and the packages npm does not know, which only a person can create.
 */
async function unpublished(plan) {
	const npm = [];
	const byHand = [];
	for (const entry of plan.npm) {
		const document = `${NPM_REGISTRY}/${entry.name.replace('/', '%2F')}`;
		if (await registryHolds(`${document}/${entry.version}`)) continue;
		if (await registryHolds(document)) npm.push(entry);
		else byHand.push(entry.name);
	}
	const pypi = [];
	for (const entry of plan.pypi)
		if (
			!(await registryHolds(`${PYPI_JSON}/${encodeURIComponent(entry.name)}/${entry.version}/json`))
		)
			pypi.push(entry);
	return { npm, pypi, byHand };
}

/**
 * Prints the plan, or writes it as the workflow's step outputs.
 * @param {string[]} argv The command-line flags: --unpublished, --github-output.
 * @returns {Promise<void>}
 */
async function main(argv) {
	const known = new Set(['--unpublished', '--github-output']);
	const unknown = argv.filter((arg) => !known.has(arg));
	if (unknown.length) throw new Error(`unknown argument(s): ${unknown.join(' ')}`);
	const root = repoPaths.REPO_ROOT;
	const readFile = (rel) => {
		const file = path.join(root, rel);
		return fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null;
	};
	const whole = planPublication(loadModules(root), readFile);
	const { byHand, ...plan } = argv.includes('--unpublished')
		? await unpublished(whole)
		: { ...whole, byHand: [] };
	// GitHub shows a « ::notice:: » line on the run's page; the plan alone goes to stdout.
	for (const name of byHand)
		process.stderr.write(
			`::notice::${name}: npm does not know this package yet, so nothing is sent; its first version is published by hand (${GUIDE}).\n`
		);
	if (argv.includes('--github-output')) {
		const target = process.env.GITHUB_OUTPUT;
		if (!target) throw new Error('--github-output needs GITHUB_OUTPUT');
		fs.appendFileSync(
			target,
			`npm=${JSON.stringify(plan.npm)}\npypi=${JSON.stringify(plan.pypi)}\n`
		);
	}
	process.stdout.write(`${JSON.stringify(plan, null, '\t')}\n`);
}

if (require.main === module)
	main(process.argv.slice(2)).catch((error) => {
		process.stderr.write(`package-publication-plan: ${error.message}\n`);
		process.exit(1);
	});

module.exports = Object.freeze({
	PRIVATE_CLASSIFIER,
	REPOSITORY_URL,
	readPyProject,
	planPublication,
	registryHolds,
	unpublished
});
