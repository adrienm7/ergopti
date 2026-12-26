// tools/test/test-module-manifests.cjs

/**
 * ==============================================================================
 * MODULE: Module Manifest Gate
 * DESCRIPTION:
 * Every module.json of the repository follows manifest/module.schema.json and
 * its location rules (the modules library), so the registry derived from
 * them is sound. The self-tests plant valid and broken manifests to prove
 * each refusal can fire:
 * 1. a valid app, package and catalog load, sorted by name, with their
 *    group, parent and @ergopti/<name> package name;
 * 2. a schema violation (missing key, unknown key, bad name, parity gap
 *    without a reason) is refused;
 * 3. a wrong location, kind or name, a duplicate name, a missing entry,
 *    README or package.json, or a package.json with another name is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules/modules.cjs');

const schema = JSON.parse(
	fs.readFileSync(path.join(repoPaths.REPO_ROOT, modules.SCHEMA_REL), 'utf8')
);
const PACKAGES = repoPaths.rel('packages');

/**
 * Builds a valid manifest, overridable per test.
 * @param {string} name The module name.
 * @param {string} kind Its kind.
 * @param {object} [extra] Keys to override.
 * @returns {object} The manifest.
 */
function manifest(name, kind, extra = {}) {
	return {
		schema: 1,
		name,
		kind,
		description: 'A planted module for the self-test.',
		entry: kind === 'catalog' ? 'common/index.json' : modules.DEFAULT_ENTRY,
		test: 'node --test',
		platforms: { windows: true, macos: true, linux: true, web: 'No browser consumer exists yet.' },
		...extra
	};
}

/**
 * Builds the loader inputs for planted modules.
 * @param {{dir: string, manifest: object | string, files?: string[], pkg?: object | null}[]} planted
 * @returns {Parameters<typeof modules.validateModules>} The arguments of validateModules.
 */
function inputs(planted) {
	const files = new Set();
	const packages = new Map();
	for (const p of planted) {
		const entry = typeof p.manifest === 'string' ? null : p.manifest.entry;
		for (const f of p.files || [entry, 'README.md']) if (f) files.add(`${p.dir}/${f}`);
		const pkg = p.pkg === undefined ? { name: `@ergopti/${p.manifest.name}` } : p.pkg;
		if (pkg) packages.set(`${p.dir}/package.json`, JSON.stringify(pkg));
	}
	const sources = planted.map((p) => ({
		dir: p.dir,
		manifest: typeof p.manifest === 'string' ? p.manifest : JSON.stringify(p.manifest),
		files
	}));
	return [sources, { schema, readPackage: (rel) => packages.get(rel) ?? null }];
}

/**
 * Asserts that planted modules are refused with a matching message.
 * @param {Parameters<typeof inputs>[0]} planted The modules.
 * @param {RegExp} message The expected refusal.
 * @returns {void}
 */
function refuses(planted, message) {
	assert.throws(() => modules.validateModules(...inputs(planted)), message);
}

// 1. A valid app, package and catalog load with their derived fields.
const valid = modules.validateModules(
	...inputs([
		{ dir: `${PACKAGES}/features/zz-feature`, manifest: manifest('zz-feature', 'package') },
		{
			dir: `${PACKAGES}/features/zz-feature/catalog`,
			manifest: manifest('zz-feature-catalog', 'catalog')
		},
		{ dir: 'apps/zz-app', manifest: manifest('zz-app', 'app') }
	])
);
assert.deepEqual(
	valid.map((m) => [m.name, m.kind, m.group, m.parent, m.packageName]),
	[
		['zz-app', 'app', null, null, '@ergopti/zz-app'],
		['zz-feature', 'package', 'features', null, '@ergopti/zz-feature'],
		[
			'zz-feature-catalog',
			'catalog',
			'features',
			`${PACKAGES}/features/zz-feature`,
			'@ergopti/zz-feature-catalog'
		]
	]
);

// 2. Schema violations.
const pkgDir = `${PACKAGES}/services/zz-service`;
const { test: _dropped, ...withoutTest } = manifest('zz-service', 'package');
refuses([{ dir: pkgDir, manifest: withoutTest }], /missing « test »/);
refuses(
	[{ dir: pkgDir, manifest: manifest('zz-service', 'package', { owner: 'x' }) }],
	/unknown key « owner »/
);
refuses([{ dir: 'apps/Zz_App', manifest: manifest('Zz_App', 'app') }], /\/name: must match/);
refuses(
	[
		{
			dir: pkgDir,
			manifest: manifest('zz-service', 'package', {
				platforms: { windows: true, macos: true, linux: false, web: true }
			})
		}
	],
	/\/platforms\/linux: matches 0 of the allowed forms/
);
refuses([{ dir: pkgDir, manifest: '{ not json' }], /invalid JSON/);

// 3. Location, naming and companion files.
refuses(
	[{ dir: `${PACKAGES}/misc/zz-service`, manifest: manifest('zz-service', 'package') }],
	/a module lives at/
);
refuses(
	[{ dir: pkgDir, manifest: manifest('zz-service', 'app') }],
	/its folder makes it « package »/
);
refuses([{ dir: pkgDir, manifest: manifest('zz-other', 'package') }], /must be « zz-service »/);
refuses(
	[
		{ dir: `${pkgDir}/catalog`, manifest: manifest('zz-catalog', 'catalog') },
		{ dir: pkgDir, manifest: manifest('zz-service', 'package') }
	],
	/must be « zz-service-catalog »/
);
refuses(
	[
		{ dir: pkgDir, manifest: manifest('zz-service', 'package') },
		{ dir: `${PACKAGES}/features/zz-service`, manifest: manifest('zz-service', 'package') }
	],
	/is also declared by/
);
refuses(
	[{ dir: pkgDir, manifest: manifest('zz-service', 'package'), files: ['README.md'] }],
	/entry « src\/common\/index.js » does not exist/
);
refuses(
	[{ dir: pkgDir, manifest: manifest('zz-service', 'package'), files: [modules.DEFAULT_ENTRY] }],
	/has no README.md/
);
refuses(
	[{ dir: pkgDir, manifest: manifest('zz-service', 'package'), pkg: null }],
	/has no package.json/
);
refuses(
	[{ dir: pkgDir, manifest: manifest('zz-service', 'package'), pkg: { name: 'zz-service' } }],
	/must be « @ergopti\/zz-service »/
);
refuses(
	[
		{
			dir: pkgDir,
			manifest: manifest('zz-service', 'package', {
				where: [{ task: 'Add a rule', path: 'catalog/x' }]
			})
		}
	],
	/where path « catalog\/x » does not exist/
);

// The real tree: every module.json loads.
const registry = modules.loadModules();
console.log(
	`module manifests: ok (${registry.length} module${registry.length === 1 ? '' : 's'}: ${
		registry.map((m) => m.name).join(', ') || 'none yet'
	})`
);
