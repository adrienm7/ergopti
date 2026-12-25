// tools/test/test-package-publication.cjs

/**
 * ==============================================================================
 * MODULE: Package Publication Gate
 * DESCRIPTION:
 * The « Publish packages » workflow releases exactly what
 * the package publication plan lists. This gate proves the plan on
 * planted modules (private skipped, public listed, an unprepared public
 * package refused, PyPI read from pyproject.toml), reads the registry answers
 * (found, not found, anything else refused), runs the plan on the real tree,
 * and checks the workflow publishes through OIDC with no stored token.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadModules } = require('../lib/modules/modules.cjs');
const Plan = require('../ci/publishing/package-publication-plan.cjs');

const WORKFLOW_REL = repoPaths.rel('github.workflows', 'publish-packages.yml');

const PUBLIC_PKG = {
	name: '@ergopti/zz-public',
	version: '1.2.3',
	license: 'MIT',
	files: ['src', 'README.md'],
	repository: { type: 'git', url: Plan.REPOSITORY_URL, directory: 'p/zz-public' },
	publishConfig: { access: 'public', provenance: true, exports: { '.': './index.js' } }
};

/**
 * A file reader over planted files.
 * @param {Record<string, string|object>} files Repository-relative path to content.
 * @returns {(rel: string) => string|null}
 */
function reader(files) {
	return (rel) => {
		if (!(rel in files)) return null;
		const value = files[rel];
		return typeof value === 'string' ? value : JSON.stringify(value);
	};
}

// A private package and an app are never planned; a prepared public one is.
{
	const modules = [
		{ name: 'zz-private', dir: 'p/zz-private', kind: 'package' },
		{ name: 'zz-public', dir: 'p/zz-public', kind: 'package' },
		{ name: 'zz-app', dir: 'a/zz-app', kind: 'app' }
	];
	const plan = Plan.planPublication(
		modules,
		reader({
			'p/zz-private/package.json': { name: '@ergopti/zz-private', version: '0.1.0', private: true },
			'p/zz-public/package.json': PUBLIC_PKG,
			'a/zz-app/package.json': { name: '@ergopti/zz-app', version: '1.0.0' }
		})
	);
	assert.deepEqual(plan, {
		npm: [{ name: '@ergopti/zz-public', dir: 'p/zz-public', version: '1.2.3' }],
		pypi: []
	});
}

