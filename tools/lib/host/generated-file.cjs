// tools/lib/host/generated-file.cjs

/**
 * ==============================================================================
 * MODULE: Generated File Command
 * DESCRIPTION:
 * The command line every one-file generator offers: write the rendered file,
 * or with --check compare the committed one and fail when it is stale, naming
 * the script to run.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../repo-paths.cjs');

/**
 * Writes a generated file, or checks it when the command line holds --check.
 * @param {{output: string, script: string, render: () => string}} generator The file it writes
 *   and its own path, both repository-relative, and its renderer.
 */
function writeOrCheck({ output, script, render }) {
	const text = render();
	const file = path.join(REPO_ROOT, output);
	if (process.argv.includes('--check')) {
		if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8') !== text) {
			console.error(`${output} is stale; run node ${script}`);
			process.exit(1);
		}
		return;
	}
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, text);
}

/**
 * Whether two JSON texts say the same, in the same order: the formatter puts a
 * short list on one line, a generator puts each item on its own.
 * @param {string} a A text.
 * @param {string} b The other.
 * @returns {boolean} Whether they do.
 */
const isSameJson = (a, b) => JSON.stringify(JSON.parse(a)) === JSON.stringify(JSON.parse(b));

module.exports = Object.freeze({ isSameJson, writeOrCheck });
