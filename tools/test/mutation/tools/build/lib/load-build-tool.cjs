// tools/test/mutation/tools/build/lib/load-build-tool.cjs

/**
 * ==============================================================================
 * MODULE: Build Tool Loader for the Mutation Tests
 * DESCRIPTION:
 * Loads one script of the build tools folder with a file system, modules, arguments and
 * a console of the test's own, as a library or as the program node was asked to run.
 *
 * FEATURES & RATIONALE:
 * 1. No write reaches the disk: the file system is a table of texts. A test
 *    that needs real folders (symbolic links) opens one temporary folder, read only.
 * 2. Strict: a path the test did not state, an encoding other than utf8 or a
 *    read of a folder it did not open throws instead of answering.
 * 3. Same realm: the script runs in this context, so its values compare
 *    directly and it sees the real environment.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { createRequire } = require('node:module');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../../../../lib/repo-paths.cjs');

const { BUILD_DIR, buildFile } = require('./build-file.cjs');

/** What a script's process.exit throws, so that nothing runs after it. */
class ExitSignal extends Error {
	/** @param {number} code The exit code. */
	constructor(code) {
		super(`exit ${code}`);
		this.code = code;
	}
}

/**
 * A file system over a table of texts.
 * @param {Object<string, string|Buffer>} files Absolute path → content.
 * @param {string} [opened] A real folder whose content is readable too. Its
 *   listings come in reverse order, so that a script must sort them.
 * @returns {object} The fs functions the build tools call, `files` (a Map),
 *   `writes` (paths written) and `made` (folders made, with their options).
 */
function tableFs(files, opened) {
	const table = new Map(Object.entries(files));
	const isReal = (file) =>
		opened !== undefined && (file === opened || file.startsWith(opened + path.sep));
	const missing = (file) => {
		throw Object.assign(new Error(`ENOENT: ${file}`), { code: 'ENOENT' });
	};
	const checkEncoding = (encoding) => {
		if (encoding !== undefined && encoding !== 'utf8')
			throw new Error(`unexpected encoding ${JSON.stringify(encoding)}`);
	};
	const childrenOf = (dir) =>
		Array.from(table.keys())
			.filter((file) => file.startsWith(dir + path.sep))
			.map((file) => file.slice(dir.length + 1).split(path.sep)[0]);
	const self = {
		files: table,
		writes: [],
		made: [],
		readFileSync(file, encoding) {
			checkEncoding(encoding);
			if (!table.has(file)) return isReal(file) ? fs.readFileSync(file, encoding) : missing(file);
			const content = table.get(file);
			return encoding === undefined ? Buffer.from(content) : content.toString();
		},
		existsSync(file) {
			if (table.has(file) || childrenOf(file).length > 0) return true;
			return isReal(file) && fs.existsSync(file);
		},
		readdirSync(dir, options) {
			if (isReal(dir))
				return fs.readdirSync(dir, options).sort((a, b) => {
					const [left, right] = [a.name || a, b.name || b];
					return left < right ? 1 : -1;
				});
			const found = Array.from(new Set(childrenOf(dir)));
			return found.length > 0 ? found : missing(dir);
		},
		lstatSync: (file) => (isReal(file) ? fs.lstatSync(file) : missing(file)),
		writeFileSync(file, text, encoding) {
			checkEncoding(encoding);
			self.writes.push(file);
			table.set(file, text);
		},
		mkdirSync(dir, options) {
			self.made.push([dir, options]);
		}
	};
	return self;
}

/**
 * Loads a build tool.
 * @param {string} name Its file name in the build tools folder.
 * @param {object} options
 * @param {object} options.fs What it gets for `fs` (tableFs()).
 * @param {object} [options.modules] Other modules replaced, by name without `node:`.
 * @param {string[]} [options.argv] Its arguments: given, it runs as the program.
 * @returns {{exports: object, logs: string[], errors: string[], failure: Error|null}}
 *   `failure` is what the program threw (ExitSignal for an exit), if anything.
 */
function loadBuildTool(name, options) {
	const file = buildFile(name);
	const real = createRequire(file);
	const modules = { ...options.modules, fs: options.fs };
	const module = { exports: {} };
	const required = (id) => {
		const plain = id.replace(/^node:/, '');
		return Object.hasOwn(modules, plain) ? modules[plain] : real(id);
	};
	required.main = options.argv ? module : undefined;
	const logs = [];
	const errors = [];
	const fakeProcess = Object.create(process, {
		argv: { value: ['node', file, ...(options.argv || [])] },
		exit: {
			value: (code) => {
				throw new ExitSignal(code);
			}
		}
	});
	const fakeConsole = {
		log: (text) => logs.push(text),
		error: (text) => errors.push(text)
	};
	const names = 'exports, require, module, __filename, __dirname, process, console';
	const run = vm.runInThisContext(`(function (${names}) {${fs.readFileSync(file, 'utf8')}\n})`, {
		filename: file
	});
	let failure = null;
	try {
		run(module.exports, required, module, file, path.dirname(file), fakeProcess, fakeConsole);
	} catch (error) {
		if (!options.argv) throw error;
		failure = error;
	}
	return { exports: module.exports, logs, errors, failure };
}

/**
 * A value without the realm its objects come from.
 * @param {*} value A JSON value.
 * @returns {*} The same value, of this realm.
 */
const plain = (value) => JSON.parse(JSON.stringify(value));

module.exports = { BUILD_DIR, ExitSignal, loadBuildTool, plain, tableFs };
