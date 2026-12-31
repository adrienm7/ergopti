// tools/lib/modules/module-structure.cjs

/**
 * ==============================================================================
 * MODULE: Module Structure Rules
 * DESCRIPTION:
 * The universal module template (restructure plan section 9.9) as data, and
 * the pure check that holds the repository to it:
 * 1. inside every folder that has a module.json, only the template's folders
 *    and files exist, src/ and tests/ hold only the platform folders, each
 *    tests/<platform>/ only unit/, integration/ and e2e/, and no folder is
 *    named core (the shared folder is always common), except in the application
 *    that holds the drivers (section 9.13); beside the template's
 *    files, a module root may hold its tool configuration (tsconfig.json and
 *    <tool>.config.<js|cjs|mjs|ts>, the mutation config of section 9.9
 *    included), and an independent project its own package-lock.json;
 * 2. the repository root holds only apps/, packages/, manifest/, tools/,
 *    docs/ and the tool folders, packages/ only the four groups, and every
 *    folder of a group or under apps/ is a module;
 * 3. the folders that predate the template are allowed by the legacy list of
 *    manifest/paths.json, which only shrinks: an entry whose folder has moved
 *    into the new tree, or no longer exists, must leave the list; an entry
 *    naming a folder of apps/ is an app that has moved there before its inner
 *    split into the template, allowed without a module.json until it has one;
 * 4. a root folder that holds nothing but the generated mirrors of remote
 *    contracts (their frozen paths) is allowed until the contract ends.
 * The scaffold (new-module.cjs, npm run new:module) creates exactly this shape.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../repo-paths.cjs');
const { APPS_DIR, PACKAGE_GROUPS, PLATFORMS, MODULE_FILE } = require('./modules.cjs');

/**
 * The folders a module root may hold. docs/ keeps a module's own research and
 * screenshots beside it (maintainer, 2026-12-20: docs and tests live next to
 * their module).
 */
const ROOT_DIRS = Object.freeze([
	'_generated',
	'catalog',
	'docs',
	'locales',
	'schema',
	'src',
	'tests'
]);

/** The files a module root may hold. */
const ROOT_FILES = Object.freeze([
	// The module's Rust crate, as cargo reads it from its root alone.
	'Cargo.lock',
	'Cargo.toml',
	'CHANGELOG.md',
	// The module's Swift targets, which the Swift tools read from its root alone.
	'Package.swift',
	'README.md',
	'competitors.json',
	MODULE_FILE,
	'package.json',
	// The module's Python part, as pip installs it (pack-python.cjs).
	'pyproject.toml',
	// What the module does for the people who use the app (user-features.cjs).
	'user-features.json'
]);

/** What the site shows of the module in another language, beside its English file. */
const TRANSLATED_FILE = /^(competitors\.[a-z]{2}\.json|README\.[a-z]{2}\.md)$/;

/** Tool configuration a module root may hold beside the template's files. */
const TOOL_CONFIG_FILE = /^(tsconfig\.json|[a-z]+\.config\.(js|cjs|mjs|ts))$/;

/** The lockfile only an independent project (manifest/paths.json) keeps at its root. */
const OWN_LOCKFILE = 'package-lock.json';

/** The folders of a catalog/ folder. */
const CATALOG_DIRS = Object.freeze(['common', 'languages', 'platforms']);

/** The files a catalog/ folder may hold beside its folders. */
const CATALOG_FILES = Object.freeze(['defaults.toml']);

/** The folders src/ and tests/ hold: what all platforms share, then each platform. */
const SIDE_DIRS = Object.freeze(['common', ...PLATFORMS]);

/**
 * What src/ may hold beside the sides: the entry a package installed from npm offers to Node,
 * which reads the package's own files, or the build scripts of an independent project. Both
 * run under Node, so they belong neither to the pure common code nor to a page or a driver.
 */
const NODE_ENTRY = 'node';

/** The test levels of each tests/<platform>/ folder. */
const TEST_LEVELS = Object.freeze(['unit', 'integration', 'e2e']);

