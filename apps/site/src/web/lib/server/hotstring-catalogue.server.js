// apps/site/src/web/lib/server/hotstring-catalogue.server.js

/**
 * ==============================================================================
 * MODULE: Hotstring Catalogue
 * DESCRIPTION:
 * Every entry of the hotstring files the drivers load, section by section and
 * family by family, for the pages that list them in full.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { parse as parseToml } from 'smol-toml';
import { withFrenchSpaces } from '../i18n/core.js';
import { repoPaths } from './driver-files.server.js';

/** The folder of the catalogue the drivers load. */
export const HOTSTRINGS_ROOT = repoPaths.abs('ergoptia.shared', 'hotstrings/data/catalogue');

/**
 * Every entry of one catalogue file the drivers load, section by section.
 * Sections follow the file's sections_order; an order name with no table in
 * the file is bound elsewhere (the Ergopti extension), so it is skipped, while
 * a table the order omits fails the build rather than vanishing from the page.
 * @param {string} file - Path under the folder.
 * @param {string|null} lang - Language of the entries, null when they have none.
 * @param {string} [root] - The folder: the drivers' catalogue, or a layout's own hotstrings.
 * @returns {Array<{id: string, label: string, labelEn: string, lang: string|null, entries: Array<[string, string]>}>}
 */
export function loadCatalogueSections(file, lang, root = HOTSTRINGS_ROOT) {
	const doc = parseToml(readFileSync(resolve(root, file), 'utf-8'));
	const order = (doc._meta?.sections_order ?? []).filter((name) => name !== '-');
	const unordered = Object.keys(doc).filter((key) => key !== '_meta' && !order.includes(key));
	if (unordered.length)
		throw new Error(`${file}: sections missing from sections_order: ${unordered.join(', ')}`);
	const sections = [];
	for (const id of order) {
		if (!Array.isArray(doc[id])) continue;
		const named = doc._meta.sections?.[id];
		// A title made of symbols alone is the same in every language.
		const title = typeof named === 'string' ? { fr: named } : named;
		if (!title?.fr) throw new Error(`${file}: section ${id} has no French title`);
		const entries = doc[id].flatMap((table) =>
			Object.entries(table).map(([trigger, entry]) => {
				if (typeof entry?.output !== 'string')
					throw new Error(`${file}: ${id} entry ${trigger} has no output`);
				return /** @type {[string, string]} */ ([trigger, entry.output]);
			})
		);
		sections.push({
			id,
			label: withFrenchSpaces(title.fr),
			labelEn: title.en ?? title.fr,
			lang,
			entries
		});
	}
	return sections;
}

/**
 * The catalogue files of one category: the language-neutral one, then each
 * language pack _index.toml declares for it.
 * @param {string} category - Category id, the stem of its file.
 * @returns {Array<{pack: string|null, lang: string|null, file: string}>}
 */
function catalogueSources(category) {
	const index = parseToml(readFileSync(resolve(HOTSTRINGS_ROOT, '_index.toml'), 'utf-8'));
	const sources = [{ pack: null, lang: null, file: `${category}.toml` }];
	for (const pack of index.languages?.order ?? []) {
		const declared = index.languages[pack];
		if ((declared?.categories_order ?? []).includes(category))
			sources.push({ pack, lang: declared.locale, file: `${pack}/${category}.toml` });
	}
	return sources;
}

/**
 * Every hotstring that works on any layout, one family per catalogue file.
 * @returns {Array<{id: string, category: string, pack: string|null, lang: string|null, count: number, sections: ReturnType<typeof loadCatalogueSections>}>}
 */
export function hotstringFamilies() {
	return ['autocorrection', 'magickey'].flatMap((category) =>
		catalogueSources(category).map(({ pack, lang, file }) => {
			const sections = loadCatalogueSections(file, lang);
			return {
				id: pack ? `${pack}-${category}` : category,
				category,
				pack,
				lang,
				count: sections.reduce((sum, section) => sum + section.entries.length, 0),
				sections
			};
		})
	);
}
