// packages/features/hotstrings/src/node/catalog.js

/**
 * ==============================================================================
 * MODULE: Hotstring Catalog Reader
 * DESCRIPTION:
 * Reads the catalog's TOML files into plain records, for a program that is none
 * of Ergopti's engines: an export to another text expander, a statistic, a page.
 *
 * FEATURES & RATIONALE:
 * 1. A section never comes without its license: a few were built from data of
 *    others, and section_licenses.json says which.
 * 2. Same names as everywhere: a section is « family.section », as config.toml
 *    and @ergopti/hotstrings name it.
 * 3. Plain text out: the drivers' output grammar ({U+2011}, {{}) is read here,
 *    so a caller never types a code point by its number.
 * 4. The folder and the TOML parser are given: the repository reads its own
 *    catalog with this file, and the installed package the copy it holds.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { parseOutput } from '../web/output_tokens.js';

/** The license of a section that no record names. */
const OWN_LICENSE = Object.freeze({ license: 'MIT', credit: 'Ergopti', url: null });
/** The files valid in every language, below the package. */
const COMMON = path.join('common', 'catalogue');
/** The families whose name in config.toml is not the name of their file. */
const FAMILY_OF_FILE = Object.freeze({ magickey: 'magic_key' });
/** No key is known, so an output that presses one is told by its line break or its tab. */
const NO_KEYS = Object.freeze({ maxRepeat: 1, keys: [] });
/** A group that would press a named key: no shipped output has one. */
const KEY_GROUP = /\{[A-Za-z][A-Za-z0-9_]*( [0-9]+)?\}/;

/**
 * @typedef {object} SectionInfo
 * @property {string} id What readSection() takes, such as « french_autocorrection.typos ».
 * @property {string|null} language The locale it is written for, or null for every language.
 * @property {Record<string, string>} title What it does, by locale; empty when it has no title.
 * @property {number} count How many hotstrings it holds.
 * @property {string} license The SPDX license of the section.
 * @property {string} credit The credit it asks for.
 * @property {string|null} url Its source, or null when it is Ergopti's own.
 */

/**
 * @typedef {object} CatalogHotstring
 * @property {string} trigger What is typed; ★ is the magic key.
 * @property {string} output The text that replaces it.
 * @property {boolean} wordStart Only at the start of a word.
 * @property {boolean} immediate At its last character; otherwise at the space or the sign after it.
 * @property {boolean} caseSensitive Only with the capitals of the trigger.
 * @property {boolean} conformCase The output takes the capitals that were typed.
 * @property {string[]} conflicts The languages in which the trigger is part of a word.
 */

/**
 * @typedef {object} HotstringCatalog
 * @property {(language?: string|null) => SectionInfo[]} listSections Every section, or those of a
 *   locale (« fr », « en »); null lists those valid in every language.
 * @property {(id: string) => CatalogHotstring[]} readSection The hotstrings of a section.
 */

/**
 * The plain text of an output.
 * @param {string} id The section, for the message.
 * @param {string} output The output as the catalog writes it.
 * @returns {string}
 */
function plainText(id, output) {
	const { text, hasKeys } = parseOutput(output, NO_KEYS);
	if (hasKeys || KEY_GROUP.test(output))
		throw new Error(`hotstring catalog: ${id} presses a key in ${JSON.stringify(output)}`);
	return text;
}

/**
 * Opens a catalog.
 * @param {object} source
 * @param {string} source.root The catalog's folder.
 * @param {(text: string) => any} source.parse Reads TOML.
 * @param {Record<string, {license: string, credit: string, url: string}>} source.licenses
 *   Section id to where it comes from.
 * @returns {HotstringCatalog}
 */
export function createCatalog({ root, parse, licenses }) {
	const read = (/** @type {string} */ file) =>
		parse(fs.readFileSync(path.join(root, file), 'utf8'));

	/** @type {Map<string, {info: SectionInfo, tables: Record<string, any>[]}>} */
	const sections = new Map();
	const addFamily = (
		/** @type {string} */ family,
		/** @type {string|null} */ language,
		/** @type {string} */ file
	) => {
		const { _meta: meta, ...tables } = read(file);
		for (const name of meta.sections_order) {
			// A rule the drivers apply in code, or one a layout brings, has no entry here.
			if (!tables[name]) continue;
			const id = `${family}.${name}`;
			const { license, credit, url } = licenses[id] ?? OWN_LICENSE;
			const title = { ...meta.sections?.[name] };
			const count = tables[name].flatMap(Object.keys).length;
			const info = { id, language, title, count, license, credit, url };
			sections.set(id, { info, tables: tables[name] });
		}
	};

	const { menu, languages } = read(path.join(COMMON, '_index.toml'));
	for (const stem of menu.categories_order)
		addFamily(FAMILY_OF_FILE[stem] ?? stem, null, path.join(COMMON, `${stem}.toml`));
	for (const folder of languages.order)
		for (const stem of languages[folder].categories_order)
			addFamily(
				`${folder}_${stem}`,
				languages[folder].locale,
				path.join('languages', folder, `${stem}.toml`)
			);

	return {
		listSections(language) {
			const infos = [...sections.values()].map(({ info }) => info);
			if (language === undefined) return infos;
			const found = infos.filter((info) => info.language === language);
			if (!found.length) throw new Error(`hotstring catalog: no section in « ${language} »`);
			return found;
		},
		readSection(id) {
			const section = sections.get(id);
			if (!section)
				throw new Error(`hotstring catalog: unknown section « ${id} »; see listSections()`);
			return section.tables.flatMap((table) =>
				Object.entries(table).map(([trigger, entry]) => {
					const strict = entry.is_case_sensitive_strict === true;
					return {
						trigger,
						output: plainText(id, entry.output),
						wordStart: entry.is_word,
						immediate: entry.auto_expand,
						caseSensitive: strict,
						conformCase: !strict && !entry.is_case_sensitive,
						conflicts: entry.conflicts ?? []
					};
				})
			);
		}
	};
}
