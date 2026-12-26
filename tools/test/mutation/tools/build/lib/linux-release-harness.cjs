// tools/test/mutation/tools/build/lib/linux-release-harness.cjs

/**
 * ==============================================================================
 * MODULE: Build Tool Test Harness
 * DESCRIPTION:
 * Loads a build script in this process with a fake process, console
 * and chosen modules, so its command line branch runs without touching the
 * repository or calling an external program. Also gives each test a temporary
 * directory that is removed afterwards.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { createRequire } = require('node:module');
const repoPaths = require('../../../../../lib/repo-paths.cjs');

/** The directory of the sources, found from this file so a copy of the tree is tested. */
const { BUILD_DIR: BUILD, buildFile } = require('./build-file.cjs');
/** The repository root of the tree under test. */
const ROOT = repoPaths.REPO_ROOT;

/**
 * Evaluates one build script as Node would.
 * @param {string} name File name in the build tools folder.
 * @param {object} [options]
 * @param {string[]} [options.argv] Command line arguments.
 * @param {Record<string, object>} [options.fakes] Modules served instead of the real ones.
 * @param {boolean} [options.main] Whether the script is the entry point.
 * @param {object} [options.env] The environment the script sees.
 * @returns {{exports: any, proc: object, stdout: () => string, stderr: () => string,
 *   log: string[], err: string[], exits: number[]}}
 */
function load(name, { argv = [], fakes = {}, main = true, env = process.env } = {}) {
	const file = buildFile(name);
	const wrapper = vm.runInThisContext(
		`(function (exports, require, module, __filename, __dirname, process, console) {${fs.readFileSync(file, 'utf8')}\n})`,
		{ filename: file }
	);
	const real = createRequire(file);
	const module = { exports: {} };
	const required = (id) => (Object.hasOwn(fakes, id) ? fakes[id] : real(id));
	required.main = main ? module : {};
	const out = [];
	const errors = [];
	const log = [];
	const err = [];
	const exits = [];
	const proc = {
		argv: ['node', file, ...argv],
		env,
		exitCode: undefined,
		platform: process.platform,
		execPath: process.execPath,
		cwd: () => process.cwd(),
		exit: (code) => exits.push(code),
		stdout: { write: (text) => out.push(String(text)) },
		stderr: { write: (text) => errors.push(String(text)) }
	};
	const capture = {
		log: (...parts) => log.push(parts.join(' ')),
		error: (...parts) => err.push(parts.join(' ')),
		warn: (...parts) => err.push(parts.join(' '))
	};
	wrapper(module.exports, required, module, file, path.dirname(file), proc, capture);
	return {
		exports: module.exports,
		proc,
		stdout: () => out.join(''),
		stderr: () => errors.join(''),
		log,
		err,
		exits
	};
}

/**
 * A temporary directory removed when the test ends.
 * @param {import('node:test').TestContext} t The running test.
 * @param {Record<string, string|Buffer>} [files] Contents by relative path.
 * @returns {string} The directory.
 */
function tmp(t, files = {}) {
	const directory = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mut-')));
	t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
	for (const [relative, content] of Object.entries(files)) {
		const target = path.join(directory, relative);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, content);
	}
	return directory;
}

module.exports = { BUILD, ROOT, buildFile, load, tmp };
