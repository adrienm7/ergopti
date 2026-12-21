// apps/site/src/web/lib/i18n/index.js

/**
 * ==============================================================================
 * MODULE: Site i18n — Catalogue Translator
 * DESCRIPTION:
 * Every word the site shows comes from one catalogue per locale,
 * `locales/<code>.json`, read through `t('section.key')`. French is the only
 * locale written today; translating the site is adding one file with the same
 * keys and listing it in CATALOGUES. The translation rules live in core.js.
 * ==============================================================================
 */

import products from '#manifest/products.json' with { type: 'json' };
import { createTranslator, productNames } from './core.js';
import fr from './locales/fr.json' with { type: 'json' };

/** The catalogue of each locale the site is written in, the default first. */
const CATALOGUES = Object.freeze({ fr });

/** The locales the site is written in, the first one the default. */
export const LOCALES = Object.freeze(Object.keys(CATALOGUES));

/** The default locale: the one the site is written in first. */
export const DEFAULT_LOCALE = LOCALES[0];

const NAMES = Object.freeze(productNames(products));

/**
 * The translator of one locale.
 * @param {string} [locale] A code of LOCALES; the default locale when omitted.
 * @returns {ReturnType<typeof createTranslator>} Its `t`, `list` and `number`.
 * @throws {Error} On a locale the site has no catalogue for.
 */
export function translator(locale = DEFAULT_LOCALE) {
	if (!Object.hasOwn(CATALOGUES, locale))
		throw new Error(`i18n: no catalogue for locale ${locale}`);
	return createTranslator(locale, CATALOGUES[locale], NAMES);
}
