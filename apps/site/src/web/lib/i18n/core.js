// apps/site/src/web/lib/i18n/core.js

/**
 * ==============================================================================
 * MODULE: Site i18n — Translator Core
 * DESCRIPTION:
 * The pure part of the site's i18n (index.js wires the catalogues and the
 * products manifest into it, so Node tests run it without the site's import
 * aliases).
 *
 * Every word the site shows comes from one catalogue per locale,
 * `locales/<code>.json`, read through `t('section.key')`. Translating the site
 * is adding one file with the same keys (index.js).
 *
 * FEATURES & RATIONALE:
 * 1. Keys, not sentences: a key names a place on the site (`nav.layout`,
 *    `compare.software.features.tap_hold`), so the French wording can change
 *    without touching any page and a translation never goes stale silently:
 *    the locale test compares key sets.
 * 2. Product names are placeholders (`{@app}`, `{@layout}`…), filled from
 *    manifest/products.json like every other catalogue of the repository, so
 *    a rename edits the manifest only.
 * 3. Runtime values are `{name}` slots; a value that varies with a count is
 *    an object of plural categories (`one`, `other`…) chosen with
 *    Intl.PluralRules for the locale. `{words}` and `{Words}` write that count
 *    in words: a text never states by hand how many things a page lists.
 * 4. Fail fast: a missing key, a missing slot value or an unknown placeholder
 *    throws, which stops the prerender instead of shipping a raw key.
 * ==============================================================================
 */

const PRODUCT_PLACEHOLDER = /\{@([a-z][a-z0-9_]*)\}/g;
const SLOT = /\{([a-zA-Z_][\w]*)\}/g;
/** The slots that write `count` in words, and the key of the words, from zero up. */
const COUNT_SLOTS = ['words', 'Words'];
const NUMBER_WORDS = 'site.numbers';

/**
 * The product name of every text placeholder, from the products manifest.
 * @param {{text_placeholders: Record<string, string>, products: object}} products The parsed manifest/products.json.
 * @returns {Record<string, string>} Placeholder name to display name.
 * @throws {Error} When the manifest names a product field that does not exist.
 */
export function productNames(products) {
	const names = {};
	for (const [placeholder, ref] of Object.entries(products.text_placeholders)) {
		if (placeholder === '_comment') continue;
		const [product, field] = String(ref).split('.');
		const value = products.products[product]?.current?.[field];
		if (typeof value !== 'string' || value === '')
			throw new Error(`i18n: text placeholder ${placeholder} names no current ${ref}`);
		names[placeholder] = value;
	}
	return names;
}

/**
 * Replace the product placeholders of a text.
 * @param {string} text A catalogue text.
 * @param {Record<string, string>} names Placeholder name to product name.
 * @returns {string} The text with product names.
 * @throws {Error} On an unknown placeholder.
 */
export function fillProducts(text, names) {
	return text.replace(PRODUCT_PLACEHOLDER, (whole, name) => {
		if (!Object.hasOwn(names, name)) throw new Error(`i18n: unknown product placeholder ${whole}`);
		return names[name];
	});
}

/** French sets its double signs, the signs and units of a number and its thousands apart by a space that never breaks. */
const FRENCH_SIGNS =
	/ (?=[:;!?»])|(?<=«) | (?=%)|(?<=\d) (?=[$€£]|\d{3}(?!\d))|(?<=[\d}]) (?=(?:ms|mm|h|pixels)(?![\p{L}]))/gu;
const NO_BREAK_SPACE = '\u00a0';

/**
 * A French text, or every text of a French catalogue, with its spaces before double signs unbreakable.
 * @template T
 * @param {T} value A text, a list or a catalogue.
 * @returns {T} The same shape.
 */
export function withFrenchSpaces(value) {
	if (typeof value === 'string') return value.replace(FRENCH_SIGNS, NO_BREAK_SPACE);
	if (Array.isArray(value)) return value.map(withFrenchSpaces);
	return Object.fromEntries(
		Object.entries(value).map(([key, text]) => [key, withFrenchSpaces(text)])
	);
}

/**
 * Look a dotted key up in a catalogue.
 * @param {object} catalogue A locale catalogue.
 * @param {string} key A dotted key such as `nav.layout`.
 * @returns {unknown} The value, undefined when absent.
 */
