// tools/mutation/modules/svelte-site/glob.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, import.meta.glob
 * DESCRIPTION:
 * Expands Vite's `import.meta.glob` for the Node hook and for the browser
 * bundle. Vite reads the arguments as literals at build time, and Stryker wraps
 * every literal in a runtime switch, so Vite's own plugin refuses an
 * instrumented file. Here each call becomes a table with one entry per value
 * the arguments can take (the original ones, and one per mutant inside them),
 * and the running code picks its entry: a mutated pattern or option really
 * changes what is loaded.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { ASSET, ROOT, aliased } from './paths.mjs';

const require = createRequire(import.meta.url);

/** The mutant switches inside instrumented source. */
const MUTANT_SWITCH = /stryMutAct_\w+\("(\d+)"\)/g;

/** Every node of a Babel tree, parents first. */
function* walk(node) {
	if (Array.isArray(node)) {
		for (const child of node) yield* walk(child);
	} else if (node && typeof node.type === 'string') {
		yield node;
		for (const [key, child] of Object.entries(node))
			if (child && typeof child === 'object' && key !== 'loc') yield* walk(child);
	}
}

/** Whether a node is `import.meta.glob(...)`. */
function isGlobCall(node) {
	return (
		node.type === 'CallExpression' &&
		node.callee.type === 'MemberExpression' &&
		node.callee.object.type === 'MetaProperty' &&
		node.callee.property.name === 'glob'
	);
}

/**
 * Evaluates the arguments of a call as they are under one mutant.
 * @param {string} source The source of the arguments.
 * @param {string | undefined} active The active mutant's id.
 * @returns {unknown[]} The arguments.
 */
function argumentsUnder(source, active) {
	const suffix = /stryMutAct_(\w+)/.exec(source)?.[1] ?? 'none';
	return new Function(`stryMutAct_${suffix}`, `stryCov_${suffix}`, `return [${source}\n];`)(
		(id) => id === active,
		() => true
	);
}

/** A glob as a regular expression over absolute POSIX paths, for the excluded patterns. */
function globExpression(pattern) {
	const body = pattern.replace(/\*\*\/|\*\*|\*|\?|[.+^${}()|[\]\\]/g, (token) => {
		if (token === '**/') return '(?:.*/)?';
		if (token === '**') return '.*';
		if (token === '*') return '[^/]*';
		return token === '?' ? '[^/]' : `\\${token}`;
	});
	return new RegExp(`^${body}$`);
}

/** The absolute form of one pattern, as Vite resolves it from the importing file. */
function absolutePattern(pattern, importer) {
	if (pattern.startsWith('**')) return pattern;
	if (pattern.startsWith('/')) return path.join(ROOT, pattern);
	if (/^\.\.?\//.test(pattern)) return path.resolve(path.dirname(importer), pattern);
	const target = aliased(pattern);
	if (target) return target;
	throw new Error(`Invalid glob: "${pattern}" (it must start with '/', './', '../' or an alias)`);
}

/**
 * The files a call matches, with the key Vite gives each.
 * @param {string | string[]} globs The patterns, `!` ones excluding.
 * @param {string} importer The absolute path of the calling file.
 * @returns {{key: string, file: string}[]} Sorted by path.
 */
function matches(globs, importer) {
	const patterns = [globs].flat();
	const kept = patterns.filter((pattern) => !pattern.startsWith('!'));
	const excluded = patterns
		.filter((pattern) => pattern.startsWith('!'))
		.map((pattern) => globExpression(absolutePattern(pattern.slice(1), importer)));
	const relative = kept.every((pattern) => /^\.\.?\//.test(pattern));
	const files = new Set(
		kept
			.flatMap((pattern) => fs.globSync(absolutePattern(pattern, importer), { cwd: ROOT }))
			// A pattern that starts with « ** » gives the names it finds from the root.
			.map((file) => path.resolve(ROOT, file))
	);
	return [...files]
		.filter((file) => fs.statSync(file).isFile())
		.filter(
			(file) =>
				!path
					.relative(ROOT, file)
					.split(path.sep)
					.some((part) => part[0] === '.')
		)
		.filter((file) => !excluded.some((expression) => expression.test(file)))
		.sort()
		.map((file) => {
			const from = relative ? path.dirname(importer) : ROOT;
			const address = path.relative(from, file).split(path.sep).join('/');
			if (!relative) return { key: `/${address}`, file };
			return { key: address.startsWith('.') ? address : `./${address}`, file };
		});
}

/** Whether a file can be imported with a query: a text needs `?raw` or `?url`. */
const isImportable = (file, query) =>
	/^\?(?:raw|url)\b/.test(query) ||
	ASSET.test(file) ||
	/\.(?:[cm]?js|ts|json|css|svelte)$/.test(file);

/** The query of an options object, with its `?`. */
function queryOf({ query = '' }) {
	const text = typeof query === 'string' ? query : new URLSearchParams(query).toString();
	return text && !text.startsWith('?') ? `?${text}` : text;
}

/**
 * Replaces every `import.meta.glob` call of a module.
 * @param {string} code The module, as JavaScript.
 * @param {string} importer Its absolute path.
 * @returns {{code: string, files: string[]}} The new code, and the files the
 *   globs match (a cached bundle is stale when that list changes).
 */
export function expandGlobs(code, importer) {
	if (!code.includes('import.meta.glob')) return { code, files: [] };
	const { parse } = require('@babel/parser');
	const calls = [...walk(parse(code, { sourceType: 'module' }).program)].filter(isGlobCall);
	const imports = [];
	const files = new Set();
	let result = code;
	const valueOf = ([globs, options = {}]) => {
		const query = queryOf(options);
		const entries = matches(globs, importer).map(({ key, file }) => {
			files.add(file);
			const from = JSON.stringify(file.split(path.sep).join('/') + query);
			if (!isImportable(file, query)) throw new Error(`No loader for ${key}${query}`);
			if (!options.eager) {
				const pick = options.import ? `.then((m) => m[${JSON.stringify(options.import)}])` : '';
				return `${JSON.stringify(key)}: () => import(${from})${pick}`;
			}
			const name = `__glob_${imports.length}`;
			imports.push(`import * as ${name} from ${from};`);
			const pick = options.import ? `[${JSON.stringify(options.import)}]` : '';
			return `${JSON.stringify(key)}: ${name}${pick}`;
		});
		return `({ ${entries.join(', ')} })`;
	};
	// From the last call to the first, so the earlier positions stay right.
	for (const { start, end, arguments: args } of calls.reverse()) {
		const source = args.length ? code.slice(args[0].start, args.at(-1).end) : '';
		const mutants = [...source.matchAll(MUTANT_SWITCH)].map((match) => match[1]);
		const table = new Map();
		for (const active of [undefined, ...mutants]) {
			const values = argumentsUnder(source, active);
			const id = JSON.stringify(values);
			if (table.has(id)) continue;
			let value;
			try {
				value = valueOf(values);
			} catch (error) {
				// Only a mutant may ask for what Vite refuses, and it then fails as it runs.
				if (active === undefined) throw error;
				value = `(() => { throw new Error(${JSON.stringify(error.message)}); })()`;
			}
			table.set(id, `${JSON.stringify(id)}: () => ${value}`);
		}
		const call = `({ ${[...table.values()].join(', ')} })[JSON.stringify([${source}\n])]()`;
		result = result.slice(0, start) + call + result.slice(end);
	}
	return { code: `${imports.join('\n')}\n${result}`, files: [...files].sort() };
}
