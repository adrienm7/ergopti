// tools/build/run-generator.cjs

/**
 * ==============================================================================
 * MODULE: Generator Launcher
 * DESCRIPTION:
 * Runs one registered generator. `npm run gen`, the pre-commit hook and the
 * no-drift guard share it, so all three write through generated-writes.cjs.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');

const TOOLS = path.join(__dirname, '..');
const WRITES = path.join(__dirname, 'generated-writes.cjs');

/**
 * Runs a generator and throws its output with the error when it fails.
 * @param {string} script Path relative to tools/, as the registry gives it.
 */
function runGenerator(script) {
	execFileSync(process.execPath, ['--require', WRITES, path.join(TOOLS, script)], {
		cwd: REPO_ROOT,
		stdio: 'pipe'
	});
}

module.exports = { runGenerator };
