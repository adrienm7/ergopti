// tools/test/mutation/tools/build/lib/load-module.js

/**
 * ==============================================================================
 * MODULE: In-Memory Loader For The Build Tool Mutation Suites
 * DESCRIPTION:
 * Runs a {tools.build} source in this realm with a fake require, process and
 * console, so a test drives it without touching the repository, the network or
 * a child process. The in-memory filesystem is the only one the tool sees.
 * ==============================================================================
 */

import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import process from 'node:process';
import vm from 'node:vm';

const BUILD_DIR = path.resolve(import.meta.dirname, '../../../../../build');

/** Thrown by the fake process.exit so the tool stops where it asked to. */
export class Exit extends Error {
	/** @param {number} code Exit code. */
	constructor(code) {
		super(`exit ${code}`);
		this.code = code;
	}
}

/**
 * A filesystem held in a map, recording every write and directory call.
 * @param {Object<string, string|Buffer>} files Absolute path to content.
 * @returns {object} The subset of node:fs the tools use.
 */
export function memoryFs(files = {}) {
	const store = new Map(Object.entries(files));
	const dirs = new Map();
	const calls = { writes: [], mkdirs: [], removed: [], reads: [] };
	return {
		store,
		dirs,
		calls,
		existsSync: (file) => store.has(file) || dirs.has(file),
		readFileSync(file, encoding) {
			calls.reads.push(file);
			if (!store.has(file)) throw new Error(`ENOENT ${file}`);
			const bytes = Buffer.from(store.get(file));
			return encoding ? bytes.toString(encoding) : bytes;
		},
		readdirSync(dir) {
			if (!dirs.has(dir)) throw new Error(`ENOENT ${dir}`);
			return [...dirs.get(dir)];
		},
		writeFileSync(file, data, encoding) {
			calls.writes.push({ file, data, encoding });
			store.set(file, data);
		},
		mkdirSync: (dir, options) => calls.mkdirs.push({ dir, options }),
		mkdtempSync: (prefix) => `${prefix}XXXX`,
		rmSync: (target, options) => calls.removed.push({ target, options })
	};
}

/**
 * Loads one tool.
 * @param {string} name File name in {tools.build}.
 * @param {object} [options] Fakes.
 * @param {Object<string, object>} [options.modules] require id to replacement.
 * @param {string[]} [options.argv] process.argv.
 * @param {boolean} [options.main] Whether the tool is the entry point.
 * @param {string[]} [options.expose] Top-level functions to expose.
 * @param {string[]} [options.exposeLate] Top-level constants to expose.
 * @param {object} [options.math] Replacement for Math.
 * @param {object} [options.hrtime] Replacement for process.hrtime.
 * @param {object} [options.atomics] Replacement for Atomics.
 * @returns {{exports: object, internals: object, out: string[], err: string[],
 *   process: object, exit: number|undefined}} The loaded tool and what it did.
 */
export function load(name, options = {}) {
	const file = path.join(BUILD_DIR, name);
	const real = createRequire(file);
	const out = [];
	const err = [];
	const result = { out, err, exit: undefined };
	const fake = {
		env: process.env,
		platform: process.platform,
		execPath: process.execPath,
		argv: options.argv ?? ['node', file],
		exitCode: undefined,
		hrtime: options.hrtime ?? process.hrtime,
		exit(code) {
			result.exit = code;
			throw new Exit(code);
		}
	};
	const module = { exports: {}, internals: {} };
	const modules = options.modules ?? {};
	const require = (id) => (Object.hasOwn(modules, id) ? modules[id] : real(id));
	require.main = options.main ? module : undefined;
	const early = `module.internals = { ${(options.expose ?? []).join(', ')} };`;
	const late = `Object.assign(module.internals, { ${(options.exposeLate ?? []).join(', ')} });`;
	const source = fs.readFileSync(file, 'utf8');
	const wrapper = vm.runInThisContext(
		`(function (require, module, exports, __filename, __dirname, process, console, Math, Atomics) {'use strict';\n${early}\n${source}\n;${late}\n})`,
		{ filename: file }
	);
	result.process = fake;
	try {
		wrapper(
			require,
			module,
			module.exports,
			file,
			BUILD_DIR,
			fake,
			{ log: (line) => out.push(line), error: (line) => err.push(line) },
			options.math ?? Math,
			options.atomics ?? Atomics
		);
	} catch (error) {
		if (!(error instanceof Exit)) throw error;
	}
	result.exports = module.exports;
	result.internals = module.internals;
	return result;
}
