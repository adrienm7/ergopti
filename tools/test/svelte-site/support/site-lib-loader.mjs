// tools/test/svelte-site/support/site-lib-loader.mjs

/**
 * ==============================================================================
 * MODULE: Site Library Loader
 * DESCRIPTION:
 * Loads the real modules of the site's library under Node, and runs a test
 * file's cases one after the other.
 *
 * FEATURES & RATIONALE:
 * 1. Only what the site's build provides is stood in for: its import aliases,
 *    `?raw` and JSON imports, `$app/paths`, `$app/state`, `.svelte` files and
 *    Vite's import.meta.glob. Every module under test is the file on disk.
 * 2. A test may replace one collaborator of one module (mockImport).
 * 3. A case that rejects, or a rejection nobody handles, fails the file.
 * ==============================================================================
 */

import fs from 'node:fs';
import { registerHooks, stripTypeScriptTypes } from 'node:module';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import repoPaths from '../../../lib/repo-paths.cjs';
import { withGlob } from './site-vite-imports.mjs';

export const ROOT = repoPaths.REPO_ROOT;
export const LIB = repoPaths.abs('site.lib');
const HOTSTRINGS_WEB = `${pathToFileURL(repoPaths.abs('hotstrings_web', 'src')).href}/`;

const ALIASES = {
	'#manifest/': 'manifest/',
	'#layouts-registry/': `${repoPaths.rel('layouts.registry')}/`,
	'#hotstrings-catalogue/': `${repoPaths.rel('hotstrings')}/_generated/web/catalogue/`
};

const VIRTUAL = {
	'$app/paths': `export const resolve = (route) => globalThis.__app.resolve(route);`,
	'$app/state': `export const page = new Proxy({}, { get: (_, key) => globalThis.__app.page[key] });`
};

const mocks = [];

/**
 * Replaces one import of one module with a module written here.
 * @param {string} parentEnd The end of the importing file's path.
 * @param {string} specifier The import it writes.
 * @param {string} source The source served in its place.
 */
export function mockImport(parentEnd, specifier, source) {
	mocks.push({ parentEnd, specifier, source });
}

const virtualUrl = (source) => `site-virtual:${encodeURIComponent(source)}`;

registerHooks({
	resolve(specifier, context, nextResolve) {
		const parent = (context.parentURL ?? '').split('?')[0];
		const mock = mocks.findLast((m) => m.specifier === specifier && parent.endsWith(m.parentEnd));
		if (mock) return { url: virtualUrl(mock.source), shortCircuit: true };
		if (Object.hasOwn(VIRTUAL, specifier))
			return { url: virtualUrl(VIRTUAL[specifier]), shortCircuit: true };
		if (specifier === '@ergopti/hotstrings-web')
			return nextResolve(
				pathToFileURL(repoPaths.abs('hotstrings_web', 'src', 'web', 'index.ts')).href,
				context
			);
		for (const [prefix, folder] of Object.entries(ALIASES)) {
			if (!specifier.startsWith(prefix)) continue;
			const [file, query] = specifier.slice(prefix.length).split('?');
			const url = pathToFileURL(path.join(ROOT, folder, file)).href;
			return { url: query ? `${url}?${query}` : url, shortCircuit: true };
		}
		// The hotstring engine is TypeScript that names its own files `.js`.
		if (parent.startsWith(HOTSTRINGS_WEB) && /^\..*\.js$/.test(specifier)) {
			const source = new URL(specifier.replace(/js$/, 'ts'), parent);
			if (fs.existsSync(source)) return nextResolve(source.href, context);
		}
		return nextResolve(specifier, context);
	},
	load(url, context, nextLoad) {
		if (url.startsWith('site-virtual:'))
			return {
				format: context.importAttributes?.type === 'json' ? 'json' : 'module',
				source: decodeURIComponent(url.slice('site-virtual:'.length)),
				shortCircuit: true
			};
		if (!url.startsWith('file:')) return nextLoad(url, context);
		const [bare, query] = url.split('?');
		const file = fileURLToPath(bare);
		const read = () => fs.readFileSync(file, 'utf8');
		const serve = (source, format = 'module') => ({ format, source, shortCircuit: true });
		// Its parameter properties need a transform, which Node's own stripping refuses.
		if (file.endsWith('.ts')) return serve(stripTypeScriptTypes(read(), { mode: 'transform' }));
		if (query === 'raw') return serve(`export default ${JSON.stringify(read())};`);
		if (file.endsWith('.svelte'))
			return serve(`export default { component: ${JSON.stringify(path.basename(file))} };`);
		if (file.endsWith('.json'))
			return context.importAttributes?.type === 'json'
				? serve(read(), 'json')
				: serve(`export default ${read()};`);
		if (file === path.join(LIB, 'js/getVersions.js'))
			return serve(withGlob(read(), 'globalThis.__siteGlob'));
		return nextLoad(url, context);
	}
});

let fresh = 0;

/**
 * Imports a module of the site's library.
 * @param {string} file Its path below the site's library.
 * @param {{fresh?: boolean}} [options] `fresh` evaluates it again, with empty module state.
 * @returns {Promise<object>} Its namespace.
 */
export function load(file, options = {}) {
	const url = pathToFileURL(path.join(LIB, file)).href;
	return import(options.fresh ? `${url}?fresh=${++fresh}` : url);
}

const cases = [];

/**
 * Registers one case.
 * @param {string} name What it proves.
 * @param {() => unknown} body Its assertions; may be asynchronous.
 */
export function test(name, body) {
	cases.push({ name, body });
}

/**
 * Runs the registered cases in order and sets the exit code.
 * @param {string} label The test file's name.
 */
export async function run(label) {
	let failed = 0;
	let finished = false;
	process.on('unhandledRejection', (error) => {
		console.error('unhandled rejection:', error);
		process.exit(1);
	});
	// A case awaiting something that never settles must not end as a success.
	process.on('exit', () => {
		if (!finished) {
			console.error(`${label}: stopped before every case ran`);
			process.exitCode = 1;
		}
	});
	for (const { name, body } of cases) {
		try {
			await body();
		} catch (error) {
			failed += 1;
			console.error(`FAIL ${name}\n`, error);
		}
	}
	finished = true;
	if (failed || cases.length === 0) {
		console.error(`${label}: ${failed} of ${cases.length} failed`);
		process.exitCode = 1;
	} else console.log(`${label}: ${cases.length} passed`);
}
