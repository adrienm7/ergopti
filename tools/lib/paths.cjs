// tools/lib/paths.cjs

/**
 * ==============================================================================
 * MODULE: Tooling Shared-Tree Paths
 * DESCRIPTION:
 * The single source of truth for the cross-platform common/ tree location used
 * by every dev tool (codegen, tests, linters, build scripts). Tools used to
 * each hardcode the shared tree's repository path; this module derives it from
 * the "ergoptia.shared" anchor of manifest/paths.json, so a move of the tree is
 * a manifest edit ({tools.maintainer}/move-folder.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. No literal: SHARED_REL comes from the paths manifest. Everything else
 *    derives from it.
 * 2. Both forms: SHARED_DIR (absolute) for filesystem access, SHARED_REL
 *    (repo-relative, forward-slash) for tools that resolve against their own
 *    REPO_ROOT or emit the path into generated-file banners.
 * 3. CJS + ESM: a plain CommonJS module so .cjs tools `require()` it directly and
 *    ESM .js tools `import` its default export.
 * ==============================================================================
 */

'use strict';

const path = require('path');
const repoPaths = require('./repo-paths.cjs');

// The repository root holding manifest/paths.json (a marker walk, not a hop count).
const { REPO_ROOT } = repoPaths;

// The shared-tree location, forward-slash and repo-relative, from the manifest.
const SHARED_REL = repoPaths.rel('ergoptia.shared');

// Absolute path to the common/ tree.
const SHARED_DIR = path.join(REPO_ROOT, SHARED_REL);

/**
 * Resolves an absolute path inside the common/ tree.
 * @param {...string} segments - Path segments under common/, e.g. "ports", "_generated/contracts.json".
 * @returns {string} Absolute filesystem path.
 */
function shared(...segments) {
	return path.join(SHARED_DIR, ...segments);
}

/**
 * Resolves a repo-relative (forward-slash) path inside the common/ tree. Useful
 * for tools that join against their own REPO_ROOT or print the path verbatim.
 * @param {...string} segments - Path segments under common/.
 * @returns {string} Repo-relative path, e.g. "<shared>/core/ports/_generated/contracts.json".
 */
function sharedRel(...segments) {
	return [SHARED_REL, ...segments].join('/');
}

/**
 * The trees of the application, by the folder name tools know them under, and
 * their path ids. The application is found by the role of its shared anchor.
 */
const APP_ID = Object.keys(repoPaths.manifest.anchors)
	.find((id) => id.endsWith('.shared'))
	.split('.')[0];
const TREE_IDS = new Map([
	['common', `${APP_ID}.shared`],
	['windows', `${APP_ID}.windows`],
	['macos', `${APP_ID}.macos`],
	['extensions', `${APP_ID}.extensions`],
	['linux', `${APP_ID}.linux`]
]);

/** The application folder, repository-relative. */
const APP_REL = repoPaths.rel(APP_ID);

/** The folder names of the application's trees. */
const TREE_NAMES = Object.freeze([...TREE_IDS.keys()]);

/** The folder that holds the application's trees side by side, repository-relative. */
const TREES_REL = path.posix.dirname(repoPaths.rel(`${APP_ID}.shared`));

/** The same folder as a package target names it: below the folder that holds the application. */
const PACKAGE_TREES = path.posix.relative(path.posix.dirname(APP_REL), TREES_REL);

/**
 * Resolves a path of the application whose first segment may name one of its
 * trees (`common`, `windows`, `macos`, `linux`, `extensions`): the manifest says
 * where that tree is, so a caller never assumes it sits directly in the application folder.
 * @param {...string} segments - Path segments, e.g. "windows", "tests/run_all.ahk".
 * @returns {string} Absolute filesystem path.
 */
function appPath(...segments) {
	const parts = segments.join('/').split(/[\\/]/).filter(Boolean);
	const id = TREE_IDS.get(parts[0]);
	return id ? repoPaths.abs(id, ...parts.slice(1)) : repoPaths.abs(APP_ID, ...parts);
}

/**
 * A file of the application's catalog: the menu and the settings, written by hand and read by
 * the generators only.
 * @param {...string} segments Path segments below catalog/common/.
 * @returns {string} Its absolute path.
 */
const catalog = (...segments) => repoPaths.abs('ergoptia.catalog', ...segments);

// The tray-menu source (the [menu] tables) and the feature manifest, in the catalog.
// Every reader names these constants instead of the literal paths.
const MENU_SOURCE_REL = 'menu/menu.toml';
const FEATURES_MANIFEST_REL = 'settings/manifest.toml';

module.exports = {
	REPO_ROOT,
	SHARED_REL,
	SHARED_DIR,
	shared,
	sharedRel,
	appPath,
	catalog,
	APP_REL,
	TREE_NAMES,
	TREES_REL,
	PACKAGE_TREES,
	MENU_SOURCE_REL,
	FEATURES_MANIFEST_REL
};
