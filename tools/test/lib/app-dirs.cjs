// tools/test/lib/app-dirs.cjs

/**
 * ==============================================================================
 * MODULE: Application Folders for Node Tools
 * DESCRIPTION:
 * Reads _shared/core/fs/data/paths/app_dirs.toml, the one declaration of the
 * the app's folders, for the Node tests and tools that must name a folder of a
 * driver (a startup smoke's logs, a fixture home) without spelling it.
 *
 * FEATURES & RATIONALE:
 * 1. One Source: the drivers read the same TOML through their generated files
 *    (tools/codegen/app/codegen-app-dirs.cjs); a Node caller reads the TOML itself
 *    so it cannot drift from them.
 * 2. Fail Fast: a missing table or segment list throws instead of guessing.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { parse } = require('smol-toml');

const ROOT = path.resolve(__dirname, '..', '..', '..');
const APP_DIRS = path.join(
	ROOT,
	'apps',
	'ergoptia',
	'src',
	'_shared',
	'core',
	'fs',
	'data',
	'paths',
	'app_dirs.toml'
);

/**
 * The parsed app_dirs.toml, its [app] folder names resolved from
 * manifest/products.json (the fields [app] names), so callers read
 * `data.app.folder_name` and `data.app.linux_folder_name` as the generated
 * driver tables do.
 */
function loadAppDirs() {
	const parsed = parse(fs.readFileSync(APP_DIRS, 'utf8'));
	const products = require('../../lib/product/products.cjs');
	parsed.app.folder_name = products.name('app', parsed.app.folder_name_field);
	parsed.app.linux_folder_name = products.name('app', parsed.app.xdg_folder_name_field);
	return parsed;
}

const data = loadAppDirs();

/**
 * The folder name of one OS: the application's file stem on macOS and Windows,
 * its lower case folder on Linux.
 * @param {'macos'|'windows'|'linux'} osName
 * @returns {string}
 */
function folderName(osName) {
	return osName === 'linux' ? data.app.linux_folder_name : data.app.folder_name;
}

/**
 * The segments of a dotted table (e.g. "logs.windows"), "{app}" resolved.
 * @param {string} dotted Table name.
 * @param {'macos'|'windows'|'linux'} osName OS whose folder name "{app}" means.
 * @param {string} [key] Segment list key, "segments" by default.
 * @returns {string[]}
 */
function segments(dotted, osName, key = 'segments') {
	let table = data;
	for (const part of dotted.split('.')) {
		table = table[part];
		if (!table || typeof table !== 'object')
			throw new Error(`app_dirs.toml has no [${dotted}] table`);
	}
	const list = table[key];
	if (!Array.isArray(list) || list.length === 0)
		throw new Error(`app_dirs.toml [${dotted}] ${key} must be a non-empty list`);
	return list.map((segment) =>
		segment.replace('{app}', folderName(osName)).replace('{xdg_app}', data.app.linux_folder_name)
	);
}

module.exports = { APP_DIRS, data, folderName, loadAppDirs, segments };
