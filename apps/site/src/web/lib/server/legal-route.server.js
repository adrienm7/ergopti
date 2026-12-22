// apps/site/src/web/lib/server/legal-route.server.js

/** What the route of a legal page gives its component, the same in both languages. */

import { localisedPath } from '#site-seo/lib/config.js';
import { pageHead, seo } from './head.server.js';
import { LEGAL_REVIEWED, legalPage } from './legal.server.js';

const TRANSLATIONS = ['en', 'fr'];

/**
 * @param {'en'|'fr'} language The page's language.
 * @param {string} name One of LEGAL_PAGES.
 * @returns {object} The page, its head and the address of its other version.
 */
export function legalRoute(language, name) {
	const locale = (code) => seo.locales.find((entry) => entry.code === code);
	const neutral = `/legal/${name}`;
	const path = localisedPath(locale(language), neutral);
	const page = legalPage(language, name);
	const other = TRANSLATIONS.find((code) => code !== language);
	return {
		...page,
		language,
		draft: !LEGAL_REVIEWED,
		other: { language: other, route: localisedPath(locale(other), neutral) },
		head: pageHead({
			path,
			title: `${page.title} — ${seo.site_name}`,
			description: page.description,
			translations: TRANSLATIONS,
			noindex: !LEGAL_REVIEWED,
			language
		})
	};
}
