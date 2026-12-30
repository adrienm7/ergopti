// tools/test/test-supply-chain.cjs

/**
 * ==============================================================================
 * MODULE: Supply Chain Gate
 * DESCRIPTION:
 * Holds the three supply-chain pieces of engineering platform item 9 to the
 * tree they describe:
 * 1. dependabot.yml has one entry per lockfile directory (npm
 *    package-lock.json, uv.lock, SwiftPM Package.resolved), each against dev,
 *    weekly and grouped, plus the GitHub Actions entry for the workflows and
 *    the composite actions. A lockfile without an entry is never updated, and
 *    Dependabot reports an entry whose lockfile is gone only in its own log.
 *    Test fixtures are not dependencies, and a lockfile a generator mounts is
 *    updated at its source.
 * 2. The Scorecard workflow scores main with read-only default permissions
 *    and publishes its results, and the README shows its badge.
 * 3. The release SBOM (build-sbom.cjs) builds from the committed
 *    sources, is byte-identical across two builds, refuses a planted asset
 *    without a hash, a bad version and an unknown lockfile version, keeps the
 *    stronger scope of a package two locks list, and the publication action
 *    writes it among the release assets before its first side effect.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { matching } = require('../lib/path_pattern.cjs');
const fs = require('node:fs');
const path = require('node:path');
const YAML = require('yaml');
const { repositoryFiles } = require('../lib/modules/modules.cjs');
const { allOutputs } = require('../build/generators/generators.cjs');
const sbom = require('../build/release/build-sbom.cjs');
const products = require('../lib/product/products.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const DEPENDABOT_REL = repoPaths.rel('github', 'dependabot.yml');
const SCORECARD_REL = repoPaths.rel('github.workflows', 'scorecard.yml');
const PUBLISH_REL = repoPaths.rel('github', 'actions', 'publish-release', 'action.yml');
const SBOM_ASSET = `${products.name('app', 'slug')}-sbom.cdx.json`;
const BRANCH = 'dev';
// The lockfile each ecosystem's entry stands for.
const LOCKFILES = Object.freeze({
	'package-lock.json': 'npm',
	'uv.lock': 'uv',
	'Package.resolved': 'swift'
});
const FIXTURES = `${repoPaths.rel('tools.test', 'fixtures')}/`;
const ACTION_DIRECTORIES = Object.freeze(['/', '/.github/actions/*']);

const read = (rel) => readSpelled(path.join(ROOT, rel));
const failures = [];

/**
 * Lists the lockfiles Dependabot must watch, as `ecosystem directory` keys.
 * @param {string[]} files The tracked files.
 * @param {Set<string>} generated The generator outputs.
 * @returns {string[]} The sorted keys.
 */
function expectedEntries(files, generated) {
	return files
		.filter((rel) => Object.hasOwn(LOCKFILES, path.posix.basename(rel)))
		.filter((rel) => !rel.startsWith(FIXTURES) && !generated.has(rel))
		.map((rel) => {
			const dir = path.posix.dirname(rel);
			return `${LOCKFILES[path.posix.basename(rel)]} /${dir === '.' ? '' : dir}`;
		})
		.sort();
}

/**
 * Checks the Dependabot configuration against the expected lockfile entries.
 * @param {object} config The parsed dependabot.yml.
 * @param {string[]} expected The expected `ecosystem directory` keys.
 * @returns {string[]} The problems found.
 */
function checkDependabot(config, expected) {
	const problems = [];
	if (config.version !== 2) problems.push('version must be 2');
	const updates = Array.isArray(config.updates) ? config.updates : [];
	const found = [];
	let actions = null;
	for (const [index, entry] of updates.entries()) {
		const where = `updates[${index}] (${entry['package-ecosystem']})`;
		if (entry['target-branch'] !== BRANCH)
			problems.push(`${where}: target-branch must be ${BRANCH}`);
		if (entry.schedule?.interval !== 'weekly')
			problems.push(`${where}: the schedule must be weekly`);
		const groups = Object.values(entry.groups || {});
		if (groups.length !== 1 || JSON.stringify(groups[0].patterns) !== '["*"]')
			problems.push(`${where}: one group taking every dependency (patterns ['*']) expected`);
		if (entry['package-ecosystem'] === 'github-actions') {
			actions = entry;
			continue;
		}
		if (typeof entry.directory !== 'string') problems.push(`${where}: one directory expected`);
		else found.push(`${entry['package-ecosystem']} ${entry.directory}`);
	}
	found.sort();
	for (const key of expected.filter((k) => !found.includes(k)))
		problems.push(`lockfile without an entry: ${key}`);
	for (const key of found.filter((k) => !expected.includes(k)))
		problems.push(`entry without a lockfile: ${key}`);
	if (new Set(found).size !== found.length) problems.push('two entries watch one lockfile');
	if (!actions) problems.push('no github-actions entry');
	else if (JSON.stringify(actions.directories) !== JSON.stringify(ACTION_DIRECTORIES))
		problems.push(`the github-actions entry must watch ${ACTION_DIRECTORIES.join(' and ')}`);
	return problems;
}