// A public package without provenance, license, README or SemVer is refused, every problem named.
{
	const modules = [{ name: 'zz-bare', dir: 'p/zz-bare', kind: 'package' }];
	assert.throws(
		() =>
			Plan.planPublication(
				modules,
				reader({ 'p/zz-bare/package.json': { name: '@ergopti/zz-bare', version: '1.0' } })
			),
		(error) =>
			/version « 1\.0 » is not SemVer/.test(error.message) &&
			/publishConfig/.test(error.message) &&
			/license/.test(error.message) &&
			/README\.md/.test(error.message) &&
			/publishConfig\.exports/.test(error.message) &&
			/repository \{ url/.test(error.message)
	);
}

// npm refuses a provenance whose repository differs, so another URL or folder
// stops the plan, for a prepared package that is still private too.
{
	const modules = [{ name: 'zz-public', dir: 'p/zz-public', kind: 'package' }];
	const plan = (changes) =>
		Plan.planPublication(
			modules,
			reader({ 'p/zz-public/package.json': { ...PUBLIC_PKG, ...changes } })
		);
	const { repository } = PUBLIC_PKG;
	assert.match(repository.url, /^git\+https:\/\/github\.com\/[\w-]+\/[\w-]+\.git$/);
	assert.deepEqual(plan({ private: true }).npm, [], 'a prepared private package is not published');
	for (const wrong of [
		{ repository: { ...repository, url: `${repository.url}x` } },
		{ repository: { ...repository, directory: 'p/elsewhere' } },
		{ repository: undefined }
	]) {
		assert.throws(() => plan(wrong), /repository \{ url/);
		assert.throws(() => plan({ ...wrong, private: true }), /repository \{ url/);
	}
}

// PyPI: a [project] table publishes, the private classifier withholds it, a missing version is refused.
{
	const modules = [
		{ name: 'zz-py', dir: 'p/zz-py', kind: 'package' },
		{ name: 'zz-held', dir: 'p/zz-held', kind: 'package' }
	];
	const files = {
		'p/zz-py/package.json': { name: '@ergopti/zz-py', version: '0.1.0', private: true },
		'p/zz-py/pyproject.toml':
			'[project]\nname = "ergopti-zz"\nversion = "2.0.0"\nclassifiers = [\n\t"License :: OSI Approved :: MIT License",\n]\n\n[build-system]\nrequires = ["hatchling"]\n',
		'p/zz-held/package.json': { name: '@ergopti/zz-held', version: '0.1.0', private: true },
		'p/zz-held/pyproject.toml': `[project]\nname = "ergopti-held"\nversion = "0.1.0"\nclassifiers = ["${Plan.PRIVATE_CLASSIFIER}"]\n`
	};
	assert.deepEqual(Plan.planPublication(modules, reader(files)).pypi, [
		{ name: 'ergopti-zz', dir: 'p/zz-py', version: '2.0.0' }
	]);
	files['p/zz-py/pyproject.toml'] = '[project]\nname = "ergopti-zz"\n';
	assert.throws(
		() => Plan.planPublication(modules, reader(files)),
		/version « null » is not SemVer/
	);
	assert.equal(
		Plan.readPyProject('[tool.x]\nname = "a"\n'),
		null,
		'no [project] table, nothing to publish'
	);
}

// The registry answer: 200 is released, 404 is new, anything else stops the plan.
(async () => {
	const realFetch = globalThis.fetch;
	try {
		for (const [status, expected] of [
			[200, true],
			[404, false]
		]) {
			globalThis.fetch = async () => ({ status });
			assert.equal(await Plan.registryHolds('https://registry.invalid/x/1.0.0'), expected);
		}
		globalThis.fetch = async () => ({ status: 503 });
		await assert.rejects(Plan.registryHolds('https://registry.invalid/x/1.0.0'), /answered 503/);

		// npm knows « old » and « done »; nobody has created « new » yet.
		const held = [/%2Fold$/, /%2Fdone$/, /%2Fdone\/1\.0\.0$/];
		globalThis.fetch = async (url) => ({ status: held.some((one) => one.test(url)) ? 200 : 404 });
		const entry = (name) => ({ name: `@ergopti/${name}`, dir: `p/${name}`, version: '1.0.0' });
		const python = { name: 'fresh', dir: 'p/fresh', version: '1.0.0' };
		assert.deepEqual(
			await Plan.unpublished({
				npm: [entry('old'), entry('done'), entry('new')],
				pypi: [python]
			}),
			{ npm: [entry('old')], pypi: [python], byHand: ['@ergopti/new'] },
			'only the package npm already knows is sent; the first version waits for a person'
		);
		globalThis.fetch = async (url) => ({ status: url.endsWith('/1.0.0') ? 404 : 503 });
		await assert.rejects(
			Plan.unpublished({ npm: [entry('old')], pypi: [] }),
			/answered 503/,
			'a registry that fails is no unknown package'
		);
	} finally {
		globalThis.fetch = realFetch;
	}

	// The real tree plans without a problem.
	const root = repoPaths.REPO_ROOT;
	Plan.planPublication(loadModules(root), (rel) => {
		const file = path.join(root, rel);
		return fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null;
	});

	// The workflow publishes the plan through OIDC: no secret, id-token only where an upload runs.
	const workflow = fs.readFileSync(path.join(root, WORKFLOW_REL), 'utf8');
	assert.doesNotMatch(workflow, /secrets\./, 'trusted publishing stores no token');
	assert.doesNotMatch(workflow, /NODE_AUTH_TOKEN|NPM_TOKEN|PYPI_TOKEN|password:/);
	assert.match(
		workflow,
		/^permissions:\n {2}contents: read\n/m,
		'the workflow default is read-only'
	);
	assert.match(workflow, /npm run -s ci:package-publication-plan -- --unpublished --github-output/);
	const jobs = workflow.split(/^ {2}(?=[a-z]+:\n)/m).slice(1);
	const idToken = jobs.filter((job) => /id-token: write/.test(job)).map((job) => job.split(':')[0]);
	assert.deepEqual(idToken, ['npm', 'pypi'], 'only the two upload jobs may mint an OIDC token');
	assert.match(workflow, /node tools\/ci\/publishing\/pack-package\.cjs "\$PACKAGE_DIR" /);
	assert.match(workflow, /npm publish "\$TARBALL" --provenance --access public/);
	assert.match(workflow, /uses: pypa\/gh-action-pypi-publish@release\/v1/);
	// Both packers add the LICENSE, which test-package-tarballs.cjs and test-package-python.cjs check.
	assert.match(
		workflow,
		/pack-python\.cjs "\$PACKAGE_DIR" "\$RUNNER_TEMP\/python"[\s\S]*build "\$RUNNER_TEMP\/python"/,
		'PyPI receives the tree the Python gate runs'
	);
	assert.match(workflow, /environment: pypi/);

	process.stdout.write(
		'\u001b[32m[OK] package publication: the plan lists public packages only, refuses an unprepared one, reads PyPI from pyproject.toml and publishes through OIDC.\u001b[0m\n'
	);
})().catch((error) => {
	process.stderr.write(`${error.stack}\n`);
	process.exit(1);
});
