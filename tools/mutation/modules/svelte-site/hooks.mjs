// tools/mutation/modules/svelte-site/hooks.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Node Module Hook
 * DESCRIPTION:
 * Lets Node import the site's own files: importing this module installs the
 * hook in the test's process. A module of the site is one instance per opened
 * site (`?site=<n>` in its address, handed on to what it imports), so two
 * tests of a file share neither its state nor their stubs.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { enableCompileCache, registerHooks } from 'node:module';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { HARNESS, KIT_ROUTING, KIT_ROUTING_FILE, SITE, inSite, splitQuery } from './paths.mjs';
import { CACHE, compileFile } from './compile.mjs';
import { envModule, specialFile, stubModule } from './stubs.mjs';

// Every mutant starts a new process: Playwright alone takes half a second to compile.
enableCompileCache(path.join(CACHE, 'v8'));

/** The opened sites by number: what openSite() sets up. */
export const sites = new Map();
/** The modules that are no file on the disk, by file address without its query. */
const virtual = new Map();
const APP = path.join(HARNESS, 'app') + path.sep;

/** The number of the site a module belongs to: 0 for a plain import from a test. */
const siteOf = (address) => new URLSearchParams(splitQuery(address ?? '')[1]).get('site') ?? '0';

/** The address of a file, in one site when the file has a state of its own there. */
function addressOf(file, query, site) {
	const parameters = new URLSearchParams(query);
	if ((inSite(file) || file.startsWith(APP)) && !file.endsWith('.json'))
		parameters.set('site', site);
	const text = parameters.toString().replace(/=(?=&|$)/g, '');
	return pathToFileURL(file).href + (text && `?${text}`);
}

/**
 * Adds a module that is no file on the disk, as if it stood in the site's folder.
 * @param {string} name Its file name.
 * @param {string} source Its source.
 * @param {string} site The site it belongs to.
 * @returns {string} Its address, to import.
 */
export function addVirtual(name, source, site) {
	const file = path.join(SITE, name);
	virtual.set(file, source);
	return addressOf(file, '', site);
}

/** Node's own resolution, with the endings that Vite tries and Node does not. */
function resolveFile(specifier, context, next) {
	const relative = /^(?:\.\.?)?\//.test(specifier);
	try {
		return next(specifier, context);
	} catch (error) {
		if (!relative || !['ERR_MODULE_NOT_FOUND', 'ERR_UNSUPPORTED_DIR_IMPORT'].includes(error.code))
			throw error;
		const names = [`${specifier}.js`, `${specifier}.ts`, `${specifier}/index.js`];
		for (const name of [specifier.replace(/\.js$/, '.ts'), ...names])
			try {
				return next(name, context);
			} catch {
				// The next ending is tried, and the first error stands when none answers.
			}
		throw error;
	}
}

/** The answer of the hook for a module it names itself. */
const answer = (url) => ({ url, format: 'module', importAttributes: {}, shortCircuit: true });

/** The stub that stands for an import a file of the site makes, if any. */
function stubbedKey(specifier, parent, stubs) {
	if (stubs.has(specifier)) return specifier;
	const [name, query] = splitQuery(specifier);
	if (!/^\.\.?\//.test(name)) return undefined;
	// A stubbed file may be one that only a build writes, so it is looked for by its path.
	const file = path.resolve(path.dirname(fileURLToPath(parent)), name) + query;
	return stubs.has(file) ? file : undefined;
}

/** Where the specifier of a module of a site leads, unless it is a stand-in or a stub. */
function resolveOnDisk(specifier, context, next, { site, id, fromSite }) {
	const [name, query] = splitQuery(specifier);
	const conditions = site.client ? [...context.conditions, 'browser'] : context.conditions;
	const special = fromSite ? specialFile(name) : undefined;
	const resolved = resolveFile(
		special ? pathToFileURL(special).href : name,
		{ ...context, conditions },
		next
	);
	if (!resolved.url.startsWith('file:')) return resolved;
	// The name may already carry a query when it is a whole address.
	const [url, own] = splitQuery(resolved.url);
	const file = fileURLToPath(url);
	if (fromSite && site.stubs.has(file + query)) return answer(site.stubAddress(file + query));
	return { ...resolved, url: addressOf(file, query || own, id), shortCircuit: true };
}

registerHooks({
	resolve(specifier, context, next) {
		const id = siteOf(context.parentURL);
		const site = sites.get(id);
		const [name] = splitQuery(specifier);
		if (!site || specifier.startsWith('node:')) return next(specifier, context);
		if (specifier === KIT_ROUTING) return next(pathToFileURL(KIT_ROUTING_FILE).href, context);

		if (name.startsWith('file:') && virtual.has(fileURLToPath(name))) return answer(specifier);

		const parent = context.parentURL ? splitQuery(context.parentURL)[0] : '';
		const fromSite = parent.startsWith('file:') && inSite(fileURLToPath(parent));
		const stubbed = fromSite ? stubbedKey(specifier, parent, site.stubs) : undefined;
		if (stubbed !== undefined) return answer(site.stubAddress(stubbed));
		const env = envModule(name, site.host.env);
		if (env !== undefined) return answer(addVirtual(`${name.replaceAll('/', '_')}.js`, env, id));
		return resolveOnDisk(specifier, context, next, { site, id, fromSite });
	},
	load(url, context, next) {
		if (!url.startsWith('file:')) return next(url, context);
		const [address, query] = splitQuery(url);
		const file = fileURLToPath(address);
		// An installed package runs as it is, but for the formats Node does not know.
		const installed = file.includes(`${path.sep}node_modules${path.sep}`);
		if (installed && !query && /\.(?:[cm]?js|json|node|wasm)$/.test(file))
			return next(url, context);
		if (inSite(file)) globalThis.__siteTrace?.(file);
		if (context.importAttributes?.type === 'json')
			return { format: 'json', source: fs.readFileSync(file, 'utf8'), shortCircuit: true };
		const client = sites.get(siteOf(url))?.client ?? false;
		const compiled = compileFile(file, query, { client, source: virtual.get(file) });
		if (!compiled) return next(url, context);
		return { format: 'module', source: compiled.code, shortCircuit: true };
	}
});

/**
 * Adds a stub as a module of a site.
 * @param {string} key The name it is resolved by.
 * @param {unknown} stub What stands for the module.
 * @param {string} site The site's number.
 * @returns {string} Its address.
 */
export function addStub(key, stub, site) {
	const table = `globalThis.__siteStubs[${JSON.stringify(site)}][${JSON.stringify(key)}]`;
	const { code, svelte } = stubModule(stub, table);
	const name = `stub_${key.replace(/[^\w]+/g, '_')}_${site}.${svelte ? 'svelte' : 'js'}`;
	return addVirtual(name, code, site);
}
