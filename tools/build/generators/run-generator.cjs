// tools/build/generators/run-generator.cjs

/**
 * ==============================================================================
 * MODULE: Generator Launcher
 * DESCRIPTION:
 * Runs one registered generator. `npm run gen`, the pre-commit hook and the
 * no-drift guard share it, so all three write through generated-writes.cjs;
 * `npm run build:domain`, whose steps are npm scripts, takes the same preload
 * from generatorEnvironment.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');

const TOOLS = path.join(__dirname, '../..');
const WRITES = path.join(__dirname, 'generated-writes.cjs');
// A long list of refused files must not end the generator that prints it.
const OUTPUT_BYTES = 1 << 26;

/**
 * What starts a generator.
 * @param {string} script Path relative to tools/, as the registry gives it.
 * @returns {[string, string[], {cwd: string}]} The program, its arguments and options.
 */
function generatorCommand(script) {
	return [
		process.execPath,
		['--require', WRITES, path.join(TOOLS, script)],
		{ cwd: REPO_ROOT, maxBuffer: OUTPUT_BYTES }
	];
}

/**
 * Runs a generator and throws its output with the error when it fails.
 * @param {string} script Path relative to tools/, as the registry gives it.
 */
function runGenerator(script) {
	const [program, args, options] = generatorCommand(script);
	execFileSync(program, args, { ...options, stdio: 'pipe' });
}

/**
 * The environment under which an npm script's generators write the same way.
 * @param {NodeJS.ProcessEnv} [environment] Environment to extend.
 * @returns {NodeJS.ProcessEnv}
 */
function generatorEnvironment(environment = process.env) {
	// NODE_OPTIONS reads a backslash inside quotes as an escape.
	const preload = `--require "${WRITES.replaceAll('\\', '/')}"`;
	return {
		...environment,
		NODE_OPTIONS: [environment.NODE_OPTIONS, preload].filter(Boolean).join(' ')
	};
}

module.exports = { generatorCommand, generatorEnvironment, runGenerator };
