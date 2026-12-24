// tools/mutation/modules/svelte-site/bundle.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Browser Bundle
 * DESCRIPTION:
 * Builds, with the site's own bundler, the page that mounts one component or
 * runs some page scripts.
 *
 * FEATURES & RATIONALE:
 * 1. A bundle is kept with the hash of every file it was made from and is used
 *    again only while each of them still has it. All the mutants of a run share
 *    the instrumented sources, so they share one build; any edit makes a new one.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import {
	HARNESS,
	KIT_ROUTING,
	KIT_ROUTING_FILE,
	ROOT,
	SITE,
	inSite,
	siteFile,
	splitQuery
} from './paths.mjs';
import { cacheFile, compileFile, sha, writeCache } from './compile.mjs';
import { envModule, specialFile, stubModule } from './stubs.mjs';

const ENTRY = path.join(SITE, 'mutation_entry.js');
const WRAPPER = path.join(SITE, 'mutation_wrapper.svelte');
const TEXT = /\.(?:js|css|json|svg)$/;

/** The hash of a file, or null when it is gone. */
const hashOf = (file) => (fs.existsSync(file) ? sha(fs.readFileSync(file)) : null);

/** The files the globs of a module match now. */
const globbed = (file, source) => compileFile(file, '', { client: true, source })?.files ?? [];

/** The entry: the in-page runtime first, then the page's modules in order. */
function entrySource({ component, modules }) {
	const lines = [`import ${JSON.stringify(path.join(HARNESS, 'app', 'page.svelte.js'))};`];
	if (component) lines.push(`import Component from ${JSON.stringify(component)};`);
	modules.forEach((name, index) =>
		lines.push(`import * as module${index} from ${JSON.stringify(siteFile(name))};`)
	);
	const table = modules.map((name, index) => `${JSON.stringify(name)}: module${index}`);
	lines.push(`__site.component = ${component ? 'Component' : 'null'};`);
	lines.push(`__site.modules = { ${table.join(', ')} };`);
	return lines.join('\n');
}

/** The plugin that answers for what Vite alone would not know, as hooks.mjs does for Node. */
function sitePlugin({ virtual, stubs, env, globs }) {
	const stubAddress = (key) => {
		const { code, svelte } = stubModule(stubs.get(key), null);
		const name = `stub_${key.replace(/[^\w]+/g, '_')}.${svelte ? 'svelte' : 'js'}`;
		virtual.set(path.join(SITE, name), code);
		return path.join(SITE, name);
	};
	return {
		name: 'svelte-site-mutation',
		enforce: 'pre',
		async resolveId(specifier, importer, options) {
			const [name, query] = splitQuery(specifier);
			if (virtual.has(name)) return specifier;
			if (specifier === KIT_ROUTING) return KIT_ROUTING_FILE;
			const parent = importer ? splitQuery(importer)[0] : '';
			if (!inSite(parent)) return null;
			if (stubs.has(specifier)) return stubAddress(specifier);
			const beside = /^\.\.?\//.test(name) && path.resolve(path.dirname(parent), name) + query;
			if (beside && stubs.has(beside)) return stubAddress(beside);
			const variables = envModule(name, env);
			if (variables !== undefined) {
				const file = path.join(SITE, `${name.replace(/[^\w]+/g, '_')}.js`);
				virtual.set(file, variables);
				return file;
			}
			const target = specialFile(name) ?? name;
			const resolved = await this.resolve(target + query, importer, { ...options, skipSelf: true });
			if (resolved && stubs.has(resolved.id)) return stubAddress(resolved.id);
			return resolved;
		},
		load(id) {
			const [file, query] = splitQuery(id);
			if (!path.isAbsolute(file)) return null;
			const own = virtual.has(file) || query || !/\.(?:json|css|ts)$/.test(file);
			if (!own || (file.includes('/node_modules/') && /\.[cm]?js$/.test(file))) return null;
			const compiled = compileFile(file, query, { client: true, source: virtual.get(file) });
			if (!compiled) return null;
			if (compiled.files.length) globs[file] = compiled.files;
			return { code: compiled.code, moduleType: 'js' };
		}
	};
}

