// tools/mutation/modules/svelte-site/compile.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Compiler
 * DESCRIPTION:
 * Turns one file of the site into the JavaScript that Vite would serve for it:
 * components and runes modules through the Svelte compiler, `?raw`, `?url`,
 * images, JSON and stylesheets. The Node hook and the browser bundle share it.
 *
 * FEATURES & RATIONALE:
 * 1. The source is always read from the disk, and a compiled result is kept
 *    under the hash of that source: every mutant of an instrumented file shares
 *    one compilation (the mutant is switched on at run time), and an edit can
 *    never be answered with the previous result.
 * ==============================================================================
 */

import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { ASSET, HARNESS, ROOT, fileAddress } from './paths.mjs';
import { expandGlobs } from './glob.mjs';

const require = createRequire(import.meta.url);

/** Compiled results. node_modules is shared with the Stryker sandboxes, so they are too. */
export const CACHE = path.join(ROOT, 'node_modules', '.cache', 'svelte-site-mutation');

/** The class Svelte scopes a component's styles with, as this harness names it. */
export const SCOPE_CLASS = /\bsvelte-[0-9a-f]{8}\b/g;

const sha = (text) => crypto.createHash('sha256').update(text).digest('hex');

/** What every cached result depends on beside its source: this harness and its compilers. */
const TOOLS = sha(
	[
		...fs
			.globSync('**/*.{js,mjs}', { cwd: HARNESS })
			.sort()
			.map((name) => path.join(HARNESS, name)),
		...['svelte', 'typescript', 'vite'].map((name) =>
			path.join(ROOT, 'node_modules', name, 'package.json')
		)
	]
		.map((file) => fs.readFileSync(file, 'utf8'))
		.join('\0')
);

/**
 * The hash of some text.
 * @param {string | Buffer} text The content.
 * @returns {string} Its SHA-256, in hexadecimal.
 */
export { sha };

/**
 * The cache file of a key.
 * @param {string[]} parts What the result depends on, beside the harness and its compilers.
 * @returns {string} An absolute path.
 */
export function cacheFile(...parts) {
	const name = sha([TOOLS, ...parts].join('\0'));
	return path.join(CACHE, name.slice(0, 2), name);
}

/**
 * Writes a cache file at once, so a parallel run never reads half of it.
 * @param {string} file A path from cacheFile().
 * @param {string} content What it holds.
 */
export function writeCache(file, content) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	const draft = `${file}.${process.pid}.${crypto.randomUUID()}`;
	fs.writeFileSync(draft, content);
	fs.renameSync(draft, file);
}

/** Runs the Svelte compiler on a component or a runes module. */
function compileSvelte(source, file, client) {
	const generate = client ? 'client' : 'server';
	const filename = path.relative(ROOT, file).split(path.sep).join('/');
	const cached = cacheFile('svelte', generate, filename, source);
	if (fs.existsSync(cached)) return fs.readFileSync(cached, 'utf8');
	const { compile, compileModule } = require('svelte/compiler');
	const options = { filename, generate, dev: false };
	const { js } = file.endsWith('.svelte')
		? // The image optimiser only adds sizes and formats: the plain image stands for it.
			compile(source.replace(/<(\/?)enhanced:img\b/g, '<$1img'), {
				...options,
				css: client ? 'injected' : 'external',
				cssHash: ({ filename: name }) => `svelte-${sha(name).slice(0, 8)}`
			})
		: compileModule(source, options);
	writeCache(cached, js.code);
	return js.code;
}

/** Leaves the types out of a TypeScript module; Node refuses parameter properties. */
function compileTypes(source) {
	const cached = cacheFile('types', source);
	if (fs.existsSync(cached)) return fs.readFileSync(cached, 'utf8');
	const { transpileModule, ModuleKind, ScriptTarget } = require('typescript');
	const { outputText } = transpileModule(source, {
		compilerOptions: { module: ModuleKind.ESNext, target: ScriptTarget.ESNext }
	});
	writeCache(cached, outputText);
	return outputText;
}

/** A JSON file as Vite serves it: a default export, and one per key that can be a name. */
function jsonModule(text) {
	const value = JSON.parse(text);
	const names =
		value && typeof value === 'object' && !Array.isArray(value)
			? Object.keys(value).filter((key) => /^[A-Za-z_$][\w$]*$/.test(key))
			: [];
	const kept = names.filter((name) => {
		try {
			return Boolean(new Function(`'use strict'; let ${name};`)) && name !== 'await';
		} catch {
			return false;
		}
	});
	return [
		`const value = JSON.parse(${JSON.stringify(text)});`,
		'export default value;',
		...kept.map((name) => `export const ${name} = value.${name};`)
	].join('\n');
}

/**
 * The JavaScript Vite would serve for a file.
 * @param {string} file Its absolute path.
 * @param {string} query The query it is imported with, or ''.
 * @param {{client: boolean, source?: string}} options `client` compiles for a
 *   browser. `source` stands for a file that is not on the disk.
 * @returns {{code: string, files: string[]} | null} The module and the files its
 *   globs match, or null for a file that runs as it is.
 */
export function compileFile(file, query, { client, source }) {
	const read = () => source ?? fs.readFileSync(file, 'utf8');
	const parameters = new URLSearchParams(query);
	const plain = (code) => ({ code, files: [] });
	if (parameters.has('raw')) return plain(`export default ${JSON.stringify(read())};`);
	if (parameters.has('url') || ASSET.test(file)) {
		if (!fs.existsSync(file)) throw new Error(`No file ${file}`);
		return plain(`export default ${JSON.stringify(fileAddress(file))};`);
	}
	if (file.endsWith('.json')) return plain(jsonModule(read()));
	if (file.endsWith('.css')) return plain('export default "";');
	if (/\.svelte(?:\.js)?$/.test(file))
		return expandGlobs(compileSvelte(read(), file, client), file);
	if (file.endsWith('.ts')) return plain(compileTypes(read()));
	if (source !== undefined) return expandGlobs(source, file);
	if (/\.m?js$/.test(file)) {
		const code = read();
		if (code.includes('import.meta.glob')) return expandGlobs(code, file);
	}
	return null;
}
