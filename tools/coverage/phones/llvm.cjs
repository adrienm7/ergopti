// tools/coverage/phones/llvm.cjs

/**
 * ==============================================================================
 * MODULE: Swift Coverage Reader
 * DESCRIPTION:
 * Reads the JSON of llvm-cov as the places no test runs, by source file.
 *
 * FEATURES & RATIONALE:
 * 1. A place is a line where regions start that never ran, with their number: a
 *    region is a branch, a closure or the right side of « && » and « ?? ». Swift has
 *    no branch figure of its own.
 * 2. A region with no code of its own, which only closes the one before, is none.
 * ==============================================================================
 */

'use strict';

const { places } = require('./ledger.cjs');

/** A segment as llvm-cov writes it: line, column, count, has a count, starts a region, is a gap. */
function starts([, , count, counted, entry, gap]) {
	return counted && entry && !gap && count === 0;
}

/**
 * @param {{data: {files: {filename: string, segments: any[]}[]}[]}} report llvm-cov's export.
 * @param {(file: string) => string|null} nameOf How a source is called in the ledger; null for
 *   what is not ours.
 * @param {(file: string) => string} text Reads a source.
 * @returns {Record<string, object[]>} places() by name, empty for a file its tests run whole.
 */
function read(report, nameOf, text) {
	const found = {};
	let seen = 0;
	for (const { filename, segments } of report.data.flatMap(({ files }) => files)) {
		const name = nameOf(filename);
		if (name === null) continue;
		seen += 1;
		const lines = new Set(segments.filter(starts).map(([line]) => line));
		// One for a line, however many regions this version of Swift parts it in: a reason must hold on the next one.
		const unrun = [...lines]
			.sort((a, b) => a - b)
			.map((line) => ({ line, whole: false, missed: 1 }));
		found[name] = places(unrun, () => false, text(filename));
	}
	if (seen === 0) throw new Error('The report of llvm-cov names none of the sources');
	return found;
}

module.exports = { read };
