// apps/site/src/web/lib/server/packages.server.js

/**
 * ==============================================================================
 * MODULE: Packages
 * DESCRIPTION:
 * The packages of the content model in the language of a page: their
 * description and their README, which each package holds in every language.
 * ==============================================================================
 */

import { withFrenchSpaces } from '../i18n/core.js';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { content } from './data.server.js';

/** The words of a README's first paragraph: a card and a page's description hold no Markdown. */
const plain = (markdown) => markdown.replace(/\[([^\]]*)\]\([^)]*\)/g, '$1').replace(/[`*]/g, '');

/**
 * Every package.
 * @param {string|undefined} lang The language of the page's address, none for the default one.
 * @returns {object[]} The packages, `description` and `sections` in that language.
 */
export function packagesIn(lang) {
	if (lang === undefined || lang === DEFAULT_LANGUAGE)
		return content.packages.map((entry) => ({ ...entry, sections: entry.readme.sections }));
	return content.packages.map((entry) => {
		const { description, sections } = entry.translations[lang];
		return { ...entry, description: withFrenchSpaces(plain(description)), sections };
	});
}
