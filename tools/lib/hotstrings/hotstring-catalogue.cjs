// tools/lib/hotstrings/hotstring-catalogue.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Catalogue Paths
 * DESCRIPTION:
 * Where the tools read and write the hotstring catalogue. The drivers see one
 * folder, _shared/hotstrings/data/catalogue/, with a subfolder per language
 * pack; it is a module mount of @ergopti/hotstrings-catalog, which keeps the
 * rules valid everywhere in common/catalogue/ and each pack in
 * languages/<pack>/ (restructure plan sections 9.2 and 9.12). A generator or
 * a formatter must read and write the package, since the mount is rewritten
 * after it, so this maps the drivers' catalogue-relative paths to it.
 *
 * FEATURES & RATIONALE:
 * 1. One mapping: a path whose first segment names a language folder belongs
 *    to that pack; any other path belongs to common/catalogue/.
 * 2. Fail fast: an empty, absolute or climbing path is refused.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');

/** The rules valid in every language, the index, defaults and priorities. */
const COMMON_DIR = repoPaths.abs('hotstrings.catalog', 'common', 'catalogue');

/** One folder per language pack. */
const LANGUAGES_DIR = repoPaths.abs('hotstrings.catalog', 'languages');

/**
 * The folder of one language pack.
 * @param {string} pack The pack id of _index.toml [languages] (french, english).
 * @returns {string} Its absolute folder.
 * @throws {Error} When the catalogue has no folder for the pack.
 */
function packDir(pack) {
	const dir = path.join(LANGUAGES_DIR, pack);
	if (!/^[a-z][a-z0-9_]*$/.test(pack) || !fs.existsSync(dir))
		throw new Error(`hotstring catalogue: no language folder for the pack « ${pack} »`);
	return dir;
}

/**
 * The package file behind a catalogue-relative path.
 * @param {string} relative A path below _shared/hotstrings/data/catalogue/,
 *   such as "_index.toml" or "french/autocorrection.toml".
 * @returns {string} The absolute package file.
 * @throws {Error} On an empty, absolute or climbing path.
 */
function catalogueFile(relative) {
	const parts = String(relative).split(/[\\/]/);
	if (
		!relative ||
		path.isAbsolute(relative) ||
		parts.some((p) => p === '' || p === '..' || p === '.')
	)
		throw new Error(`hotstring catalogue: invalid path « ${relative} »`);
	if (parts.length > 1 && fs.existsSync(path.join(LANGUAGES_DIR, parts[0])))
		return path.join(LANGUAGES_DIR, ...parts);
	return path.join(COMMON_DIR, ...parts);
}

module.exports = Object.freeze({ COMMON_DIR, LANGUAGES_DIR, packDir, catalogueFile });