/** The name the shared folder must never take (maintainer correction, 2026-12-18). */
const FORBIDDEN_SHARED_NAME = 'core';

/**
 * The one module that has a folder of that name: the application's logger, files, processes
 * and start, which section 9.13 keeps in it. It is not the shared folder, which stays common.
 */
const CORE_HOLDER = repoPaths.rel('ergoptia.shared').split('/').slice(0, -2).join('/');

/** The folders the repository root holds once the restructure is done, besides the path roots. */
const ROOT_FOLDERS = Object.freeze([APPS_DIR, 'manifest']);

/** The path ids of manifest/paths.json whose folders are allowed at the repository root. */
const ROOT_PATH_IDS = Object.freeze(['agents', 'docs', 'github', 'packages', 'tools']);

/** Tool configuration folders the repository root keeps (changesets, hooks, editors, agents, signing). */
const TOOL_FOLDERS = Object.freeze([
	'.changeset',
	'.claude',
	'.husky',
	'.signpath',
	'.vscode',
	'.zed'
]);

/**
 * Lists the direct children of a folder in a file list.
 * @param {string[]} files Repository-relative POSIX files.
 * @param {string} dir The folder, '' for the root.
 * @returns {{dirs: Set<string>, files: Set<string>}} Child folder and file names.
 */
function childrenOf(files, dir) {
	const prefix = dir ? `${dir}/` : '';
	const dirs = new Set();
	const leaves = new Set();
	for (const f of files) {
		if (!f.startsWith(prefix)) continue;
		const rest = f.slice(prefix.length);
		const slash = rest.indexOf('/');
		if (slash === -1) leaves.add(rest);
		else dirs.add(rest.slice(0, slash));
	}
	return { dirs, files: leaves };
}

/**
 * Checks one folder's children against allowed folder and file names.
 * @param {string[]} files The file list.
 * @param {string} dir The folder.
 * @param {readonly string[] | null} dirs Allowed folders, null for any.
 * @param {readonly string[]} names Allowed files.
 * @param {string[]} problems Collected refusals.
 * @param {(name: string) => boolean} [extra] Allows further file names.
 * @returns {Set<string>} The folder's child folders.
 */
function checkFolder(files, dir, dirs, names, problems, extra = () => false) {
	const children = childrenOf(files, dir);
	for (const d of children.dirs)
		if (dirs && !dirs.includes(d))
			problems.push(`${dir}/${d}/: unknown folder (allowed: ${dirs.join(', ')})`);
	for (const f of children.files)
		if (!names.includes(f) && !extra(f))
			problems.push(`${dir}/${f}: unknown file (allowed: ${names.join(', ') || 'none'})`);
	return children.dirs;
}

/**
 * Checks one module folder against the template.
 * @param {string[]} files Files inside the module, nested modules excluded.
 * @param {{dir: string, kind: string}} module The module.
 * @param {string[]} problems Collected refusals.
 * @param {boolean} independent Whether the module is an independent project.
 * @returns {void}
 */
