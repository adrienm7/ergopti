// tools/test/svelte-site/support/site-page-doubles.mjs

/**
 * ==============================================================================
 * MODULE: Site Page Doubles
 * DESCRIPTION:
 * The doubles and expected shapes shared by the tests of the site's page loads.
 * ==============================================================================
 */

import { headDouble, i18nDouble, kitDouble } from './site-routes-loader.mjs';

/** The page module of a localised route. */
export const at = (path) => `routes/(site)/[[lang=language]]/${path}+page.server.js`;
/** The doubles most routes take. */
export const head = { '#lib/server/head.server.js': headDouble };
export const i18n = { '#lib/i18n/index.js': i18nDouble() };
export const kit = { '@sveltejs/kit': kitDouble };
export const base = { ...head, ...i18n };

/** A call recorder whose answer names the call. */
export const call =
	(name) =>
	(...args) => ({ name, args });

/** The head a page without extra fields builds. */
export const plainHead = (lang, path, key) => ({
	language: lang,
	path,
	title: `${lang}:${key}.title`,
	description: `${lang}:${key}.description`
});

/** Two hotstring families: one French with sections, one without a language. */
export const families = [
	{
		id: 'one',
		lang: 'fr',
		count: 3,
		category: 'c',
		sections: [
			{
				id: 's',
				label: 'Lieux: idf = x',
				labelEn: 'Places: idf★ = y',
				entries: [
					['a', 'b'],
					['c', 'd']
				]
			},
			{ id: 't', label: 'A:b', labelEn: 'A: b\nc', entries: [['e', 'f']] }
		]
	},
	{ id: 'two', lang: null, count: 1004, sections: [{ entries: [['g', 'h']] }] }
];
export const catalogue = {
	'#lib/server/hotstring-catalogue.server.js': { hotstringFamilies: () => families }
};
