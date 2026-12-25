// tools/test/svelte-site/support/mutation-site-server-loader.mjs

/**
 * ==============================================================================
 * MODULE: Site Server Module Loader
 * DESCRIPTION:
 * Loads the real files of the site's lib/server in Node: a test names
 * the collaborators it replaces and the files a glob import finds.
 *
 * FEATURES & RATIONALE:
 * 1. Only the imports the server folder makes are replaced; a replaced module
 *    never reaches the test's own imports.
 * 2. Every load is a fresh instance, so module-level reads run again.
 * ==============================================================================
 */

import { registerHooks } from 'node:module';
import { pathToFileURL } from 'node:url';
import repoPaths from '../../../lib/repo-paths.cjs';
import { loadAsset, resolveOutside } from './site-vite-imports.mjs';

const SERVER_FOLDER = `/${repoPaths.rel('site.lib')}/server/`;
const SCHEME = 'site-fake:';
const SOURCES = pathToFileURL(`${repoPaths.abs('site.lib', 'server')}/`);

/** The replacements of each instance, by its number. */
const instances = new Map();
let loaded = 0;

globalThis.__siteFakes = instances;

registerHooks({
	resolve(specifier, context, nextResolve) {
		const parent = context.parentURL ? new URL(context.parentURL) : null;
		if (parent?.pathname.includes(SERVER_FOLDER)) {
			const instance = parent.searchParams.get('instance');
			if (instances.get(instance)?.fakes.has(specifier))
				return {
					url: `${SCHEME}${instance}/${encodeURIComponent(specifier)}`,
					shortCircuit: true
				};
		}
		return resolveOutside(specifier, context.parentURL) ?? nextResolve(specifier, context);
	},
	load(url, context, nextLoad) {
		if (url.startsWith(SCHEME)) {
			const [instance, encoded] = url.slice(SCHEME.length).split('/');
			const specifier = decodeURIComponent(encoded);
			const names = Object.keys(instances.get(instance).fakes.get(specifier)).filter(
				(name) => name !== 'default'
			);
			const read = `globalThis.__siteFakes.get('${instance}').fakes.get(${JSON.stringify(specifier)})`;
			const source = [
				`const fake = ${read};`,
				'export default fake.default;',
				...names.map((name) => `export const ${name} = fake.${name};`)
			].join('\n');
			return { format: 'module', source, shortCircuit: true };
		}
		const asset = loadAsset(url, context);
		if (asset) return asset;
		const result = nextLoad(url, context);
		const parsed = new URL(url);
		const instance = parsed.searchParams.get('instance');
		if (!parsed.pathname.includes(SERVER_FOLDER) || instance === null) return result;
		const source = String(result.source).replaceAll(
			'import.meta.glob(',
			`globalThis.__siteFakes.get('${instance}').glob(`
		);
		return { ...result, source };
	}
});

/**
 * A glob import as the site's bundler resolves it, over files given by the test.
 * @param {Object<string, Object<string, {raw: string, value: unknown}>>} patterns By pattern,
 *   then by file path: the file's text and what its module exports by default.
 * @returns {(pattern: string, options?: object) => object} What stands for import.meta.glob.
 */
export function globOf(patterns) {
	return (pattern, options = {}) => {
		if (!Object.hasOwn(patterns, pattern)) return {};
		return Object.fromEntries(
			Object.entries(patterns[pattern]).map(([file, { raw, value }]) => {
				const module = { default: options.query === '?raw' ? raw : value };
				const result = options.import === 'default' ? module.default : module;
				return [file, options.eager === true ? result : () => Promise.resolve(result)];
			})
		);
	};
}

/**
 * Load one server file afresh.
 * @param {string} file Its name under lib/server.
 * @param {Object<string, object>} [fakes] By import specifier, the exports that stand for it.
 * @param {Function} [glob] What stands for import.meta.glob.
 * @returns {Promise<object>} The module.
 */
export async function loadServerModule(file, fakes = {}, glob = globOf({})) {
	const instance = String(++loaded);
	instances.set(instance, { fakes: new Map(Object.entries(fakes)), glob });
	return import(`${new URL(file, SOURCES).href}?instance=${instance}`);
}
