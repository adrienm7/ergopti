// tools/test/test-module-structure.cjs

/**
 * ==============================================================================
 * MODULE: Module Structure Gate
 * DESCRIPTION:
 * Holds the repository to the universal module template (restructure plan
 * section 9.9) through the module-structure library: an unknown folder at a
 * module root, a file loose in src/ or tests/, a test folder outside unit/,
 * integration/ and e2e/, or a folder named core is refused; so is an unknown
 * folder at the repository root or in packages/, and an app folder without a
 * module.json. The folders that predate the template pass through the legacy
 * list of manifest/paths.json, which only shrinks. The root npm workspaces
 * declare apps and packages and leave out the independent projects. The
 * self-tests plant each violation, then the real tree must pass.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules/modules.cjs');
const structure = require('../lib/modules/module-structure.cjs');
const { mountFiles } = require('../build/mounts/build-module-mounts.cjs');

const PACKAGES = repoPaths.rel('packages');
// The template's code folder; spelled once, as it is also a former root name.
const SRC = 'src';
// A module's own docs folder; spelled once, as the repository root has one too.
const MODULE_DOCS = 'docs';
const TOOLS = repoPaths.rel('tools');
const BASE = [
	repoPaths.MANIFEST_REL,
	`${TOOLS}/x.cjs`,
	`${repoPaths.rel('docs')}/a.md`,
	`${PACKAGES}/README.md`
];
const FEATURE = `${PACKAGES}/features/zz`;
const resolve = (id) =>
	({
		packages: PACKAGES,
		legacy_zz: 'zz-legacy/inner',
		legacy_pkg: `${PACKAGES}/zz-old`,
		legacy_app: 'apps/zz-app'
	})[id] ?? repoPaths.rel(id);

/**
 * Runs the check on a planted tree.
 * @param {string[]} files Planted files, added to a minimal valid root.
 * @param {{dir: string, kind: string}[]} [planted] Planted modules.
 * @param {string[]} [legacy] Planted legacy ids.
 * @param {string[]} [independent] Planted independent projects.
 * @returns {string[]} The refusals.
 */
function check(
	files,
	planted = [{ dir: FEATURE, kind: 'package' }],
	legacy = [],
	independent = []
) {
	return structure.checkStructure({
		files: [...BASE, ...files],
		modules: planted,
		legacy,
		resolve,
		independent
	});
}

/**
 * Asserts that a planted tree is refused with a matching message.
 * @param {string[]} files Planted files.
 * @param {RegExp} message The expected refusal.
 * @param {Parameters<typeof check>[1]} [planted] Planted modules.
 * @param {string[]} [legacy] Planted legacy ids.
 * @returns {void}
 */
function refuses(files, message, planted, legacy) {
	const problems = check(files, planted, legacy);
	assert.ok(
		problems.some((p) => message.test(p)),
		`expected ${message}, got:\n${problems.join('\n')}`
	);
}

// A complete module following the template passes.
const complete = [
	'module.json',
	'package.json',
	'README.md',
	'CHANGELOG.md',
	'catalog/common/symbols.toml',
	'catalog/languages/french/rules.toml',
	'catalog/platforms/macos/keys.toml',
	'catalog/defaults.toml',
	'schema/rules.schema.json',
	'locales/fr.json',
	`${SRC}/common/index.js`,
	`${SRC}/windows/locales/fr.json`,
	`${SRC}/web/index.js`,
	'tests/common/unit/rules.cases.json',
	'tests/macos/integration/run.lua',
	'tests/linux/e2e/run.sh',
	'_generated/table.json',
	`${MODULE_DOCS}/review.md`,
	`${MODULE_DOCS}/screenshots/01-page.png`
].map((f) => `${FEATURE}/${f}`);
assert.deepEqual(check(complete), []);

// A nested catalog package is a module of its own with the catalog shape.
assert.deepEqual(
	check(
		[
			...complete,
			`${FEATURE}/catalog/module.json`,
			`${FEATURE}/catalog/package.json`,
			`${FEATURE}/catalog/README.md`
		],
		[
			{ dir: FEATURE, kind: 'package' },
			{ dir: `${FEATURE}/catalog`, kind: 'catalog' }
		]
	),
	[]
);

