// tools/codegen/site/codegen-user-feature-lists.cjs

/**
 * ==============================================================================
 * MODULE: User Feature Lists Generator
 * DESCRIPTION:
 * Writes the table of the main features between two markers of the hand-written
 * README files that show one. The rest of each file is left as it is.
 *
 * USAGE:
 *   node {tools.codegen}/site/codegen-user-feature-lists.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { fillText } = require('../../lib/product/products.cjs');
const { loadUserFeatures, readAll } = require('../../lib/features/user-features.cjs');
const { mainFeatures } = require('../../lib/features/feature-docs.cjs');
const { APP_DIR, DOCUMENTS } = require('../../lib/features/user-feature-outputs.cjs');

/** The files that hold the table. */
const LISTS = Object.freeze([
	path.posix.join(APP_DIR, 'README.md'),
	repoPaths.rel('docs', 'gallery.md')
]);
const BEGIN = '<!-- features:begin (npm run codegen:user-features) -->';
const END = '<!-- features:end -->';

const absolute = (rel) => path.join(repoPaths.REPO_ROOT, rel);

/** A README file with its table written again. */
function withList(file, text, list) {
	const [start, end] = [text.indexOf(BEGIN), text.indexOf(END)];
	if (start === -1 || end < start) throw new Error(`${file}: no place for the features (${BEGIN})`);
	return `${text.slice(0, start)}${BEGIN}\n\n${list}\n\n${text.slice(end)}`;
}

/**
 * The files as they should be.
 * @returns {Promise<{file: string, now: string, text: string}[]>} Each with its present text.
 */
async function lists() {
	const prettier = await import('prettier');
	const all = readAll();
	const model = loadUserFeatures(all);
	return Promise.all(
		LISTS.map(async (file) => {
			const now = fs.readFileSync(absolute(file), 'utf8');
			const documentation = path.posix.relative(path.posix.dirname(file), DOCUMENTS.en);
			const list = fillText(mainFeatures(model, all.registry, documentation));
			const filepath = absolute(file);
			const options = { ...(await prettier.resolveConfig(filepath)), filepath };
			return { file, now, text: await prettier.format(withList(file, now, list), options) };
		})
	);
}

/** Writes each file. */
async function write() {
	for (const { file, text } of await lists()) fs.writeFileSync(absolute(file), text);
}

if (require.main === module)
	write().catch((error) => {
		console.error(error.message);
		process.exitCode = 1;
	});

module.exports = Object.freeze({ lists });
