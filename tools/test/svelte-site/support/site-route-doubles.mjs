// tools/test/svelte-site/support/site-route-doubles.mjs

/**
 * ==============================================================================
 * MODULE: Route Load Doubles
 * DESCRIPTION:
 * Loads one route file of the site with the head and the words replaced by
 * doubles that answer what they were given, and any other reader a test names.
 * ==============================================================================
 */

import path from 'node:path';
import products from '../../../lib/product/products.cjs';
import { kitDouble, loadSite } from './site-routes-loader.mjs';

export const PAGES = 'routes/(site)/[[lang=language]]';

const words = (language) => ({
	t: (key, vars) => `${language}:${key}${vars ? JSON.stringify(vars) : ''}`,
	list: (key) => [`${language}:${key}:1`, `${language}:${key}:2`],
	number: (value) => `#${value}`
});

/**
 * Loads a route file.
 * @param {string} path Under the site's source.
 * @param {Record<string, object>} [mocks] More doubles, by import specifier.
 * @returns {Promise<object>} Its module.
 */
export const loadRoute = (path, mocks = {}) =>
	loadSite(path, {
		'@sveltejs/kit': kitDouble,
		'#lib/server/head.server.js': {
			pageHead: (page) => page,
			seo: { origin: 'https://example.test', site_name: 'Site' }
		},
		'#lib/i18n/index.js': { translator: words },
		...mocks
	});

/**
 * The head a page with these words and this address must have.
 * @param {string|undefined} language The language of the address.
 * @param {string} path The address without a language.
 * @param {string} section The catalogue section of its title and description.
 * @returns {object} What pageHead was given.
 */
export const headOf = (language, path, section) => ({
	language,
	path,
	title: `${language}:${section}.title`,
	description: `${language}:${section}.description`
});

/** The address segment of the application's pages. */
export const APP_ROUTE = products.name('app', 'route');

/**
 * The specifier a route file writes to import another file of the site, both
 * named from the site's source folder.
 */
export const importOf = (from, target) => path.posix.relative(path.posix.dirname(from), target);
