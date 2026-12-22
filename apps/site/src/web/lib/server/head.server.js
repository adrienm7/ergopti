// apps/site/src/web/lib/server/head.server.js

/**
 * ==============================================================================
 * MODULE: Page Head
 * DESCRIPTION:
 * The head tags of a page (title, description, canonical, sharing, structured
 * data), built by tools/site-seo from its one configuration.
 * ==============================================================================
 */

import seoConfig from '../../../../../../tools/site-seo/seo.config.json';
import { validateConfig } from '../../../../../../tools/site-seo/lib/config.js';
import { headTags } from '../../../../../../tools/site-seo/lib/head.js';

/** The validated SEO configuration, for the JSON-LD builders. */
export const seo = validateConfig(seoConfig);

/**
 * The head of a page written in English only.
 * @param {{path: string, title: string, description: string, jsonld?: object[]}} page The page.
 * @returns {string} HTML for svelte:head.
 */
export function pageHead(page) {
	return headTags(seo, { translations: ['en'], ...page });
}
