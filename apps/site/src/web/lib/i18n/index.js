// apps/site/src/web/lib/i18n/index.js

/**
 * ==============================================================================
 * MODULE: Site i18n — Catalogue Translator
 * DESCRIPTION:
 * Every word the site shows comes from one catalogue per locale,
 * `locales/<code>.json`, read through `t('section.key')`. Adding a language is
 * adding one file with the same keys here and in languages.js. The translation
 * rules live in core.js.
 * ==============================================================================
 */

import products from '#manifest/products.json' with { type: 'json' };
import { createTranslator, fillProducts, productNames, withFrenchSpaces } from './core.js';
import { DEFAULT_LANGUAGE } from './languages.js';
import en from './locales/en.json' with { type: 'json' };
import fr from './locales/fr.json' with { type: 'json' };

/** The catalogue of each locale the site is written in. */
const CATALOGUES = Object.freeze({ en, fr: withFrenchSpaces(fr) });

/** The regional rules of numbers and dates, matching each catalogue's spelling. */
const FORMATS = Object.freeze({ en: 'en-GB', fr: 'fr-FR' });

const NAMES = Object.freeze(productNames(products));

/**
 * A text of a data file with its product placeholders filled.
 * @param {string} text Such as « {@app} runs on Linux ».
 * @returns {string} The text with the current names.
 */
export function fillNames(text) {
	return fillProducts(text, NAMES);
}

/**
 * The translator of one locale.
 * @param {string} [locale] A code of LOCALES; the default locale when omitted.
 * @returns {ReturnType<typeof createTranslator>} Its `t`, `list` and `number`.
 * @throws {Error} On a locale the site has no catalogue for.
 */
export function translator(locale = DEFAULT_LANGUAGE) {
	if (!Object.hasOwn(CATALOGUES, locale))
		throw new Error(`i18n: no catalogue for locale ${locale}`);
	return createTranslator(FORMATS[locale], CATALOGUES[locale], NAMES);
}
