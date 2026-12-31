// tools/test/mutation/tools/lib/load.cjs

/**
 * ==============================================================================
 * MODULE: Script Loader With Fakes
 * DESCRIPTION:
 * Compiles one tool from the tree the test sits in, in this context (so a
 * mutation run can switch its mutants on), with fake `require`, `process`,
 * `console` and globals, and hands back its exports and its unexported main().
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { createRequire } = require('node:module');
const { isPathReader, readerFor } = require('../../../lib/planted-paths.cjs');

const TOOLS = path.resolve(__dirname, '../../../..');

/**
 * A stand-in for `process` that records what the script writes.
 * @param {object} [fields] argv, platform, env and the like.
 * @returns {object}
 */
function fakeProcess(fields = {}) {
	const out = [];
	const err = [];
	const handlers = {};
	return {
		argv: ['node', 'script'],
		env: { ...process.env },
		platform: process.platform,
		arch: process.arch,
		pid: 4242,
		execPath: '/fake/node',
		hrtime: process.hrtime,
		exitCode: undefined,
		stdout: { write: (text) => out.push(text) },
		stderr: { write: (text) => err.push(text) },
		on: (name, handler) => (handlers[name] = handler),
		exit: (code) => {
			throw new Error(`exit ${code}`);
		},
		out,
		err,
		handlers,
		...fields
	};
}

/**
 * Loads a script of the tools folder.
 * @param {string} relative Path below the tools folder.
 * @param {{stubs?: object, process?: object, isMain?: boolean, globals?: object}} [options]
 *   `stubs` answers require() by specifier; `isMain` makes `require.main === module`;
 *   `globals` shadows names such as console, fetch or setTimeout.
 * @returns {{exports: object, main: Function|undefined, process: object, logs: any[][], errors: any[][], filename: string}}
 */
function load(relative, { stubs = {}, process: proc, isMain = false, globals = {} } = {}) {
	const filename = path.join(TOOLS, relative);
	const real = createRequire(filename);
	const module = { exports: {} };
	const logs = [];
	const errors = [];
	const fake = (name) => {
		if (!Object.hasOwn(stubs, name)) return real(name);
		return isPathReader(name) ? readerFor(stubs[name]) : stubs[name];
	};
	fake.main = isMain ? module : {};
	const names = {
		exports: module.exports,
		require: fake,
		module,
		__filename: filename,
		__dirname: path.dirname(filename),
		process: proc || fakeProcess(),
		console: {
			log: (...args) => logs.push(args),
			error: (...args) => errors.push(args)
		},
		...globals
	};
	const source = fs.readFileSync(filename, 'utf8').replace(/^#!.*/, '');
	const body = `${source}\n;return typeof main === 'function' ? main : undefined;`;
	const run = vm.compileFunction(body, Object.keys(names), { filename });
	const main = run(...Object.values(names));
	return { exports: module.exports, main, process: names.process, logs, errors, filename };
}

/**
 * Waits until a condition holds, a turn of the event loop at a time. The turns are
 * counted, not the time: what is awaited runs in this process, so a machine too busy
 * to run it does not run these turns either.
 * @param {() => boolean} ready
 * @param {number} [turns] Most turns waited.
 * @returns {Promise<void>}
 */
async function until(ready, turns = 500) {
	for (let turn = 0; !ready(); turn++) {
		if (turn >= turns) throw new Error('The awaited condition never held.');
		await new Promise((resolve) => setTimeout(resolve, 2));
	}
}

/**
 * Runs a script as the main module with an argument it refuses, then loads it
 * again as a library: only the first fails its process and writes the error.
 * @param {(world: object) => {loaded: Function, proc: object}} harness Builds one run.
 * @param {RegExp} written What the failing run writes on stderr.
 * @returns {Promise<void>}
 */
async function assertScriptFailure(harness, written) {
	const bad = harness({ argv: ['zz'], isMain: true });
	bad.loaded();
	await until(() => bad.proc.exitCode === 1);
	assert.match(bad.proc.err[0], written);
	const idle = harness({ argv: ['zz'] });
	idle.loaded();
	await new Promise((resolve) => setTimeout(resolve, 5));
	assert.deepEqual(idle.proc.err, []);
}

module.exports = { TOOLS, assertScriptFailure, fakeProcess, load, until };
