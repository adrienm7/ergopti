// tools/test/svelte-site/support/site-routes-loader.mjs

/**
 * ==============================================================================
 * MODULE: Site Server Module Loader
 * DESCRIPTION:
 * Imports one real server or route file of the site under Node, with chosen
 * imports replaced by test doubles.
 *
 * FEATURES & RATIONALE:
 * 1. The file on disk is what runs, so an instrumented (mutated) source is
 *    exercised as it is. Only the imports of that one file are replaced.
 * 2. Vite's import.meta.glob does not exist under Node: siteGlob() answers it
 *    from a table of virtual files, honouring the pattern and the options.
 * ==============================================================================
 */

import { registerHooks } from 'node:module';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import repoPaths from '../../../lib/repo-paths.cjs';

export const ROOT = repoPaths.REPO_ROOT;
export const WEB = repoPaths.rel('site');

const OUTSIDE = [
	['#manifest/', 'manifest'],
	['#site-seo/', `${repoPaths.rel('tools')}/site-seo`]
];

const doubles = new Map();
const loaded = new Map();
let serial = 0;

registerHooks({
	resolve(specifier, context, nextResolve) {
		const mocks = loaded.get(context.parentURL);
		if (mocks && Object.hasOwn(mocks, specifier)) {
			const url = `site-double:${++serial}`;
			doubles.set(url, mocks[specifier]);
			return { url, format: 'module', shortCircuit: true, importAttributes: {} };
		}
		// Vite accepts these targets above the site's package; Node refuses them.
		const outside = OUTSIDE.find(([prefix]) => specifier.startsWith(prefix));
		if (outside && context.parentURL?.includes(`/${WEB}/`)) {
			const [prefix, folder] = outside;
			const url = pathToFileURL(resolve(ROOT, folder, specifier.slice(prefix.length))).href;
			return { url, shortCircuit: true };
		}
		return nextResolve(specifier, context);
	},
	load(url, context, nextLoad) {
		if (doubles.has(url)) {
			const names = Object.keys(doubles.get(url));
			const lines = names.map((name, i) =>
				name === 'default'
					? `export default m.default;`
					: `const v${i} = m[${JSON.stringify(name)}]; export { v${i} as ${name} };`
			);
			const source = `const m = globalThis.__siteDoubles.get(${JSON.stringify(url)});\n${lines.join('\n')}`;
			return { format: 'module', source, shortCircuit: true };
		}
		const result = nextLoad(url, context);
		if (!loaded.has(url)) return result;
		const source = String(result.source).replaceAll('import.meta.glob(', 'globalThis.__siteGlob(');
		return { ...result, source };
	}
});
globalThis.__siteDoubles = doubles;

/**
 * Imports a fresh instance of a file of the site.
 * @param {string} path Path under the site's source.
 * @param {Record<string, object>} [mocks] Import specifier to the exports that replace it.
 * @returns {Promise<object>} The module.
 */
export async function loadSite(path, mocks = {}) {
	process.chdir(ROOT);
	const url = `${pathToFileURL(resolve(ROOT, WEB, path)).href}?instance=${++serial}`;
	loaded.set(url, mocks);
	return import(url);
}

/**
 * Makes import.meta.glob answer from virtual files, keyed as the module writes them.
 * @param {Record<string, unknown>} files Relative path to the file's default export.
 */
export function siteGlob(files) {
	globalThis.__siteGlob = (pattern, options = {}) => {
		const source = pattern
			.split('*')
			.map((part) => part.replace(/[.+?^${}()|[\]\\]/g, '\\$&'))
			.join('[^/]*');
		const match = new RegExp(`^${source}$`);
		return Object.fromEntries(
			Object.entries(files)
				.filter(([path]) => match.test(path))
				.map(([path, text]) => {
					const raw = options.query === '?raw' || !path.endsWith('.md');
					const value = raw && options.import === 'default' ? text : { default: text };
					return [path, options.eager ? value : async () => value];
				})
		);
	};
}

/**
 * The translator double: every text names its locale, key and values.
 * @param {Record<string, string[]>} [lists] What list() answers, by key.
 * @returns {object} The exports that replace '#lib/i18n/index.js'.
 */
export function i18nDouble(lists = {}) {
	return {
		translator: (locale) => ({
			t: (key, vars) => `${locale}:${key}${vars ? JSON.stringify(vars) : ''}`,
			list: (key) => lists[key] ?? [`${locale}:${key}`],
			number: (value) => `#${locale}:${value}`
		})
	};
}

/** The head double: the page's head is the argument pageHead received. */
export const headDouble = { pageHead: (page) => page, seo: { origin: 'https://example.test' } };

/**
 * The exports of '@sveltejs/kit' the routes use.
 */
export const kitDouble = {
	error: (status) => {
		throw Object.assign(new Error(`http ${status}`), { status });
	}
};
