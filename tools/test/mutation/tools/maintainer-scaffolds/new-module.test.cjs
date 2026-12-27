// tools/test/mutation/tools/maintainer-scaffolds/new-module.test.cjs

/**
 * ==============================================================================
 * MODULE: Module Scaffold Mutation Suite
 * DESCRIPTION:
 * The files planned for a package, a catalog and an app, the targets and
 * descriptions refused, and that nothing is written over an existing folder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('../../../../lib/repo-paths.cjs');
const modules = require('../../../../lib/modules/modules.cjs');
const readme = require('../../../../lib/modules/module-readme.cjs');
const scaffold = require('../../../../maintainer/new-module.cjs');
const { fakeProcess, load } = require('../lib/load.cjs');

const PACKAGES = repoPaths.rel('packages');
const DESCRIPTION = 'A planted feature.';
const json = (value) => `${JSON.stringify(value, null, '\t')}\n`;

/**
 * A temporary folder removed with the test.
 * @param {import('node:test').TestContext} t
 * @returns {string}
 */
function folder(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-module-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	return root;
}

test('a target is a group and a name, an app, or a nested catalog', () => {
	assert.deepEqual(scaffold.resolveTarget('features/zz-a1-b'), {
		dir: `${PACKAGES}/features/zz-a1-b`,
		name: 'zz-a1-b',
		kind: 'package'
	});
	assert.deepEqual(scaffold.resolveTarget('app/zz'), {
		dir: `${modules.APPS_DIR}/zz`,
		name: 'zz',
		kind: 'app'
	});
	assert.deepEqual(scaffold.resolveTarget('features/zz/catalog'), {
		dir: `${PACKAGES}/features/zz/catalog`,
		name: 'zz-catalog',
		kind: 'catalog'
	});
});

test('another shape, an unknown group or a name that is not kebab-case is refused', () => {
	const groups = modules.PACKAGE_GROUPS.join('|');
	for (const target of ['', undefined, 'features', 'features/a/b', 'features/a/catalog/x', 'app'])
		assert.throws(() => scaffold.resolveTarget(target), {
			message: `target « ${target} »: write <${groups}>/<name>, app/<name> or <group>/<module>/catalog`
		});
	assert.throws(() => scaffold.resolveTarget('misc/zz'), {
		message: 'target « misc/zz »: unknown group « misc »'
	});
	for (const name of ['Zz', '1z', 'z_z', 'z-', '-z', 'z--z', 'z.z', ''])
		assert.throws(() => scaffold.resolveTarget(`features/${name}`), {
			message: `target « features/${name} »: a module name is kebab-case`
		});
});

test('a description under ten characters is refused', () => {
	for (const description of [undefined, 42, '', '123456789', '  123456789   '])
		assert.throws(() => scaffold.plan('features/zz', description), {
			message: 'give the module a description of one sentence (10 characters or more)'
		});
	assert.equal(scaffold.plan('features/zz', '1234567890').name, 'zz');
});

const manifest = (name, kind, entry) =>
	json({
		schema: 1,
		name,
		kind,
		description: DESCRIPTION,
		entry,
		test: `npm test --workspace @ergopti/${name}`,
		platforms: Object.fromEntries(modules.DECLARED_PLATFORMS.map((p) => [p, true]))
	});
const npmPackage = (name, main) =>
	json({
		name: `@ergopti/${name}`,
		version: '0.0.0',
		private: true,
		description: DESCRIPTION,
		license: 'MIT',
		type: 'commonjs',
		main,
		scripts: { test: 'node --test --test-reporter=spec' }
	});
const changelog = (dir, name) =>
	`<!-- ${dir}/CHANGELOG.md -->\n\n# @ergopti/${name}\n\n## Unreleased\n\n- Created.\n`;
const readmeOf = (dir, name, entry) =>
	readme.renderReadme(`${dir}/README.md`, {
		package: `@ergopti/${name}`,
		description: DESCRIPTION,
		entry,
		test: `npm test --workspace @ergopti/${name}`
	});

