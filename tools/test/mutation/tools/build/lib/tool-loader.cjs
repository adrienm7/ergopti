// tools/test/mutation/tools/build/lib/tool-loader.cjs

/**
 * ==============================================================================
 * MODULE: Build Tool Loader For Tests
 * DESCRIPTION:
 * Compiles a build script with injected modules, process and console,
 * so its private functions and its command line run without a network, a child
 * process or a write to the repository.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { createRequire } = require('node:module');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../../../../lib/repo-paths.cjs');

const BUILD_DIR = repoPaths.abs('tools.build');

/** What the fake process.exit throws: the script stops there, as it would. */
class Exit extends Error {
	/**
	 * @param {number} code - The exit code.
	 * @param {Array} err - What the script logged as errors before.
	 */
	constructor(code, err) {
		super(`exit ${code}`);
		this.code = code;
		this.err = err;
	}
}

/**
 * Compiles one script. It runs in this realm, so its values compare strictly
 * and the real process stays the global one; the script itself sees the fake.
 * @param {string} name - The file name in the build tools folder.
 * @param {object} [options] - stubs (require id → module), expose (private
 *   names), argv (its arguments), env (over the real one), main (run as the command),
 *   exit (what process.exit does instead of throwing Exit).
 * @returns {{exports: object, internals: object, out: string[], err: Array}}
 *   Its exports, the exposed names, and what it logged.
 */
function loadTool(name, { stubs = {}, expose = [], argv = [], env = {}, main = false, exit } = {}) {
	const filename = path.join(BUILD_DIR, name);
	const real = createRequire(filename);
	const module = { exports: {} };
	const requireStub = (id) => (Object.hasOwn(stubs, id) ? stubs[id] : real(id));
	requireStub.main = main ? module : { exports: {} };
	const out = [];
	const err = [];
	const fakeProcess = {
		argv: ['node', filename, ...argv],
		env: { ...process.env, ...env },
		exit:
			exit ||
			((code) => {
				throw new Exit(code, err);
			})
	};
	const internals = {};
	const run = vm.compileFunction(
		`${fs.readFileSync(filename, 'utf8')}\nObject.assign(__internals, { ${expose.join(', ')} });`,
		[
			'exports',
			'require',
			'module',
			'__filename',
			'__dirname',
			'process',
			'console',
			'__internals'
		],
		{ filename }
	);
	run(
		module.exports,
		requireStub,
		module,
		filename,
		path.dirname(filename),
		fakeProcess,
		{ log: (line) => out.push(line), error: (line) => err.push(line) },
		internals
	);
	return { exports: module.exports, internals, out, err };
}

/**
 * A file system in memory: reads fall back to the real files, writes never do.
 * @param {Object<string, string|Buffer>} files - Absolute path → content.
 * @returns {object} The node:fs functions the tools call, with store
 *   (path → content), written, encodings, made and removed ([path, options]).
 */
function memoryFs(files = {}) {
	const store = new Map(Object.entries(files));
	const under = (dir) => [...store.keys()].filter((file) => file.startsWith(`${dir}${path.sep}`));
	const memory = {
		store,
		written: [],
		encodings: [],
		made: [],
		removed: [],
		existsSync: (file) => store.has(file) || under(file).length > 0,
		readFileSync(file, encoding) {
			const bytes = store.has(file) ? Buffer.from(store.get(file)) : fs.readFileSync(file);
			return encoding ? bytes.toString(encoding) : bytes;
		},
		// The last file first: a caller that needs an order sorts.
		readdirSync: (dir) =>
			under(dir)
				.map((file) => path.relative(dir, file))
				.sort()
				.reverse(),
		writeFileSync(file, content, encoding) {
			store.set(file, content);
			memory.written.push(file);
			memory.encodings.push(encoding);
		},
		mkdirSync: (dir, options) => memory.made.push([dir, options]),
		mkdtempSync(prefix) {
			memory.made.push([prefix, 'temporary']);
			return `${prefix}test`;
		},
		rmSync: (dir, options) => memory.removed.push([dir, options])
	};
	return memory;
}

module.exports = { Exit, loadTool, memoryFs };