// So is the package a feature publishes for the browser, with the package shape.
const WEB_PACKAGE = [`${FEATURE}/web/module.json`, `${FEATURE}/web/src/web/index.ts`];
const NESTED = [
	{ dir: FEATURE, kind: 'package' },
	{ dir: `${FEATURE}/web`, kind: 'package' }
];
assert.deepEqual(check([...complete, ...WEB_PACKAGE], NESTED), []);
refuses([...WEB_PACKAGE, `${FEATURE}/web/lib/index.ts`], /zz\/web\/lib\/: unknown folder/, NESTED);
refuses([`${FEATURE}/web/index.ts`], /zz\/web\/: unknown folder/);

// The module around it is still checked, its own files alone.
refuses([`${FEATURE}/notes.txt`, `${FEATURE}/catalog/module.json`], /zz\/notes.txt: unknown file/, [
	{ dir: FEATURE, kind: 'package' },
	{ dir: `${FEATURE}/catalog`, kind: 'catalog' }
]);

// A module root may hold its tool configuration, and an independent project
// its own lockfile; any other file stays refused.
assert.deepEqual(
	check(['tsconfig.json', 'vitest.config.ts', 'stryker.config.mjs'].map((f) => `${FEATURE}/${f}`)),
	[]
);
// What the site shows of a module may have its translation beside it.
assert.deepEqual(check(['competitors.fr.json', 'README.fr.md'].map((f) => `${FEATURE}/${f}`)), []);
refuses([`${FEATURE}/CHANGELOG.fr.md`], /zz\/CHANGELOG.fr.md: unknown file/);
assert.deepEqual(check([`${FEATURE}/package-lock.json`], undefined, [], [FEATURE]), []);
refuses([`${FEATURE}/package-lock.json`], /zz\/package-lock.json: unknown file/);
refuses([`${FEATURE}/tsconfig.base.json`], /zz\/tsconfig.base.json: unknown file/);
refuses([`${FEATURE}/config.ts`], /zz\/config.ts: unknown file/);

// Template violations inside a module.
refuses([`${FEATURE}/data/x.toml`], /zz\/data\/: unknown folder/);
refuses([`${FEATURE}/notes.txt`], /zz\/notes.txt: unknown file/);
refuses([`${FEATURE}/src/index.js`], /zz\/src\/index.js: unknown file/);
refuses([`${FEATURE}/src/watch/x.js`], /zz\/src\/watch\/: unknown folder/);
assert.deepEqual(check([`${FEATURE}/src/android/x.java`]), []);
assert.deepEqual(check([`${FEATURE}/src/ios/x.swift`, `${FEATURE}/Package.swift`]), []);
refuses([`${FEATURE}/tests/node/unit/x.js`], /zz\/tests\/node\/: unknown folder/);
refuses([`${FEATURE}/tests/cases/x.json`], /zz\/tests\/cases\/: unknown folder/);
refuses(
	[`${FEATURE}/tests/common/fixtures/x.json`],
	/zz\/tests\/common\/fixtures\/: unknown folder/
);
refuses([`${FEATURE}/tests/macos/x.lua`], /zz\/tests\/macos\/x.lua: unknown file/);
refuses([`${FEATURE}/tests/web/repo.cjs`], /zz\/tests\/web\/repo.cjs: unknown file/);
refuses([`${FEATURE}/catalog/french/x.toml`], /zz\/catalog\/french\/: unknown folder/);
refuses(
	[`${FEATURE}/catalog/platforms/watch/x.toml`],
	/catalog\/platforms\/watch\/: unknown folder/
);
refuses(
	[`${FEATURE}/src/macos/core/x.lua`],
	/zz\/src\/macos\/core\/: a shared folder is named common/
);
// The application that holds the drivers keeps its core folders; another application does not.
const app = (dir) => [[`${dir}/src/macos/core/x.lua`], [{ dir, kind: 'app' }]];
assert.equal(repoPaths.rel('ergoptia.shared'), `${structure.CORE_HOLDER}/src/common`);
assert.deepEqual(check(...app(structure.CORE_HOLDER)), []);
const [labCore, labModule] = app(repoPaths.rel('lab'));
refuses(labCore, /src\/macos\/core\/: a shared folder is named common/, labModule);

