// packages/features/hotstrings/src/node/installed_catalog.js

/**
 * ==============================================================================
 * MODULE: @ergopti/hotstrings-catalog (installed entry)
 * DESCRIPTION:
 * The entry npm users load: the catalog reader on the files of the package,
 * with the TOML parser and the licenses the packer copies into it
 * (publishConfig.include of the catalog's package.json). A catalog folder holds
 * data alone, so its entry lives here, beside the engine's.
 * ==============================================================================
 */

import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createCatalog } from './catalog.js';

const FOLDER = path.dirname(fileURLToPath(import.meta.url));

const { parse } = createRequire(import.meta.url)('./smol-toml.cjs');
const { sections } = JSON.parse(
	fs.readFileSync(path.join(FOLDER, 'section_licenses.json'), 'utf8')
);
const catalog = createCatalog({ root: path.join(FOLDER, '..', '..'), parse, licenses: sections });

/** @typedef {import('./catalog.js').SectionInfo} SectionInfo */
/** @typedef {import('./catalog.js').CatalogHotstring} CatalogHotstring */

/**
 * Lists the sections of the catalog, with the license of each.
 * @param {string|null} [language] « fr » or « en » for the sections of a language, null for those
 *   valid in every language; every section without it.
 * @returns {SectionInfo[]}
 * @throws {Error} When no section is written for that language.
 */
export function listSections(language) {
	return catalog.listSections(language);
}

/**
 * Reads the hotstrings of a section.
 * @param {string} id An id of listSections().
 * @returns {CatalogHotstring[]} In the order of the file.
 * @throws {Error} On an unknown section.
 */
export function readSection(id) {
	return catalog.readSection(id);
}
