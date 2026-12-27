// tools/test/lib/wine-batches.cjs

/**
 * ==============================================================================
 * MODULE: Which Test Files Share A Process Under Wine
 * DESCRIPTION:
 * Cuts the files of a run into batches of one AutoHotkey process each. A file
 * the ledger lists for a cause that outlives its tests has a process of its own:
 * « layout row native modifier flags », impossible under Wine, left its process
 * deaf to the keyboard, and the next test that typed was red in each full run.
 * ==============================================================================
 */

'use strict';

const ledger = require('./ahk-wine-ledger.cjs');

/**
 * Cuts files into batches, in their order.
 * @param {string[]} files Paths below windows/tests/, in the order to run them.
 * @param {number} size The most files one process runs.
 * @param {object} [listed] Ledger content; the tracked one by default.
 * @returns {string[][]} The files each process runs: the shared ones, then the lone ones.
 */
function batchesOf(files, size, listed = ledger.read()) {
	const isLone = (file) =>
		Object.values(listed.tests[file] ?? {}).some((cause) => listed.causes[cause].alone);
	const shared = files.filter((file) => !isLone(file));
	const batches = [];
	for (let index = 0; index < shared.length; index += size)
		batches.push(shared.slice(index, index + size));
	return [...batches, ...files.filter(isLone).map((file) => [file])];
}

module.exports = { batchesOf };
