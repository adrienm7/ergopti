// apps/ergoptia/src/android/tools/run-tool.cjs

/**
 * ==============================================================================
 * MODULE: Android Command Runner
 * DESCRIPTION:
 * Runs the programs that build and install the app, from the folder of the app.
 *
 * FEATURES & RATIONALE:
 * 1. Apart from the build: the phones of the emulator run a program too, and have
 *    none of the packages the build needs (test-android-systems.cjs holds it).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');

const ANDROID = repoPaths.abs('ergoptia.android');
const OUT = path.join(ANDROID, 'out');

/** The absolute path of a tool found on PATH, or given with its path. */
function tool(name) {
	if (path.isAbsolute(name)) return name;
	const found = (process.env.PATH || '')
		.split(path.delimiter)
		.map((folder) => path.join(folder, name))
		.find((file) => fs.existsSync(file));
	if (!found) throw new Error(`${name} is not installed`);
	return found;
}

/** Runs a tool and stops the build when it fails. */
function run(name, args, cwd = ANDROID) {
	const result = spawnSync(tool(name), args, { cwd, stdio: 'inherit' });
	if (result.error) throw result.error;
	if (result.status !== 0) throw new Error(`${name} failed (${result.status ?? result.signal})`);
}

module.exports = Object.freeze({ ANDROID, OUT, run });