function checkModule(files, module, problems, independent) {
	const { dir } = module;
	const isCatalog = module.kind === 'catalog';
	const rootDirs = isCatalog ? ['_generated', ...CATALOG_DIRS, 'locales', 'schema'] : ROOT_DIRS;
	const rootFiles = isCatalog ? [...ROOT_FILES, ...CATALOG_FILES] : ROOT_FILES;
	const toolFile = (name) =>
		TOOL_CONFIG_FILE.test(name) ||
		TRANSLATED_FILE.test(name) ||
		(independent && name === OWN_LOCKFILE);
	// A folder the module does not have holds nothing to refuse.
	checkFolder(files, dir, rootDirs, rootFiles, problems, toolFile);
	const catalog = isCatalog ? dir : `${dir}/catalog`;
	if (catalog !== dir && !files.some((f) => f === `${catalog}/${MODULE_FILE}`))
		checkFolder(files, catalog, CATALOG_DIRS, CATALOG_FILES, problems);
	checkFolder(files, `${catalog}/platforms`, PLATFORMS, [], problems);
	checkFolder(files, `${dir}/src`, [...SIDE_DIRS, NODE_ENTRY], [], problems);
	for (const side of checkFolder(files, `${dir}/tests`, SIDE_DIRS, [], problems))
		if (SIDE_DIRS.includes(side))
			checkFolder(files, `${dir}/tests/${side}`, TEST_LEVELS, [], problems);
	if (dir === CORE_HOLDER) return;
	const seen = new Set();
	for (const f of files) {
		const parts = f.slice(dir.length + 1).split('/');
		const at = parts.indexOf(FORBIDDEN_SHARED_NAME);
		if (at === -1 || at === parts.length - 1) continue;
		const folder = `${dir}/${parts.slice(0, at + 1).join('/')}`;
		if (seen.has(folder)) continue;
		seen.add(folder);
		problems.push(`${folder}/: a shared folder is named common, never ${FORBIDDEN_SHARED_NAME}`);
	}
}

/**
 * The folders of packages/, of its groups and of apps/ that are no module.
 * @param {{files: string[], packages: string, moduleDirs: string[],
 *   allowedPackages: Set<string>, legacyApps: Set<string>}} tree
 * @returns {string[]} The refusals.
 */
function strayModules({ files, packages, moduleDirs, allowedPackages, legacyApps }) {
	const problems = [];
	for (const d of childrenOf(files, packages).dirs)
		if (!allowedPackages.has(d))
			problems.push(
				`${packages}/${d}/: unknown folder; a package lives in ${PACKAGE_GROUPS.join(', ')}`
			);
	for (const group of PACKAGE_GROUPS)
		for (const d of childrenOf(files, `${packages}/${group}`).dirs)
			if (!moduleDirs.includes(`${packages}/${group}/${d}`))
				problems.push(
					`${packages}/${group}/${d}/: every folder of a package group is a module with a ${MODULE_FILE}`
				);
	for (const d of childrenOf(files, APPS_DIR).dirs)
		if (!moduleDirs.includes(`${APPS_DIR}/${d}`) && !legacyApps.has(`${APPS_DIR}/${d}`))
			problems.push(`${APPS_DIR}/${d}/: every app folder is a module with a ${MODULE_FILE}`);
	return problems;
}

/**
 * Checks the repository against the module template.
 * @param {{files: string[], modules: {dir: string, kind: string}[],
 * legacy: string[], resolve: (id: string) => string, independent?: string[],
 * mirrors?: string[]}} input The repository's files, its module registry, the
 * legacy path ids, a path-id resolver, the independent projects' folders and
 * the frozen paths of the remote contracts, whose generated mirrors may keep a
 * root folder alive as long as they are all it holds.
 * @returns {string[]} Every refusal, empty when the tree conforms.
 */
