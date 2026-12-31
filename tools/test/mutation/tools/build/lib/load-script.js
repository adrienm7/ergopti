// tools/test/mutation/tools/build/lib/load-script.js

/**
 * ==============================================================================
 * MODULE: Build Script Loader
 * DESCRIPTION:
 * Runs one build script (tools, folder build) from the tree the test sits in, with its
 * modules, console and process replaced, and hands back its private functions.
 *
 * FEATURES & RATIONALE:
 * 1. A build script writes into the repository, and some run on import: only
 *    the modules a test passes exist, so a script never reaches the real files.
 * 2. The script runs in this realm, not in a vm context: deep equality holds and
 *    a mutation run still finds its active mutant in the real process.env.
 * 3. An ES module becomes a function body: its import and export statements are
 *    the only lines rewritten.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';

import planted from '../../../../lib/planted-paths.cjs';

const BUILD = path.resolve(import.meta.dirname, '../../../../../build');

/** The tools folder of the repository a loaded script believes it belongs to. */
export const FAKE_TOOLS = '/repo/tools';

/** The folder a loaded script believes it sits in. */
export const FAKE_BUILD = `${FAKE_TOOLS}/build`;

/**
 * Turns the module statements of a script into plain statements.
 * @param {string} source Script text, ES module or CommonJS.
 * @returns {string} A function body.
 */
function asFunctionBody(source) {
	return source
		.replace(/^#!.*$/m, '')
		.replace(
			/^import\s+([\w$]+|\{[^}]*\})\s+from\s+(['"][^'"]+['"]);?/gm,
			(_match, binding, specifier) =>
				binding.startsWith('{')
					? `const ${binding.replace(/\bas\b/g, ':')} = require(${specifier});`
					: `const ${binding} = __default(require(${specifier}));`
		)
		.replace(/^export\s+(?=(?:async\s+)?function\b|const\b)/gm, '')
		.replace(/\bawait\s+import\s*\(/g, 'require(')
		.replace(/\bimport\.meta\.url\b/g, '__metaUrl');
}

/**
 * Loads a build script.
 * @param {string} name File name.
 * @param {object} options
 * @param {Record<string, object>} options.modules Every module it may load, by specifier.
 * @param {string[]} [options.names] Private bindings to return.
 * @param {Record<string, unknown>} [options.globals] Globals to shadow, such as process.
 * @param {string} [options.dirname] The folder the script believes it sits in.
 * @returns {{module: object, names: Record<string, any>}}
 */
export function loadScript(
	name,
	{ modules, names = [], globals = {}, dirname = path.posix.dirname(`${FAKE_BUILD}/${name}`) }
) {
	const file = path.join(BUILD, name);
	const module = { exports: {} };
	const require = (specifier) => {
		if (planted.isPathReader(specifier))
			return planted.readerFor({ REPO_ROOT: path.dirname(FAKE_TOOLS), ...modules[specifier] });
		if (!Object.hasOwn(modules, specifier)) throw new Error(`unexpected module ${specifier}`);
		return modules[specifier];
	};
	const scope = {
		module,
		require,
		__default: (loaded) => loaded.default ?? loaded,
		__dirname: dirname,
		__metaUrl: `file://${dirname}/${path.posix.basename(name)}`,
		...globals
	};
	const body = `${asFunctionBody(fs.readFileSync(file, 'utf8'))}\nreturn { ${names.join(', ')} };`;
	// An inner function: a script may declare a name the outer one takes, __dirname first.
	const code = `'use strict'; return (() => {${body}\n})();`;
	const run = vm.compileFunction(code, Object.keys(scope), { filename: file });
	return { module, names: run(...Object.values(scope)) };
}

/**
 * A console that keeps what is printed.
 * @returns {{log: Function, error: Function, lines: string[]}} `lines` holds "log|error: text".
 */
export function fakeConsole() {
	const lines = [];
	return {
		lines,
		log: (text) => lines.push(`log: ${text}`),
		error: (text) => lines.push(`error: ${text}`)
	};
}

/**
 * An in-memory fs holding text files only: a read or a write outside UTF-8, or
 * of an unknown file, throws.
 * @param {Record<string, string>} files Content by absolute path.
 * @param {unknown[][]} [events] Where to list the changes, for a script that throws.
 * @returns {{readFileSync: Function, writeFileSync: Function, mkdirSync: Function,
 *   events: unknown[][], reads: string[]}} `events` lists the folders made and files written.
 */
export function fakeTextFs(files, events = []) {
	const reads = [];
	return {
		events,
		reads,
		readFileSync(file, encoding) {
			if (encoding !== 'utf8') throw new Error(`read of ${file} as ${encoding}`);
			if (!Object.hasOwn(files, file)) throw new Error(`no file ${file}`);
			reads.push(file);
			return files[file];
		},
		writeFileSync(file, content, encoding) {
			events.push(['write', file, content, encoding]);
		},
		mkdirSync(folder, options) {
			events.push(['mkdir', folder, options]);
		}
	};
}
