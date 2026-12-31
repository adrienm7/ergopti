// tools/build/site/site-registry-index.cjs

/**
 * ==============================================================================
 * MODULE: Registry Index of the Published Editor
 * DESCRIPTION:
 * The Lab's editor opens on a layout of the registry and offers to fill a layer
 * from the others, so it reads every .keylayout at once. GitHub Pages compresses
 * no file of that type: seven requests and 700 KB. The site's copy of the index
 * carries the text of each file: one request, a tenth of the weight.
 *
 * FEATURES & RATIONALE:
 * 1. Made when the site is built, never committed: the files stay the source,
 *    and stay published at their own addresses.
 * 2. An entry keeps its other fields: a reader that wants the file still has
 *    its name.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { abs, rel } = require('../../lib/repo-paths.cjs');

const REGISTRY = 'layouts.registry';
const FILE = 'index.json';

/**
 * The index with the text of each layout.
 * @param {{layouts: Array<{id: string, file: string}>}} index The registry's index.
 * @param {(file: string) => string} read A registry file's text.
 * @returns {object} The index, each layout with its `text`.
 * @throws {Error} On an index without layouts.
 */
function withTexts(index, read) {
	if (!Array.isArray(index.layouts) || index.layouts.length === 0)
		throw new Error('site-registry-index: the registry lists no layout');
	return {
		...index,
		layouts: index.layouts.map((entry) => ({ ...entry, text: read(entry.file) }))
	};
}

/**
 * The published index.
 * @returns {{source: string, text: string}} The file it stands for, and its text.
 */
function registryIndex() {
	const read = (file) => fs.readFileSync(abs(REGISTRY, file), 'utf8');
	return {
		source: rel(REGISTRY, FILE),
		text: `${JSON.stringify(withTexts(JSON.parse(read(FILE)), read))}\n`
	};
}

module.exports = { registryIndex, withTexts };