test('a package is planned with its entry and its three test folders', () => {
	const planned = scaffold.plan('features/zz', `  ${DESCRIPTION}  `);
	const dir = `${PACKAGES}/features/zz`;
	const entry = modules.DEFAULT_ENTRY;
	assert.deepEqual(planned, {
		dir,
		name: 'zz',
		files: {
			[`${dir}/${modules.MODULE_FILE}`]: manifest('zz', 'package', entry),
			[`${dir}/package.json`]: npmPackage('zz', entry),
			[`${dir}/README.md`]: readmeOf(dir, 'zz', entry),
			[`${dir}/CHANGELOG.md`]: changelog(dir, 'zz'),
			[`${dir}/${entry}`]: `// ${dir}/${entry}

/**
 * ==============================================================================
 * MODULE: @ergopti/zz
 * DESCRIPTION:
 * The public entry of @ergopti/zz: ${DESCRIPTION}
 * ==============================================================================
 */

'use strict';

module.exports = Object.freeze({});
`,
			[`${dir}/tests/common/unit/.gitkeep`]: '',
			[`${dir}/tests/common/integration/.gitkeep`]: '',
			[`${dir}/tests/common/e2e/.gitkeep`]: ''
		}
	});
});

test('a catalog is planned with an empty JSON entry and no test folder', () => {
	const planned = scaffold.plan('features/zz/catalog', DESCRIPTION);
	const dir = `${PACKAGES}/features/zz/catalog`;
	assert.deepEqual(planned.files, {
		[`${dir}/${modules.MODULE_FILE}`]: manifest('zz-catalog', 'catalog', 'common/index.json'),
		[`${dir}/package.json`]: npmPackage('zz-catalog', 'common/index.json'),
		[`${dir}/README.md`]: readmeOf(dir, 'zz-catalog', 'common/index.json'),
		[`${dir}/CHANGELOG.md`]: changelog(dir, 'zz-catalog'),
		[`${dir}/common/index.json`]: '{}\n'
	});
});

test('a module is written with its folders, and never over an existing one', (t) => {
	const root = folder(t);
	const planned = { dir: 'm/zz', name: 'zz', files: { 'm/zz/a/b.txt': 'é', 'm/zz/c': '' } };
	scaffold.write(root, planned);
	assert.equal(fs.readFileSync(path.join(root, 'm/zz/a/b.txt'), 'utf8'), 'é');
	assert.equal(fs.readFileSync(path.join(root, 'm/zz/c'), 'utf8'), '');
	const again = { ...planned, files: { 'm/zz/c': 'new', 'm/zz/d': 'new' } };
	assert.throws(() => scaffold.write(root, again), { message: 'm/zz already exists' });
	assert.equal(fs.readFileSync(path.join(root, 'm/zz/c'), 'utf8'), '');
	assert.equal(fs.existsSync(path.join(root, 'm/zz/d')), false);
});

/**
 * Runs the command on a temporary repository.
 * @param {string} root
 * @param {string[]} argv
 * @param {boolean} [isMain]
 * @returns {object} What was loaded.
 */
function command(root, argv, isMain = true) {
	return load('maintainer/new-module.cjs', {
		isMain,
		process: fakeProcess({ argv: ['node', 'new-module', ...argv] }),
		stubs: { '../lib/repo-paths.cjs': { ...repoPaths, REPO_ROOT: root } }
	});
}

test('the command joins the words of the description and lists the files', (t) => {
	const root = folder(t);
	const { logs, errors } = command(root, ['features/zz', 'A', 'planted', 'feature.']);
	const planned = scaffold.plan('features/zz', DESCRIPTION);
	for (const [rel, text] of Object.entries(planned.files))
		assert.equal(fs.readFileSync(path.join(root, rel), 'utf8'), text, rel);
	assert.deepEqual(logs, [
		[`created ${planned.dir} (@ergopti/zz):`],
		...Object.keys(planned.files).map((rel) => [`  ${rel}`]),
		[
			'Fill in the README sections and the platforms of module.json, then run npm install (it records the new workspace in package-lock.json) and npm run gen.'
		]
	]);
	assert.deepEqual(errors, []);
});

test('a refused command prints why, exits 1 and writes nothing', (t) => {
	const root = folder(t);
	const written = [];
	assert.throws(() => command(root, ['misc/zz', DESCRIPTION]), { message: 'exit 1' });
	const proc = fakeProcess({ argv: ['node', 'new-module', 'features/zz', 'short'] });
	proc.exit = (code) => written.push(code);
	const { errors } = load('maintainer/new-module.cjs', {
		isMain: true,
		process: proc,
		stubs: { '../lib/repo-paths.cjs': { ...repoPaths, REPO_ROOT: root } }
	});
	assert.deepEqual(written, [1]);
	assert.deepEqual(errors, [
		['new:module: give the module a description of one sentence (10 characters or more)']
	]);
	assert.deepEqual(fs.readdirSync(root), []);
});

test('loading the scaffold as a library runs nothing', (t) => {
	const root = folder(t);
	const { logs, errors } = command(root, ['features/zz', DESCRIPTION], false);
	assert.deepEqual([logs, errors, fs.readdirSync(root)], [[], [], []]);
});
