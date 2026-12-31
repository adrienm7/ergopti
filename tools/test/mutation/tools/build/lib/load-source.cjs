// tools/test/mutation/tools/build/lib/load-source.cjs

/**
 * ==============================================================================
 * MODULE: Build Script Test Loader
 * DESCRIPTION:
 * Evaluates one {tools.build} script with injected modules, process and console,
 * so a test drives its readers, writers and command-line entry on fake files
 * without touching the repository. The source is found relative to this file,
 * so a copied tree loads its own copy.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { createRequire } = require('node:module');

const { isPathReader, readerFor } = require('../../../../lib/planted-paths.cjs');

const BUILD_DIR = path.resolve(__dirname, '..', '..', '..', '..', '..', 'build');

/** The exit a fake process.exit throws, so the script stops there. */
class ExitError extends Error {
	constructor(code) {
		super(`exit ${code}`);
		this.code = code;
	}
}

/**
 * A process whose arguments, environment and exit are the test's.
 * @param {{argv?: string[], env?: object}} [options] Arguments after the script and environment.
 * @returns {object} The fake, with `out` collecting stdout writes.
 */
function fakeProcess({ argv = [], env = {} } = {}) {
	const out = [];
	return {
		argv: ['node', 'script', ...argv],
		env,
		execPath: '/fake/node',
		exitCode: undefined,
		out,
		stdout: { write: (text) => out.push(text) },
		exit(code) {
			throw new ExitError(code);
		}
	};
}

/** A console that keeps what it is told. */
function fakeConsole() {
	const logs = [];
	const errors = [];
	return {
		logs,
		errors,
		log: (...args) => logs.push(args.join(' ')),
		error: (...args) => errors.push(args.length === 1 ? args[0] : args.join(' '))
	};
}

/**
 * Loads one build script.
 * @param {string} name File name below {tools.build}.
 * @param {object} [options]
 * @param {Record<string, any>} [options.modules] Fakes by the required specifier.
 * @param {boolean} [options.main] Whether the script runs as the command line.
 * @param {object} [options.process] A fakeProcess().
 * @param {object} [options.console] A fakeConsole().
 * @param {(id: string) => Promise<any>} [options.importer] Stands for import().
 * @returns {{exports: any, process: object, console: object, file: string}}
 */
function load(name, options = {}) {
	const file = path.join(BUILD_DIR, name);
	const real = createRequire(file);
	const modules = options.modules || {};
	const proc = options.process || fakeProcess();
	const log = options.console || fakeConsole();
	const module = { exports: {} };
	const require = (id) => {
		if (!Object.hasOwn(modules, id)) return real(id);
		return isPathReader(id) ? readerFor(modules[id]) : modules[id];
	};
	require.main = options.main ? module : undefined;
	// A dynamic import has no hook in a compiled function: route it to the test.
	const source = fs
		.readFileSync(file, 'utf8')
		.replace(/^#!.*/, '')
		.replace(/\bawait import\(/g, 'await __import(');
	const run = vm.compileFunction(
		source,
		['require', 'module', 'exports', 'process', 'console', '__filename', '__dirname', '__import'],
		{ filename: file }
	);
	run(
		require,
		module,
		module.exports,
		proc,
		log,
		file,
		path.dirname(file),
		options.importer || ((id) => Promise.reject(new Error(`no import of ${id}`)))
	);
	return { exports: module.exports, process: proc, console: log, file };
}

module.exports = { BUILD_DIR, ExitError, fakeConsole, fakeProcess, load };
