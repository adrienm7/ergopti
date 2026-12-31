// tools/test/mutation/tools/lib/load-source.js

/**
 * ==============================================================================
 * MODULE: Faked Script Loader
 * DESCRIPTION:
 * Evaluates one repository script in the current realm with fake require,
 * process, console and timers, so a script that acts on load is observed
 * without touching the host: file system, child processes and network modules
 * are refused unless the test supplies them.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';
import planted from '../../../lib/planted-paths.cjs';

const REPO = repoPaths.REPO_ROOT;
const HOST_MODULES = /^(node:)?(fs|child_process|https?|net)(\/promises)?$/;

/** The repository-relative path of a script under the tools root. */
const tool = (...segments) => repoPaths.rel('tools', ...segments);

/** Thrown by the fake process.exit, so that nothing runs after it. */
class Exit extends Error {
	constructor(code) {
		super(`exit ${code}`);
		this.code = code;
	}
}

/**
 * Rewrites the static imports of an ES module into require calls.
 * @param {string} source The module text.
 * @returns {string} CommonJS-like text.
 */
function fromEsm(source) {
	return source
		.replace(/^#!.*$/m, '')
		.replace(/^import\s+(\{[^}]*\})\s+from\s+('[^']*');/gm, 'const $1 = require($2);')
		.replace(/^import\s+(\w+)\s+from\s+('[^']*');/gm, 'const $1 = require($2);')
		.replace(/import\.meta\.url/g, '__importMetaUrl');
}

/**
 * A fake process whose exit throws.
 * @param {object} [over] Fields to replace.
 * @returns {object} The fake, with `written` collecting stdout.
 */
function fakeProcess(over = {}) {
	const written = [];
	return {
		argv: ['node', 'script'],
		env: {},
		platform: 'linux',
		execPath: '/bin/node',
		version: 'v0',
		cwd: () => '/work',
		exit: (code) => {
			throw new Exit(code);
		},
		stdout: { write: (text) => written.push(text) },
		written,
		...over
	};
}

/**
 * A console that records [stream, joined text].
 * @returns {object} The fake, with `lines`, `out` and `err`.
 */
function fakeConsole() {
	const lines = [];
	const record =
		(stream) =>
		(...args) =>
			lines.push([stream, args.join(' ')]);
	return {
		lines,
		log: record('log'),
		error: record('error'),
		warn: record('warn'),
		get out() {
			return lines.filter((l) => l[0] === 'log').map((l) => l[1]);
		},
		get err() {
			return lines.filter((l) => l[0] === 'error').map((l) => l[1]);
		}
	};
}

/**
 * Evaluates a script.
 * @param {string} rel Repository-relative path.
 * @param {{fakes?: object, process?: object, console?: object, globals?: object,
 *   main?: boolean, extra?: string}} [options] `fakes` maps a require id to its
 *   stand-in; `main` makes require.main the module; `extra` is appended source.
 * @returns {{exports: any, process: object, console: object, file: string}}
 */
function load(rel, options = {}) {
	const file = path.join(REPO, rel);
	const real = createRequire(file);
	const fakes = options.fakes || {};
	const module_ = { exports: {} };
	const fakeRequire = (id) => {
		if (Object.hasOwn(fakes, id))
			return planted.isPathReader(id) ? planted.readerFor(fakes[id]) : fakes[id];
		const bare = id.replace(/^node:/, '');
		if (Object.hasOwn(fakes, bare)) return fakes[bare];
		if (HOST_MODULES.test(id)) throw new Error(`unfaked host module ${id}`);
		return real(id);
	};
	fakeRequire.main = options.main ? module_ : {};
	const process_ = options.process || fakeProcess();
	const console_ = options.console || fakeConsole();
	const globals = {
		require: fakeRequire,
		module: module_,
		exports: module_.exports,
		__dirname: path.dirname(file),
		__filename: file,
		__importMetaUrl: pathToFileURL(file).href,
		process: process_,
		console: console_,
		...options.globals
	};
	let source = fs.readFileSync(file, 'utf8');
	if (rel.endsWith('.js')) source = fromEsm(source);
	const run = vm.compileFunction(source + (options.extra || ''), Object.keys(globals), {
		filename: file
	});
	run(...Object.values(globals));
	return { exports: module_.exports, process: process_, console: console_, file };
}

/**
 * Runs a load that must end in process.exit.
 * @param {() => any} run The call.
 * @returns {number} The exit code, or -1 when it returned.
 */
function exitCode(run) {
	try {
		run();
	} catch (error) {
		if (error instanceof Exit) return error.code;
		throw error;
	}
	return -1;
}

/**
 * An in-memory file system keyed by exact path.
 * @param {Record<string, string|Buffer>} [initial] Files.
 * @returns {object} fs stand-in with `files`, `log` (mutations) and `reads`.
 */
function fakeFs(initial = {}) {
	const files = new Map(Object.entries(initial));
	const log = [];
	const reads = [];
	const dirs = new Set();
	const missing = (p) => Object.assign(new Error(`ENOENT ${p}`), { code: 'ENOENT' });
	const api = {
		files,
		log,
		reads,
		dirs,
		existsSync: (p) => files.has(p) || dirs.has(p),
		readFileSync: (p, encoding) => {
			reads.push([p, encoding]);
			if (!files.has(p)) throw missing(p);
			const value = files.get(p);
			if (encoding) return String(value);
			return Buffer.isBuffer(value) ? value : Buffer.from(value);
		},
		writeFileSync: (p, data, encoding) => {
			log.push(['write', p, data, encoding]);
			files.set(p, data);
		},
		mkdirSync: (p, o) => {
			log.push(['mkdir', p, o]);
			dirs.add(p);
		}
	};
	return api;
}

export { REPO, tool, Exit, load, exitCode, fakeFs, fakeProcess, fakeConsole };
