// tools/test/test-new-module.cjs

/**
 * ==============================================================================
 * MODULE: Module Scaffold Gate
 * DESCRIPTION:
 * `npm run new:module` (new-module.cjs) is the only way a
 * module is born, so what it writes must pass every module gate at once.
 * This gate scaffolds a package, its nested catalog and an app into a
 * temporary folder, then runs on the result the module registry, the
 * structure check and the README check; it also proves the refusals (unknown
 * group, invalid name, short description, existing folder).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules/modules.cjs');
const structure = require('../lib/modules/module-structure.cjs');
const readme = require('../lib/modules/module-readme.cjs');
const scaffold = require('../maintainer/new-module.cjs');

const PACKAGES = repoPaths.rel('packages');

// Refusals before any file is written.
assert.throws(() => scaffold.plan('misc/zz', 'A planted module for the test.'), /unknown group/);
assert.throws(
	() => scaffold.plan('features/Zz_Bad', 'A planted module for the test.'),
	/kebab-case/
);
assert.throws(() => scaffold.plan('features', 'A planted module for the test.'), /write </);
assert.throws(() => scaffold.plan('features/zz', 'short'), /description/);

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-new-module-'));
try {
	fs.mkdirSync(path.join(root, path.dirname(modules.SCHEMA_REL)), { recursive: true });
	fs.copyFileSync(
		path.join(repoPaths.REPO_ROOT, modules.SCHEMA_REL),
		path.join(root, modules.SCHEMA_REL)
	);
	const planned = [
		scaffold.plan('features/zz-feature', 'A planted feature for the scaffold test.'),
		scaffold.plan('features/zz-feature/catalog', 'The planted feature catalog for the test.'),
		scaffold.plan('app/zz-app', 'A planted app for the scaffold test.')
	];
	for (const p of planned) scaffold.write(root, p);
	assert.throws(() => scaffold.write(root, planned[2]), /already exists/);

	const files = Object.values(planned).flatMap((p) => Object.keys(p.files));
	const registry = modules.loadModules(root, [modules.SCHEMA_REL, ...files]);
	assert.deepEqual(
		registry.map((m) => [m.name, m.kind, m.packageName]),
		[
			['zz-app', 'app', '@ergopti/zz-app'],
			['zz-feature', 'package', '@ergopti/zz-feature'],
			['zz-feature-catalog', 'catalog', '@ergopti/zz-feature-catalog']
		]
	);
	assert.deepEqual(
		structure.checkStructure({
			files: [repoPaths.MANIFEST_REL, `${PACKAGES}/README.md`, ...files],
			modules: registry,
			legacy: [],
			resolve: repoPaths.rel
		}),
		[]
	);
	const sections = readme.requiredSections();
	for (const m of registry)
		assert.deepEqual(
			readme.checkReadme(fs.readFileSync(path.join(root, m.dir, 'README.md'), 'utf8'), sections),
			[],
			`${m.dir}/README.md`
		);
	for (const level of structure.TEST_LEVELS)
		assert.ok(files.includes(`${PACKAGES}/features/zz-feature/tests/common/${level}/.gitkeep`));
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('new:module scaffold: ok (package, catalog and app pass every module gate)');