function lookup(catalogue, key) {
	let node = catalogue;
	for (const part of key.split('.')) {
		if (node === null || typeof node !== 'object' || !Object.hasOwn(node, part)) return undefined;
		node = node[part];
	}
	return node;
}

/**
 * Every leaf key of a catalogue, dotted, in file order.
 * @param {object} catalogue A locale catalogue.
 * @param {string} [prefix] The key of the object being walked.
 * @returns {string[]} The leaf keys; a plural object counts as one leaf.
 */
export function catalogueKeys(catalogue, prefix = '') {
	const keys = [];
	for (const [name, value] of Object.entries(catalogue)) {
		if (name.startsWith('_')) continue;
		const key = prefix ? `${prefix}.${name}` : name;
		if (value !== null && typeof value === 'object' && !Array.isArray(value) && !('other' in value))
			keys.push(...catalogueKeys(value, key));
		else keys.push(key);
	}
	return keys;
}

/**
 * The translator of one catalogue.
 * @param {string} locale The catalogue's locale code (plural and number rules).
 * @param {object} catalogue The parsed locale catalogue.
 * @param {Record<string, string>} names Placeholder name to product name (productNames).
 * @returns {{locale: string, t: (key: string, vars?: Record<string, string|number>) => string, list: (key: string) => string[], number: (value: number, options?: Intl.NumberFormatOptions) => string}}
 */
export function createTranslator(locale, catalogue, names) {
	const plural = new Intl.PluralRules(locale);
	const numbers = new Map();

	/**
	 * Format a number the locale's way.
	 * @param {number} value The number.
	 * @param {Intl.NumberFormatOptions} [options] Intl options.
	 * @returns {string} The formatted number.
	 */
	const number = (value, options = {}) => {
		const id = JSON.stringify(options);
		if (!numbers.has(id)) numbers.set(id, new Intl.NumberFormat(locale, options));
		return numbers.get(id).format(value);
	};

	/** A count in words, with a capital where the slot has one; a count the catalogue has no word for throws. */
	const inWords = (slot, count) => {
		const word = lookup(catalogue, NUMBER_WORDS)?.[count];
		if (typeof word !== 'string') throw new Error(`i18n: ${locale} has no word for ${count}`);
		return slot === 'Words' ? word[0].toLocaleUpperCase(locale) + word.slice(1) : word;
	};

	/**
	 * Translate a key, filling its slots.
	 * @param {string} key A dotted catalogue key.
	 * @param {Record<string, string|number>} [vars] Slot values; numbers are formatted for the locale.
	 * @returns {string} The text.
	 * @throws {Error} On a missing key, a non-text value or a slot without value.
	 */
	const t = (key, vars = {}) => {
		let value = lookup(catalogue, key);
		if (value !== null && typeof value === 'object' && !Array.isArray(value) && 'other' in value) {
			if (typeof vars.count !== 'number') throw new Error(`i18n: ${key} needs a numeric count`);
			value = value[plural.select(vars.count)] ?? value.other;
		}
		if (typeof value !== 'string') throw new Error(`i18n: ${locale} has no text at ${key}`);
		return fillProducts(value, names).replace(SLOT, (whole, name) => {
			if (COUNT_SLOTS.includes(name) && Object.hasOwn(vars, 'count'))
				return inWords(name, vars.count);
			if (!Object.hasOwn(vars, name)) throw new Error(`i18n: ${key} needs a value for ${whole}`);
			const v = vars[name];
			return typeof v === 'number' ? number(v) : String(v);
		});
	};

	/**
	 * Translate a key that holds a list of texts.
	 * @param {string} key A dotted catalogue key.
	 * @returns {string[]} The texts, product names filled.
	 * @throws {Error} When the key holds no list of texts.
	 */
	const list = (key) => {
		const value = lookup(catalogue, key);
		if (!Array.isArray(value) || value.some((v) => typeof v !== 'string'))
			throw new Error(`i18n: ${locale} has no list of texts at ${key}`);
		return value.map((text) => fillProducts(text, names));
	};

	return { locale, t, list, number };
}