// Repository layout and the legacy list.
refuses(['scratch/x.txt'], /scratch\/: unknown folder at the repository root/);
refuses([`${PACKAGES}/misc/x.js`], /misc\/: unknown folder; a package lives in/);
refuses(['apps/zz-app/README.md'], /apps\/zz-app\/: every app folder is a module/);
refuses(
	[`${PACKAGES}/features/zz-loose/README.md`],
	/features\/zz-loose\/: every folder of a package group is a module/
);
// An app moved under apps/ before its inner split passes while it is legacy,
// keeps its pre-template folders, and must leave the list once it is a module.
assert.deepEqual(check(['apps/zz-app/windows/x.ahk'], undefined, ['legacy_app']), []);
refuses([], /legacy « legacy_app » \(apps\/zz-app\) no longer exists/, undefined, ['legacy_app']);
refuses(
	['apps/zz-app/module.json', 'apps/zz-app/src/common/x.js'],
	/legacy « legacy_app » \(apps\/zz-app\) is a module with a module.json now/,
	[{ dir: 'apps/zz-app', kind: 'app' }],
	['legacy_app']
);
assert.deepEqual(
	check(['zz-legacy/inner/a.txt', `${PACKAGES}/zz-old/a.txt`], undefined, [
		'legacy_pkg',
		'legacy_zz'
	]),
	[]
);
refuses([], /legacy « legacy_zz » \(zz-legacy\/inner\) no longer exists/, undefined, ['legacy_zz']);
refuses([`${TOOLS}/a.txt`], /legacy « tools » \(tools\) is already in the module tree/, undefined, [
	'tools'
]);
refuses(
	['zz-legacy/inner/a.txt', `${PACKAGES}/zz-old/a.txt`],
	/legacy list of the paths manifest is not sorted/,
	undefined,
	['legacy_zz', 'legacy_pkg']
);

// The root npm workspaces declare every app and package (restructure plan
// section 9.4) and leave out the independent projects, which keep their own lockfile.
{
	const { workspaces } = JSON.parse(
		require('node:fs').readFileSync(
			require('node:path').join(repoPaths.REPO_ROOT, 'package.json'),
			'utf8'
		)
	);
	assert.ok(Array.isArray(workspaces), 'package.json declares no workspaces');
	for (const pattern of [`${modules.APPS_DIR}/*`, `${PACKAGES}/**`])
		assert.ok(workspaces.includes(pattern), `the root workspaces lack ${pattern}`);
	for (const project of repoPaths.manifest.independent_projects.filter(
		(p) => p.startsWith(`${PACKAGES}/`) || p.startsWith(`${modules.APPS_DIR}/`)
	))
		for (const pattern of [`!${project}`, `!${project}/**`])
			assert.ok(workspaces.includes(pattern), `the root workspaces must leave out ${project}`);
}

// A root folder holding only remote-contract mirrors is allowed; one more file is not.
const mirrorTree = (extra) =>
	structure.checkStructure({
		files: [...BASE, 'old/area/registry/index.json', ...extra],
		modules: [{ dir: FEATURE, kind: 'package' }],
		legacy: [],
		resolve,
		mirrors: ['old/area/registry']
	});
assert.deepEqual(mirrorTree([]), [], 'a folder of mirrors alone must be allowed');
assert.match(
	mirrorTree(['old/stray.js']).join('\n'),
	/old\/: holds old\/stray\.js outside its remote-contract mirrors/
);
assert.match(
	structure
		.checkStructure({
			files: [...BASE, 'old/area/registry/index.json'],
			modules: [{ dir: FEATURE, kind: 'package' }],
			legacy: [],
			resolve
		})
		.join('\n'),
	/old\/: unknown folder at the repository root/,
	'without its contract the same folder is refused'
);

// The real tree conforms. A copy the mounts write into the application counts for its package
// only: a folder of copies alone needs no place in the template, and one written file there does.
const planted = structure.copyTest(
	[{ mount: `${structure.CORE_HOLDER}/a/copy.js` }, { mount: 'b.js' }],
	[`${structure.CORE_HOLDER}/mirror`, 'other/mirror']
);
assert.deepEqual(
	['a/copy.js', 'mirror/x.sh', 'a/mine.js', 'mirrored.sh'].map((at) =>
		planted(`${structure.CORE_HOLDER}/${at}`)
	),
	[true, true, false, false]
);
assert.ok(
	!planted('b.js') && !planted('other/mirror/x.sh'),
	'outside the application, a file counts'
);
const isCopy = structure.copyTest(mountFiles());
const files = modules.repositoryFiles(repoPaths.REPO_ROOT).filter((file) => !isCopy(file));
const registry = modules.loadModules(repoPaths.REPO_ROOT, files);
const problems = structure.checkStructure({
	files,
	modules: registry,
	legacy: structure.legacyIds(),
	resolve: repoPaths.rel,
	independent: repoPaths.manifest.independent_projects,
	mirrors: structure.mirrorPaths()
});
assert.deepEqual(problems, [], `the tree breaks the module template:\n  ${problems.join('\n  ')}`);
console.log(
	`module structure: ok (${registry.length} modules, ${structure.legacyIds().length} legacy roots left)`
);