// ----- 1. Dependabot -----
const expected = expectedEntries(repositoryFiles(ROOT), new Set(allOutputs()));
assert.ok(
	expected.length >= 3,
	`only ${expected.length} lockfile(s) found: the scan reads nothing`
);
assert.match(
	checkDependabot({ version: 2, updates: [] }, ['npm /']).join(),
	/lockfile without an entry: npm \/.*no github-actions entry/
);
assert.match(
	checkDependabot(
		{
			version: 2,
			updates: [
				{
					'package-ecosystem': 'npm',
					directory: '/gone',
					'target-branch': 'main',
					schedule: { interval: 'daily' }
				}
			]
		},
		[]
	).join(),
	/target-branch must be dev.*weekly.*one group.*entry without a lockfile: npm \/gone/
);
failures.push(
	...checkDependabot(YAML.parse(read(DEPENDABOT_REL)), expected).map(
		(problem) => `${DEPENDABOT_REL}: ${problem}`
	)
);

// ----- 2. Scorecard -----
const scorecard = YAML.parse(read(SCORECARD_REL));
if (scorecard.permissions !== 'read-all')
	failures.push(`${SCORECARD_REL}: the default permissions must be read-all`);
if (JSON.stringify(scorecard.on?.push?.branches) !== '["main"]')
	failures.push(
		`${SCORECARD_REL}: Scorecard scores the default branch, so it runs on pushes to main`
	);
const scorecardStep = Object.values(scorecard.jobs || {})
	.flatMap((job) => job.steps || [])
	.find((step) => String(step.uses).startsWith('ossf/scorecard-action@'));
if (!scorecardStep || scorecardStep.with?.publish_results !== true)
	failures.push(`${SCORECARD_REL}: the scorecard-action step must publish its results`);
if (
	!read('README.md').includes(
		'https://api.scorecard.dev/projects/github.com/adrienm7/ergopti/badge'
	)
)
	failures.push('README.md: the OpenSSF Scorecard badge is missing');

// ----- 3. SBOM -----
const sources = sbom.readSources(ROOT);
const first = JSON.stringify(sbom.buildSbom({ version: '1.2.3', ...sources }));
assert.equal(JSON.stringify(sbom.buildSbom({ version: '1.2.3', ...sources })), first);
const document = JSON.parse(first);
assert.equal(document.bomFormat, 'CycloneDX');
assert.equal(document.metadata.component.version, '1.2.3');
assert.ok(document.components.some((c) => c['bom-ref'].startsWith('vendor:') && c.hashes));
assert.ok(document.components.some((c) => c.purl.startsWith('pkg:npm/')));
assert.ok(
	document.components.some((c) => c.purl.startsWith('pkg:pypi/') && c.scope === 'required')
);
assert.throws(() => sbom.buildSbom({ version: 'v1', ...sources }), /MAJOR\.MINOR\.PATCH/);
assert.throws(
	() =>
		sbom.buildSbom({
			version: '1.0.0',
			...sources,
			vendor: { schema_version: 1, assets: [{ file: 'x.js', package: 'x', version: '1' }] }
		}),
	/has no SHA-256/
);
assert.throws(
	() =>
		sbom.buildSbom({ version: '1.0.0', ...sources, lock: { lockfileVersion: 1, packages: {} } }),
	/lockfileVersion 1/
);
const lock = (name) =>
	`[[package]]\nname = "${name}"\nversion = "1.0"\nsource = { registry = "https://pypi.org/simple" }\n`;
const merged = sbom.buildSbom({
	version: '1.0.0',
	...sources,
	uvLocks: [
		{ rel: 'tools.lock', scope: 'excluded', text: lock('shared') },
		{ rel: 'app.lock', scope: 'required', text: `${lock('shared')}${lock('only-app')}` }
	]
});
assert.deepEqual(
	merged.components.filter((c) => c.purl.startsWith('pkg:pypi/')).map((c) => [c.name, c.scope]),
	[
		['only-app', 'required'],
		['shared', 'required']
	]
);
const publish = read(PUBLISH_REL);
if (
	!matching`node {tools.build}/release/build-sbom\.cjs --version "\$VERSION" --out "release-assets/\$SBOM_ASSET"`.test(
		publish
	)
)
	failures.push(`${PUBLISH_REL}: the release must write its SBOM into release-assets`);
const sbomStep = publish.indexOf('- name: Write the release SBOM');
const preflightStep = publish.indexOf(
	'- name: Refuse to publish an incomplete or already-taken release'
);
if (sbomStep === -1 || preflightStep === -1 || sbomStep > preflightStep)
	failures.push(
		`${PUBLISH_REL}: the SBOM step must run before the preflight, before any side effect`
	);
if (!publish.includes(`SBOM_ASSET: ${SBOM_ASSET}`))
	failures.push(`${PUBLISH_REL}: the SBOM step must name ${SBOM_ASSET}`);

if (failures.length > 0) {
	for (const failure of failures) console.error(`FAIL ${failure}`);
	process.exit(1);
}
console.log(
	`supply chain: ok (${expected.length} Dependabot lockfile entries, Scorecard on main, SBOM of ${document.components.length} components)`
);
