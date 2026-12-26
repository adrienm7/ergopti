// tools/codegen/repository/codegen-competitors-readme.cjs

/**
 * ==============================================================================
 * MODULE: Competitors README Sections Generator
 * DESCRIPTION:
 * Rewrites the generated Competitors section of every module README from the
 * module's competitors.json (the competitors library), so the qualitative
 * notes a reader sees in the README and the data the site reads never diverge.
 *
 * FEATURES & RATIONALE:
 * 1. Only the section between the markers is generated; the rest of each
 *    README stays hand-written.
 * 2. The README is passed through Prettier after the replacement, so the
 *    committed file is the formatted one and the drift check compares like
 *    with like.
 * 3. --check writes nothing and exits 1 listing each stale README; the gate
 *    test-competitors.cjs runs the same comparison.
 *
 * USAGE:  node {tools.codegen}/repository/codegen-competitors-readme.cjs [--check]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const prettier = require('prettier');
const repoPaths = require('../../lib/repo-paths.cjs');
const competitors = require('../../lib/site/competitors/competitors.cjs');
const readmeSection = require('../../lib/site/competitors/competitors-readme.cjs');

/**
 * Computes the expected text of every module README.
 * @param {string} [root] The repository root.
 * @returns {Promise<{rel: string, current: string, expected: string}[]>} One
 * item per README.
 */
async function expectedReadmes(root = repoPaths.REPO_ROOT) {
	const files = competitors.loadCompetitors(root);
	const byId = competitors.products(files);
	const out = [];
	for (const module of files) {
		const rel = `${module.dir}/README.md`;
		const abs = path.join(root, rel);
		const current = fs.readFileSync(abs, 'utf8');
		let replaced;
		try {
			replaced = readmeSection.replaceReadmeSection(
				current,
				readmeSection.renderReadmeSection(module, byId)
			);
		} catch (error) {
			throw new Error(`${rel}: ${error.message}`);
		}
		const options = await prettier.resolveConfig(abs);
		const expected = await prettier.format(replaced, { ...options, filepath: abs });
		out.push({ rel, current, expected });
	}
	return out;
}

/**
 * Writes or checks every README section.
 * @returns {Promise<void>}
 */
async function main() {
	const check = process.argv.includes('--check');
	const stale = [];
	for (const { rel, current, expected } of await expectedReadmes()) {
		if (current === expected) continue;
		stale.push(rel);
		if (!check) fs.writeFileSync(path.join(repoPaths.REPO_ROOT, rel), expected);
	}
	if (check && stale.length) {
		console.error(
			`stale Competitors section in:\n  ${stale.join('\n  ')}\nrun ${readmeSection.REGENERATE}`
		);
		process.exit(1);
	}
	console.log(
		check ? 'competitors README sections are current' : `rewrote ${stale.length} README(s)`
	);
}

if (require.main === module)
	main().catch((error) => {
		console.error(error.message);
		process.exit(1);
	});

module.exports = Object.freeze({ expectedReadmes });
