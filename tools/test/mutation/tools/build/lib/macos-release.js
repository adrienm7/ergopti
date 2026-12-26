// tools/test/mutation/tools/build/lib/macos-release.js

/**
 * ==============================================================================
 * MODULE: macOS Release Mutation Helpers
 * DESCRIPTION:
 * Shared helpers of the macOS release and channel suites: source resolution,
 * temporary directories, exact refusals and child-process command lines whose
 * native tools are replaced by a preload, so nothing real is ever run.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import process from 'node:process';
import { fileURLToPath } from 'node:url';

export const require = createRequire(import.meta.url);

const { manifest, name } = require('#products');

/** The bundle and file stem of the application. */
export const APP = name('app', 'file_stem');

/** Its Homebrew cask token, also its slug and folder name. */
export const TOKEN = name('app', 'cask');

/** The names the last product rename replaced. */
export const FORMER = manifest.products.app.former[0];

/** The cask of every former name, oldest first. */
export const FORMER_CASKS = manifest.products.app.former.flatMap(({ cask }) => cask ?? []);

/** The launcher's bundle identifier. */
export const BUNDLE_ID = `${manifest.reverse_dns.current}.${name('app', 'slug')}`;

const HERE = path.dirname(fileURLToPath(import.meta.url));

/** The tools/ folder of the tree under test (the mutation run works in a copy). */
export const TOOLS = path.resolve(HERE, '..', '..', '..', '..', '..');

/** The repository root of the tree under test. */
export const ROOT = path.dirname(TOOLS);

/**
 * Absolute path of one build source.
 * @param {string} name File name in the build tools folder.
 * @returns {string}
 */
export function source(name) {
	return path.join(TOOLS, 'build', name);
}

/**
 * A temporary directory removed when the test ends.
 * @param {import('node:test').TestContext} t The running test.
 * @returns {string} Its real path.
 */
export function temporary(t) {
	const directory = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'mutation-macos-')));
	t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
	return directory;
}

/**
 * Asserts that a call throws an Error with exactly this message.
 * @param {Function} action The call.
 * @param {string} message The whole expected message.
 */
export function refuses(action, message) {
	assert.throws(action, (error) => {
		assert.equal(error.message, message);
		return true;
	});
}

/**
 * Writes a file, creating its folders.
 * @param {string} file Absolute path.
 * @param {string|Buffer} content Bytes.
 * @returns {string} The path.
 */
export function put(file, content) {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, content);
	return file;
}

/**
 * Runs a build source as a command line.
 * @param {import('node:test').TestContext} t The running test.
 * @param {string} name File name in the build tools folder.
 * @param {string[]} args Command arguments.
 * @param {{preload?: string, input?: string, env?: object, cwd?: string}} [options]
 *   `preload` is CommonJS run before the source, to replace its native tools.
 * @returns {{status: number, stdout: string, stderr: string}}
 */
export function cli(t, name, args, options = {}) {
	const flags = [];
	if (options.preload) {
		const file = put(path.join(temporary(t), 'preload.cjs'), options.preload);
		flags.push('--require', file);
	}
	const result = spawnSync(process.execPath, [...flags, source(name), ...args], {
		encoding: 'utf8',
		input: options.input ?? '',
		env: { ...process.env, ...options.env },
		cwd: options.cwd
	});
	return { status: result.status, stdout: result.stdout, stderr: result.stderr };
}
