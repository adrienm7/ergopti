// tools/lib/host/generated-outputs.cjs

/**
 * ==============================================================================
 * MODULE: Generated Outputs
 * DESCRIPTION:
 * What a generator's command line does with the files it computed: writes them,
 * or with --check names the ones on disk that differ and fails.
 * ==============================================================================
 */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');

/**
 * Writes the outputs, or checks them when the command line holds --check.
 * @param {string} subject What the outputs hold, for the messages.
 * @param {Record<string, string>} outputs Text by repository-relative path.
 */
function publish(subject, outputs) {
	const targets = Object.entries(outputs).map(([file, text]) => ({
		file,
		text,
		target: path.join(repoPaths.REPO_ROOT, file)
	}));
	if (process.argv.includes('--check')) {
		const stale = targets.filter(
			({ target, text }) => !fs.existsSync(target) || fs.readFileSync(target, 'utf8') !== text
		);
		if (stale.length > 0) {
			console.error(`Stale ${subject}: ${stale.map(({ file }) => file).join(', ')}.`);
			process.exit(1);
		}
		console.log(`[OK] The ${subject} are current.`);
		return;
	}
	for (const { target, text } of targets) {
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, text, 'utf8');
	}
	console.log(`[OK] Generated the ${subject}.`);
}

module.exports = Object.freeze({ publish });