function checkStructure({ files, modules, legacy, resolve, independent = [], mirrors = [] }) {
	const problems = [];
	const moduleDirs = modules.map((m) => m.dir);
	for (const module of modules) {
		const nested = moduleDirs.filter((d) => d !== module.dir && d.startsWith(`${module.dir}/`));
		const own = files.filter(
			(f) => f.startsWith(`${module.dir}/`) && !nested.some((d) => f.startsWith(`${d}/`))
		);
		checkModule(own, module, problems, independent.includes(module.dir));
	}

	const packages = resolve('packages');
	const allowedRoot = new Set([
		...ROOT_FOLDERS,
		...ROOT_PATH_IDS.map((id) => resolve(id)),
		...TOOL_FOLDERS
	]);
	const allowedPackages = new Set(PACKAGE_GROUPS);
	const baseRoot = new Set(allowedRoot);
	const sorted = [...legacy].sort();
	if (sorted.join('\n') !== legacy.join('\n'))
		problems.push('the legacy list of the paths manifest is not sorted');
	const root = childrenOf(files, '');
	const packageChildren = childrenOf(files, packages).dirs;
	const appChildren = childrenOf(files, APPS_DIR).dirs;
	const legacyApps = new Set();
	for (const id of legacy) {
		// An entry is a path id, or a repository path for a folder no other file reads.
		const rel = id.includes('/') ? id : resolve(id);
		const parts = rel.split('/');
		// An app moved under apps/ ahead of its split into the module template.
		if (parts[0] === APPS_DIR && parts.length === 2) {
			if (!appChildren.has(parts[1]))
				problems.push(`legacy « ${id} » (${rel}) no longer exists: remove it from the legacy list`);
			else if (moduleDirs.includes(rel))
				problems.push(
					`legacy « ${id} » (${rel}) is a module with a ${MODULE_FILE} now: remove it from the legacy list`
				);
			legacyApps.add(rel);
			continue;
		}
		const inPackages = parts[0] === packages && parts.length === 2;
		const top = parts[0];
		if (inPackages ? !packageChildren.has(parts[1]) : !root.dirs.has(top))
			problems.push(`legacy « ${id} » (${rel}) no longer exists: remove it from the legacy list`);
		else if (inPackages ? PACKAGE_GROUPS.includes(parts[1]) : baseRoot.has(top))
			problems.push(
				`legacy « ${id} » (${rel}) is already in the module tree: remove it from the legacy list`
			);
		if (inPackages) allowedPackages.add(parts[1]);
		else allowedRoot.add(top);
	}
	for (const d of root.dirs) {
		if (allowedRoot.has(d)) continue;
		const own = mirrors.filter((m) => m.split('/')[0] === d);
		if (own.length) {
			const stray = files.filter(
				(f) => f.startsWith(`${d}/`) && !own.some((m) => f.startsWith(`${m}/`))
			);
			if (!stray.length) continue;
			problems.push(
				`${d}/: holds ${stray[0]} outside its remote-contract mirrors (${own.join(', ')})`
			);
			continue;
		}
		problems.push(
			`${d}/: unknown folder at the repository root; new code goes under ${APPS_DIR}/ or ${packages}/<group>/`
		);
	}
	problems.push(...strayModules({ files, packages, moduleDirs, allowedPackages, legacyApps }));
	return problems;
}

/**
 * Lists the frozen paths of the paths manifest's remote contracts.
 * @param {object} [manifest] The parsed paths manifest.
 * @returns {string[]} Every frozen path.
 */
function mirrorPaths(manifest = repoPaths.manifest) {
	return Object.values(manifest.remote_contracts || {}).flatMap((contract) => contract.frozen);
}

/**
 * What the application holds without owning it: the copies the module mounts write, and the
 * mirrors kept at an address installed clients fetch. Each counts for its package only.
 * @param {{mount: string}[]} mounts Every mount file.
 * @param {string[]} [mirrors] The frozen paths of the remote contracts.
 * @returns {(file: string) => boolean} True for such a file of the application.
 */
function copyTest(mounts, mirrors = mirrorPaths()) {
	const copies = new Set(mounts.map(({ mount }) => mount));
	return (file) =>
		file.startsWith(`${CORE_HOLDER}/`) &&
		(copies.has(file) || mirrors.some((dir) => file.startsWith(`${dir}/`)));
}

/**
 * Reads the legacy list of the paths manifest.
 * @param {object} [manifest] The parsed paths manifest.
 * @returns {string[]} Its legacy path ids.
 */
function legacyIds(manifest = repoPaths.manifest) {
	if (!Array.isArray(manifest.legacy))
		throw new Error(`${repoPaths.MANIFEST_REL}: missing the legacy list`);
	return [...manifest.legacy];
}

module.exports = Object.freeze({
	ROOT_DIRS,
	ROOT_FILES,
	CATALOG_DIRS,
	CATALOG_FILES,
	CORE_HOLDER,
	SIDE_DIRS,
	TEST_LEVELS,
	childrenOf,
	checkStructure,
	legacyIds,
	mirrorPaths,
	copyTest
});
