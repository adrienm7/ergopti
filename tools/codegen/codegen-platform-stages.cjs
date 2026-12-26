// tools/codegen/codegen-platform-stages.cjs

/**
 * ==============================================================================
 * MODULE: Platform Stage Marks Generator
 * DESCRIPTION:
 * Writes the release stage of each system into the Markdown files that name it,
 * between two comments GitHub and npm do not show:
 *   Linux<!-- stage:linux --> (beta)<!-- /stage -->
 * A stable system leaves nothing between them.
 *
 * FEATURES & RATIONALE:
 * 1. Only the text between the comments is generated; the rest of each file
 *    stays hand-written.
 * 2. The file goes through Prettier afterwards, since the width of a stage moves
 *    the columns of a table.
 *
 * USAGE:  node {tools.codegen}/codegen-platform-stages.cjs [--check]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const prettier = require('prettier');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { stageOf } = require('../lib/platform-stages.cjs');

/** The files that hold marks: kept by hand, so npm run gen leaves them alone. */
const FILES = ['README.md', repoPaths.rel(products.name('app', 'slug'), 'README.md')];
const MARK = /<!-- stage:([a-z]+) -->.*?<!-- \/stage -->/g;

/**
 * Fills the marks of a text.
 * @param {string} text The Markdown.
 * @param {object} [manifest] A platforms manifest; the committed one by default.
 * @returns {string} The text with the stage of each system.
 */
function fill(text, manifest) {
	return text.replace(MARK, (_, system) => {
		const { shown } = stageOf(system, manifest);
		return `<!-- stage:${system} -->${shown ? ` (${shown})` : ''}<!-- /stage -->`;
	});
}

/**
 * The expected text of a file.
 * @param {string} rel The file, from the root.
 * @param {object} [manifest] A platforms manifest; the committed one by default.
 */
async function expected(rel, manifest) {
	const file = path.join(repoPaths.REPO_ROOT, rel);
	const options = await prettier.resolveConfig(file);
	const filled = fill(fs.readFileSync(file, 'utf8'), manifest);
	return prettier.format(filled, { ...options, filepath: file });
}

async function main(check) {
	const stale = [];
	for (const rel of FILES) {
		const file = path.join(repoPaths.REPO_ROOT, rel);
		const text = await expected(rel);
		if (fs.readFileSync(file, 'utf8') === text) continue;
		stale.push(rel);
		if (!check) fs.writeFileSync(file, text, 'utf8');
	}
	if (check && stale.length > 0) {
		console.error(`${stale.join(', ')}: stale; run npm run gen:platform-stages`);
		process.exitCode = 1;
	}
}

if (require.main === module) main(process.argv.includes('--check'));

module.exports = Object.freeze({ FILES, MARK, expected, fill });
