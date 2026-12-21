// packages/features/hotstrings/src/web/catalogue.js

/**
 * ==============================================================================
 * MODULE: Hotstring Catalogue Adapter (web)
 * DESCRIPTION:
 * Turns the shipped hotstring catalogue, as projected by
 * tools/build/gen-hotstrings-web-catalogue.cjs into
 * packages/features/hotstrings/_generated/web/catalogue/, into the Hotstring
 * list @ergopti/hotstrings-web's HotstringMatcher takes, for the sections a
 * visitor switches on. Matching, case conforming, word starts, priorities,
 * placeholders and the Backspace undo stay in @ergopti/hotstrings-web; this
 * module only maps data, so it depends on that engine's data contract (the
 * Hotstring shape), never on its code.
 *
 * FEATURES & RATIONALE:
 * 1. The drivers' defaults: a section is on out of the box when its family
 *    and its manifest row both say so (`default`), and « Restore recommended »
 *    is the `recommended` selection; index.json carries both.
 * 2. The drivers' flags: is_word → wordStart, auto_expand → expand
 *    'immediate', is_case_sensitive_strict → caseSensitive, is_case_sensitive
 *    alone → conformCase false (the literal registration), every end
 *    character echoed except the consumed ones (the magic key), and the
 *    priority individual > section > file > source tier the build resolved.
 * 3. The drivers' output grammar: {U+XXXX} becomes its character
 *    (output_tokens.js), so the browser types what the drivers type.
 * 4. Lazy: familiesToLoad names the files a selection needs, loadCatalogue
 *    fetches only those through the caller's loader, so a French visitor
 *    never downloads the English packs.
 * 5. Fail fast: another projection format, an unknown section, a family file
 *    that disagrees with the index or a missing family throws.
 * ==============================================================================
 */

import { toMatcherOutput } from './output_tokens.js';

// ============================
// ======= 1/ Constants =======
// ============================

/** The projection format this adapter reads (gen-hotstrings-web-catalogue.cjs FORMAT). */
export const CATALOGUE_FORMAT = 1;

/** The two selections the drivers know: out of the box, and « Restore recommended ». */
export const SELECTION_MODES = Object.freeze(['default', 'recommended']);

// A section identity is "family.section", as config.toml and the corpus name it.
const SEPARATOR = '.';

/**
 * @typedef {object} CatalogueSection
 * @property {string} id - The section, as config.toml names it.
 * @property {boolean} defaultEnabled - On out of the box.
 * @property {boolean} recommended - On after « Restore recommended ».
 * @property {number} priority - The collision priority of its entries.
 * @property {number} count - How many entries its family file holds for it.
 * @property {string|null} labelKey - The i18n key naming it, when one exists.
 * @property {boolean} [driverRule] - A rule the drivers apply in code: no entries.
 */

/**
 * @typedef {object} CatalogueFamily
 * @property {string} id - The family (manifest hotstrings.<group>, menu category).
 * @property {string|null} language - The locale of its language pack, or null.
 * @property {string} file - Its file beside index.json.
 * @property {number} bytes - That file's size.
 * @property {boolean} defaultEnabled - The family switch out of the box.
 * @property {boolean} recommended - The family switch after « Restore recommended ».
 * @property {CatalogueSection[]} sections - In menu order.
 */

/**
 * @typedef {object} CatalogueIndex
 * @property {number} format
 * @property {{word: number, auto: number, caseSensitive: number, strict: number, final: number}} flags
 * @property {string} marker - The magic key.
 * @property {{key: string, chars: string[], consume: boolean}[]} terminators - Enabled by default.
 * @property {{maxRepeat: number, keys: string[][]}} outputVocabulary
 * @property {CatalogueFamily[]} families
 */

