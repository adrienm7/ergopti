// tools/test/ci_readers/support/false_greens.cjs

/**
 * ==============================================================================
 * MODULE: False-Green Scanner Over Small Sources
 * DESCRIPTION:
 * Loads find-false-greens.cjs with no test tree behind it, or with one the test plants, so
 * a detector is judged on the few lines a test writes.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const SCANNER = require.resolve('../../find-false-greens.cjs');
const ROOT = path.resolve(__dirname, '../../../..');

/** A scanner of its own, whose trees are all below one folder. */
function scannerOver(root) {
	delete require.cache[SCANNER];
	const Finder = require(SCANNER);
	for (const tree of Finder.TREES) tree.dir = path.join(root, tree.name, 'tests');
	return Finder;
}

/** A scanner whose Windows suite is the files given, by name below its tests folder. */
function scannerOf(t, files) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-false-greens-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [name, lines] of Object.entries(files)) {
		const file = path.join(root, 'windows/tests', name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, lines.join('\n'));
	}
	return scannerOver(root);
}

const Finder = scannerOver(path.join(ROOT, 'no-tree-is-here'));

/** The lines a detector names in a source, each « line: text ». */
const named = (findings) => findings.map(({ line, text }) => `${line}: ${text}`);

/** A detector over the lines of one file of that extension, by what it names. */
const over =
	(detector, extension) =>
	(...lines) =>
		named(detector(path.join(ROOT, `a/test_a${extension}`), lines.join('\n'), extension));

module.exports = { Finder, ROOT, named, over, scannerOf };
