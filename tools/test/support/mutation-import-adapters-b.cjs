// tools/test/support/mutation-import-adapters-b.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Adapter Test Support
 * DESCRIPTION:
 * Loads the shared import library as the editor does, and reads files given as
 * text with a named reader, so each adapter test states only the file and what
 * the import answers.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Loader = require('../../lib/hotstrings/hotstring-import.cjs');
const { plain } = require('../lib/hotstring-import-check.cjs');

const Import = Loader.load();

/** A source of { path: text } files. */
const sourceOf = (files, name) =>
	Import.makeSource(
		name || Object.keys(files)[0],
		Object.entries(files).map(([file, text]) => ({
			path: file,
			bytes: new TextEncoder().encode(text)
		}))
	);

/** What the named reader answers, without the prototypes of its vm realm. */
const read = (format, files, name) => plain(Import.parse(sourceOf(files, name), format));

/** The confidence a reader has in the files, 0 when it does not recognize them. */
const scoreOf = (format, files) =>
	(plain(Import.detect(sourceOf(files))).find((found) => found.id === format) || { score: 0 })
		.score;

/** Each item as [trigger, output]. */
const pairs = (result) => result.items.map((item) => [item.trigger, item.output]);

/** Each skipped record as [code, label, detail]. */
const skips = (result) => result.skipped.map((skip) => [skip.code, skip.label, skip.detail]);

/** Each warning as [code, where]. */
const warnings = (result) => result.warnings.map((warning) => [warning.code, warning.where]);

/** Runs the named cases and prints the count the suite reads. */
function run(title, cases) {
	for (const [name, check] of cases) {
		try {
			check();
		} catch (error) {
			assert.fail(`${title}: ${name}: ${error.stack}`);
		}
	}
	console.log(`✅ ${title}: ${cases.length} cases passed.`);
}

module.exports = { Import, sourceOf, read, scoreOf, pairs, skips, warnings, run, plain };