/**
 * A Hotstring of @ergopti/hotstrings-web, with what the catalogue adds.
 * @typedef {object} CatalogueHotstring
 * @property {string} trigger
 * @property {string} output
 * @property {'terminator'|'immediate'} expand
 * @property {'echo'} terminator
 * @property {boolean} caseSensitive
 * @property {boolean} [conformCase]
 * @property {boolean} wordStart
 * @property {number} priority
 * @property {string[]} tags - [family, "family.section"].
 * @property {boolean} [finalResult] - The drivers never match this output again.
 */

// ============================
// ======= 2/ Index ===========
// ============================

/**
 * Checks an index.json document.
 * @param {CatalogueIndex} index
 * @returns {CatalogueIndex} The same index.
 * @throws {TypeError} When it is not this adapter's projection.
 */
export function checkIndex(index) {
	if (!index || index.format !== CATALOGUE_FORMAT)
		throw new TypeError(`hotstring catalogue: the index is not format ${CATALOGUE_FORMAT}`);
	if (!Array.isArray(index.families) || !index.flags || typeof index.marker !== 'string')
		throw new TypeError('hotstring catalogue: the index has no families, flags or marker');
	if (!Array.isArray(index.terminators) || !index.outputVocabulary)
		throw new TypeError('hotstring catalogue: the index has no terminators or vocabulary');
	return index;
}

/**
 * The family an id names.
 * @param {CatalogueIndex} index
 * @param {string} id
 * @returns {CatalogueFamily}
 */
function familyOf(index, id) {
	const family = index.families.find((f) => f.id === id);
	if (!family) throw new RangeError(`hotstring catalogue: no family ${id}`);
	return family;
}

/**
 * Every section identity ("family.section") of a family, in menu order.
 * @param {CatalogueIndex} index
 * @param {string} familyId
 * @returns {string[]}
 */
export function familySections(index, familyId) {
	return familyOf(checkIndex(index), familyId).sections.map((s) => familyId + SEPARATOR + s.id);
}

/**
 * The sections the drivers run out of the box or after « Restore recommended ».
 * @param {CatalogueIndex} index
 * @param {'default'|'recommended'} mode
 * @returns {Set<string>} Section identities.
 */
export function defaultSelection(index, mode) {
	checkIndex(index);
	if (!SELECTION_MODES.includes(mode))
		throw new RangeError(`hotstring catalogue: no selection mode ${mode}`);
	const field = mode === 'default' ? 'defaultEnabled' : 'recommended';
	const selected = new Set();
	for (const family of index.families) {
		if (!family[field]) continue;
		for (const section of family.sections)
			if (section[field]) selected.add(family.id + SEPARATOR + section.id);
	}
	return selected;
}

/**
 * Resolves a selection to its families and sections, refusing unknown ids.
 * @param {CatalogueIndex} index
 * @param {Iterable<string>} selection - Section identities.
 * @returns {Map<string, Set<string>>} Family id → section ids.
 */
function resolve(index, selection) {
	const byFamily = new Map();
	for (const identity of selection) {
		const cut = typeof identity === 'string' ? identity.indexOf(SEPARATOR) : -1;
		if (cut < 1) throw new RangeError(`hotstring catalogue: ${identity} is no section identity`);
		const family = familyOf(index, identity.slice(0, cut));
		const section = identity.slice(cut + 1);
		if (!family.sections.some((s) => s.id === section))
			throw new RangeError(`hotstring catalogue: no section ${identity}`);
		if (!byFamily.has(family.id)) byFamily.set(family.id, new Set());
		byFamily.get(family.id).add(section);
	}
	return byFamily;
}

/**
 * The family files a selection needs, in index order.
 * @param {CatalogueIndex} index
 * @param {Iterable<string>} selection - Section identities.
 * @returns {{id: string, file: string, bytes: number}[]}
 */
export function familiesToLoad(index, selection) {
	const needed = resolve(checkIndex(index), selection);
	return index.families
		.filter((f) => needed.has(f.id))
		.map((f) => ({ id: f.id, file: f.file, bytes: f.bytes }));
}

/**
 * The HotstringMatcher options the drivers' defaults give.
 * @param {CatalogueIndex} index
 * @returns {{terminators: string, consumed: string, magicKey: string}}
 */
