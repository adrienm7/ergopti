// tools/test/svelte-site/support/site-vite-imports.mjs

/**
 * ==============================================================================
 * MODULE: Site Imports As Vite Reads Them
 * DESCRIPTION:
 * The imports of the site that Node refuses and its bundler accepts: package
 * aliases that leave the site's folder, JSON without an attribute, and ?raw.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import repoPaths from '../../../lib/repo-paths.cjs';

const WEB = repoPaths.rel('site');
const OUTSIDE = [
	['#manifest/', 'manifest'],
	['#site-seo/', `${repoPaths.rel('tools')}/site-seo`],
	['#layouts-registry/', repoPaths.rel('layouts.registry')]
];
const RAW = '?raw';

/**
 * A module as it stands on the disk, told what `import.meta.glob` answers. Its own
 * text is left whole: the coverage of a source knows it by its words.
 * @param {string|Buffer} source The text of the module.
 * @param {string} glob The expression of the function that answers.
 * @returns {string} The text to run.
 */
export const withGlob = (source, glob) =>
	`import.meta.glob = (...given) => ${glob}(...given);\n${source}`;

/**
 * Resolves an alias of the site that points outside its package.
 * @param {string} specifier What the file imports.
 * @param {string|undefined} parent The URL of the importing file.
 * @returns {{url: string, shortCircuit: boolean}|undefined} Nothing for any other import.
 */
export function resolveOutside(specifier, parent) {
	const outside = OUTSIDE.find(([prefix]) => specifier.startsWith(prefix));
	if (!outside || !parent?.includes(`/${WEB}/`)) return undefined;
	const [prefix, folder] = outside;
	const [file, query] = specifier.slice(prefix.length).split('?');
	const url = pathToFileURL(resolve(repoPaths.REPO_ROOT, folder, file)).href;
	return { url: query ? `${url}?${query}` : url, shortCircuit: true };
}

/**
 * The module of a ?raw or JSON file.
 * @param {string} url The resolved URL.
 * @param {object} context The load hook's context.
 * @returns {object|undefined} Nothing for any other file.
 */
export function loadAsset(url, context) {
	if (!url.startsWith('file:')) return undefined;
	const module = (source) => ({ format: 'module', source, shortCircuit: true });
	if (url.endsWith(RAW)) {
		const text = readFileSync(fileURLToPath(url.slice(0, -RAW.length)), 'utf8');
		return module(`export default ${JSON.stringify(text)};`);
	}
	if (!url.endsWith('.json') || context.importAttributes?.type) return undefined;
	return module(`export default ${readFileSync(fileURLToPath(url), 'utf8')};`);
}
