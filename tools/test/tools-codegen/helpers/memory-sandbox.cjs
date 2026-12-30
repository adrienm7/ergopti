// tools/test/tools-codegen/helpers/memory-sandbox.cjs

/**
 * ==============================================================================
 * MODULE: Codegen Script Sandbox
 * DESCRIPTION:
 * Runs one {tools.codegen} script, as it is on disk, against an in-memory file
 * overlay: reads can be replaced by fixtures, and every write is captured.
 *
 * WHY THIS EXISTS:
 * The generators write into the repository when they run, several of them as
 * soon as they are required. A test that feeds them a broken source must
 * neither touch a committed file nor depend on the committed data.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { createRequire } = require('node:module');

const ROOT = require('#paths').REPO_ROOT;
const CODEGEN = require('#paths').abs('tools.codegen');

// ===================================
// ===================================
// ======= 1/ File System Stub =======
// ===================================
// ===================================

/**
 * A file system whose writes stay in memory.
 * @param {Map<string, string>} files Absolute path to fixture content.
 * @param {string[]} roots Folders that hold only what the fixtures give them.
 * @param {Map<string, string>} writes Receives every write.
 * @returns {object} The part of node:fs the generators use; any other call throws.
 */
function memoryFs(files, roots, writes) {
	const virtual = (file) => roots.some((root) => file === root || file.startsWith(root + path.sep));
	const children = (dir) => {
		const found = new Map();
		for (const file of files.keys()) {
			if (!file.startsWith(dir + path.sep)) continue;
			const [name, ...rest] = file.slice(dir.length + 1).split(path.sep);
			found.set(name, rest.length > 0);
		}
		return found;
	};
	const missing = (file) =>
		Object.assign(new Error(`ENOENT: ${file}`), { code: 'ENOENT', path: file });
	return {
		readFileSync(file, encoding) {
			if (files.has(file)) {
				const data = Buffer.from(files.get(file));
				return encoding ? data.toString(encoding) : data;
			}
			if (virtual(file)) throw missing(file);
			return fs.readFileSync(file, encoding);
		},
		existsSync(file) {
			if (files.has(file) || children(file).size > 0) return true;
			return virtual(file) ? false : fs.existsSync(file);
		},
		readdirSync(dir, options) {
			if (!virtual(dir)) return fs.readdirSync(dir, options);
			const found = children(dir);
			if (found.size === 0) throw missing(dir);
			return [...found].map(([name, isDir]) =>
				options && options.withFileTypes ? { name, isDirectory: () => isDir } : name
			);
		},
		// The generators run over folders that already exist, where only a
		// recursive mkdir succeeds.
		mkdirSync(dir, options) {
			if (!options || !options.recursive)
				throw Object.assign(new Error(`EEXIST: ${dir}`), { code: 'EEXIST' });
		},
		writeFileSync(file, content) {
			writes.set(file, String(content));
		}
	};
}

// ================================
// ================================
// ======= 2/ Script Loader =======
// ================================
// ================================

/** What the stubbed process.exit throws, so nothing after the call runs. */
class ExitSignal extends Error {
	constructor(code) {
		super(`exit ${code}`);
		this.code = code;
	}
}

/**
 * Evaluates one generator.
 * @param {string} name File name under {tools}/codegen.
 * @param {object} [options]
 * @param {Object<string, string>} [options.files] Fixture content by absolute path.
 * @param {string[]} [options.roots] Folders read from the fixtures only.
 * @param {Object<string, object>} [options.modules] Replacement by require request.
 * @param {string[]} [options.expose] Top-level functions to hand back.
 * @param {string[]} [options.argv] Command line arguments.
 * @param {boolean} [options.main] Run it as the entry point.
 * @returns {{exports: object, internals: object, writes: Map<string, string>,
 *   logs: string[], errors: string[], exit: (number|null), process: object}}
 */
function load(name, options = {}) {
	const filename = path.join(CODEGEN, name);
	const writes = new Map();
	const logs = [];
	const errors = [];
	const stub = memoryFs(new Map(Object.entries(options.files || {})), options.roots || [], writes);
	const real = createRequire(filename);
	const module_ = { exports: {} };
	const require_ = (request) => {
		if (Object.hasOwn(options.modules || {}, request)) return options.modules[request];
		if (request === 'fs' || request === 'node:fs') return stub;
		return real(request);
	};
	require_.resolve = real.resolve;
	require_.main = options.main ? module_ : null;
	const fakeProcess = {
		argv: ['node', filename, ...(options.argv || [])],
		version: process.version,
		versions: process.versions,
		env: process.env,
		execPath: process.execPath,
		platform: process.platform,
		cwd: () => ROOT,
		stdout: { write: (text) => logs.push(String(text)) },
		stderr: { write: (text) => errors.push(String(text)) },
		exit: (code) => {
			throw new ExitSignal(code);
		}
	};
	const fakeConsole = {
		log: (...parts) => logs.push(parts.join(' ')),
		error: (...parts) => errors.push(parts.join(' '))
	};
	const expose = (options.expose || []).join(', ');
	const source = `${fs.readFileSync(filename, 'utf8')}\n;return { ${expose} };`;
	const run = vm.compileFunction(
		source,
		['exports', 'require', 'module', '__filename', '__dirname', 'process', 'console'],
		// A script may import a package that only comes as an ES module.
		{ filename, importModuleDynamically: vm.constants.USE_MAIN_CONTEXT_DEFAULT_LOADER }
	);
	const result = { writes, logs, errors, exit: null, internals: {}, process: fakeProcess };
	try {
		result.internals = run(
			module_.exports,
			require_,
			module_,
			filename,
			path.dirname(filename),
			fakeProcess,
			fakeConsole
		);
	} catch (error) {
		if (!(error instanceof ExitSignal)) throw error;
		result.exit = error.code;
	}
	result.exports = module_.exports;
	return result;
}

/**
 * Waits for what a command writes or says after its first await.
 * @param {() => boolean} done Whether it has happened.
 * @throws {Error} When it never does.
 */
async function until(done) {
	const deadline = Date.now() + 60_000;
	while (!done()) {
		if (Date.now() > deadline) throw new Error('the command never finished');
		await new Promise((resolve) => setImmediate(resolve));
	}
}

module.exports = { ROOT, load, until };