export function matcherOptions(index) {
	checkIndex(index);
	const all = index.terminators.flatMap((t) => t.chars);
	const consumed = index.terminators.filter((t) => t.consume).flatMap((t) => t.chars);
	return { terminators: all.join(''), consumed: consumed.join(''), magicKey: index.marker };
}

// ============================
// ======= 3/ Hotstrings ======
// ============================

/**
 * Checks a family file against the index entry it answers.
 * @param {CatalogueFamily} family
 * @param {object} document - The parsed family file.
 */
function checkFamily(family, document) {
	if (!document || document.format !== CATALOGUE_FORMAT || document.family !== family.id)
		throw new TypeError(`hotstring catalogue: ${family.file} is not family ${family.id}`);
	for (const section of family.sections) {
		const rows = document.sections[section.id];
		if (!Array.isArray(rows) || rows.length !== section.count)
			throw new TypeError(
				`hotstring catalogue: ${family.file} disagrees with the index on ${section.id}`
			);
	}
}

/**
 * Maps one catalogue entry to a hotstring.
 * @param {Array} row - [trigger, output, bits(, priority)].
 * @param {CatalogueIndex} index
 * @param {string} familyId
 * @param {CatalogueSection} section
 * @returns {CatalogueHotstring}
 */
function hotstringOf(row, index, familyId, section) {
	const [trigger, output, bits, own] = row;
	const { flags } = index;
	const strict = (bits & flags.strict) !== 0;
	const hotstring = {
		trigger,
		output: toMatcherOutput(output, index.outputVocabulary),
		expand: bits & flags.auto ? 'immediate' : 'terminator',
		terminator: 'echo',
		caseSensitive: strict,
		wordStart: (bits & flags.word) !== 0,
		priority: typeof own === 'number' ? own : section.priority,
		tags: [familyId, familyId + SEPARATOR + section.id]
	};
	if ((bits & flags.caseSensitive) !== 0 && !strict) hotstring.conformCase = false;
	if ((bits & flags.final) !== 0) hotstring.finalResult = true;
	return hotstring;
}

/**
 * The hotstrings of the selected sections, in menu order.
 * @param {CatalogueIndex} index
 * @param {Record<string, object>|Map<string, object>} families - Family id → parsed family file.
 * @param {Iterable<string>} selection - Section identities.
 * @returns {CatalogueHotstring[]}
 * @throws {RangeError|TypeError} On an unknown section, or a missing or stale family file.
 */
export function catalogueHotstrings(index, families, selection) {
	const needed = resolve(checkIndex(index), selection);
	const get = (id) => (families instanceof Map ? families.get(id) : families[id]);
	const list = [];
	for (const family of index.families) {
		const sections = needed.get(family.id);
		if (!sections) continue;
		const document = get(family.id);
		if (!document) throw new RangeError(`hotstring catalogue: family ${family.id} is not loaded`);
		checkFamily(family, document);
		for (const section of family.sections) {
			if (!sections.has(section.id)) continue;
			for (const row of document.sections[section.id])
				list.push(hotstringOf(row, index, family.id, section));
		}
	}
	return list;
}

/**
 * Loads the families a selection needs, then gives its hotstrings.
 * @param {CatalogueIndex} index
 * @param {Iterable<string>} selection - Section identities.
 * @param {(file: string) => Promise<object>} loadFamily - Fetches a family file beside index.json.
 * @returns {Promise<CatalogueHotstring[]>}
 */
export async function loadCatalogue(index, selection, loadFamily) {
	if (typeof loadFamily !== 'function')
		throw new TypeError('hotstring catalogue: loadFamily must be a function');
	const wanted = [...selection];
	const files = familiesToLoad(index, wanted);
	const documents = await Promise.all(files.map((f) => loadFamily(f.file)));
	const families = new Map(files.map((f, i) => [f.id, documents[i]]));
	return catalogueHotstrings(index, families, wanted);
}