/** Runs Vite. */
async function build({ component, modules, stubs, env }) {
	const { build: viteBuild } = await import('vite');
	const wrapped = component !== undefined && typeof component !== 'string';
	const entry = { component: wrapped ? WRAPPER : component && siteFile(component), modules };
	const virtual = new Map([[ENTRY, entrySource(entry)]]);
	if (wrapped) virtual.set(WRAPPER, component.source);
	const globs = {};
	const inputs = new Set();
	const { output } = await viteBuild({
		configFile: false,
		root: ROOT,
		base: '/@bundle/',
		publicDir: false,
		logLevel: 'error',
		plugins: [
			sitePlugin({ virtual, stubs, env, globs }),
			{
				name: 'svelte-site-mutation-inputs',
				buildEnd() {
					for (const id of this.getModuleIds()) {
						const [file] = splitQuery(id);
						if (path.isAbsolute(file) && !virtual.has(file)) inputs.add(file);
					}
				}
			}
		],
		build: {
			write: false,
			minify: false,
			target: 'esnext',
			modulePreload: false,
			cssCodeSplit: false,
			reportCompressedSize: false,
			chunkSizeWarningLimit: Infinity,
			rolldownOptions: {
				input: { entry: ENTRY },
				output: {
					format: 'es',
					entryFileNames: '[name].js',
					assetFileNames: '[name]-[hash][extname]'
				}
			}
		}
	});
	const files = Object.fromEntries(
		output.map((item) => {
			const content = Buffer.from(item.type === 'chunk' ? item.code : item.source);
			const encoding = TEXT.test(item.fileName) ? 'utf8' : 'base64';
			return [item.fileName, { encoding, content: content.toString(encoding) }];
		})
	);
	const relative = (file) => path.relative(ROOT, file);
	const kept = [...inputs].filter(
		(file) => !file.includes('/node_modules/') && fs.existsSync(file)
	);
	return {
		inputs: Object.fromEntries(kept.map((file) => [relative(file), hashOf(file)])),
		globs: Object.fromEntries(
			Object.entries(globs)
				.filter(([file]) => !virtual.has(file))
				.map(([file, list]) => [relative(file), list.map(relative)])
		),
		files
	};
}

/** Whether a kept bundle was made from the files as they are. */
function isCurrent({ inputs, globs }) {
	return (
		Object.entries(inputs).every(([file, hash]) => hashOf(path.join(ROOT, file)) === hash) &&
		Object.entries(globs).every(
			([file, list]) =>
				JSON.stringify(globbed(path.join(ROOT, file)).map((name) => path.relative(ROOT, name))) ===
				JSON.stringify(list)
		)
	);
}

/**
 * The files of a page's bundle.
 * @param {object} request What the page runs.
 * @param {string | {source: string}} [request.component] The component it mounts.
 * @param {string[]} request.modules The modules it runs, as paths of the site.
 * @param {Map<string, unknown>} request.stubs From namedStubs().
 * @param {Record<string, string>} request.env The variables of `$env`.
 * @returns {Promise<Record<string, {encoding: string, content: string}>>} By file name: `entry.js`
 *   and what it loads.
 */
export async function bundle(request) {
	const { component, modules, stubs, env } = request;
	const key = JSON.stringify([
		component ?? null,
		modules,
		env,
		[...stubs].map(([name, stub]) => [path.relative(ROOT, name), stubModule(stub, null)])
	]);
	const cached = cacheFile('bundle', key);
	let kept = fs.existsSync(cached) ? JSON.parse(fs.readFileSync(cached, 'utf8')) : undefined;
	if (!kept || !isCurrent(kept)) {
		kept = await build(request);
		writeCache(cached, JSON.stringify(kept));
	}
	for (const file of Object.keys(kept.inputs)) {
		const absolute = path.join(ROOT, file);
		if (inSite(absolute)) globalThis.__siteTrace?.(absolute);
	}
	return kept.files;
}
