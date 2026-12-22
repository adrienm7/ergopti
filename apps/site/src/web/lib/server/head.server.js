// apps/site/src/web/lib/server/head.server.js

/**
 * ==============================================================================
 * MODULE: Page Head
 * DESCRIPTION:
 * The head tags of a page (title, description, canonical, sharing, structured
 * data), built by the site-seo tool from its one configuration.
 * ==============================================================================
 */

import paths from '#manifest/paths.json' with { type: 'json' };
import products from '#manifest/products.json' with { type: 'json' };
import seoConfig from '#site-seo/seo.config.json';
import { validateConfig } from '#site-seo/lib/config.js';
import { headTags } from '#site-seo/lib/head.js';
import { organization, person, webPage, website } from '#site-seo/lib/jsonld.js';

/** The validated SEO configuration, for the JSON-LD builders. */
export const seo = validateConfig(seoConfig, { products, paths });

const LANGUAGE = 'en';

// The base path of this build, as vite.config.js reads it.
const BASE = process.env.BASE_PATH ?? '';
/** A copy of the site under a base path, such as the development site, stays out of search engines. */
const IS_COPY = BASE !== '';

/**
 * The head of a page, in English unless `language` says otherwise. Every page is a WebPage node;
 * the home page also defines the site, the project and its author, which the
 * other pages refer to.
 * @param {{path: string, title: string, description: string, modified?: string,
 *   language?: string, translations?: string[], noindex?: boolean, jsonld?: object[]}} page The
 *   page; `translations` lists its languages, `jsonld` holds the nodes it adds.
 * @returns {string} HTML for svelte:head.
 */
export function pageHead({ jsonld = [], language = LANGUAGE, noindex = false, ...page }) {
	const node = webPage(seo, {
		path: page.path,
		name: page.title,
		description: page.description,
		inLanguage: language,
		dateModified: page.modified
	});
	const site =
		page.path === '/'
			? [website(seo, { inLanguage: LANGUAGE }), organization(seo), person(seo)]
			: [];
	return headTags(seo, {
		translations: [LANGUAGE],
		...page,
		noindex: noindex || IS_COPY,
		jsonld: [node, ...site, ...jsonld]
	});
}
