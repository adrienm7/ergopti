// tools/mutation/modules/svelte-site/app/paths.js

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, $app/paths
 * DESCRIPTION:
 * Addresses as the browser build writes them, from the base the test sets.
 * Routes are filled by SvelteKit's own function. The prerendered pages prefix
 * the same addresses with the page's relative depth, which this leaves out.
 * ==============================================================================
 */

import { resolve_route } from '../../../../../node_modules/@sveltejs/kit/src/utils/routing.js';
import { hostOf } from './host.js';

export const base = hostOf(import.meta.url).base;
export const assets = '';

/**
 * The address of a file of the public folder.
 * @param {string} file Its path, with or without the leading slash.
 * @returns {string} The address.
 */
export const asset = (file) => `${base}/${file.replace(/^\//, '')}`;

/**
 * The address of a route or a pathname.
 * @param {string} id A route id, which starts with a slash, or a pathname.
 * @param {Record<string, string>} [params] The parameters of the route.
 * @returns {string} The address.
 */
export function resolve(id, params) {
	if (id[0] !== '/') return `${base}/${id}`;
	if (id.includes('[') && !params) throw new Error(`Missing parameters for route ${id}`);
	return base + resolve_route(id, params ?? {});
}
