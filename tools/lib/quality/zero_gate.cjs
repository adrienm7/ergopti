// tools/lib/quality/zero_gate.cjs

/**
 * ==============================================================================
 * MODULE: Gate Of A Rule Without Exceptions
 * DESCRIPTION:
 * The end of a literal ratchet: once nothing is left to migrate, its ledger goes
 * and every place found is refused, with its file and line.
 *
 * FEATURES & RATIONALE:
 * 1. Same scan as a ratchet (literal-ratchet.cjs): the tracked text files outside
 *    the exempt globs, or those of the change alone when verify-change scopes it.
 * 2. The self-test runs first at every check, so the gate cannot pass while blind.
 * ==============================================================================
 */

'use strict';

const { changeScope, readText, scannedFiles } = require('./literal-ratchet.cjs');

/** How many places one run prints. */
const SHOWN = 200;

/**
 * Lists the places of one file, each with its line.
 * @param {string} file Repository-relative path.
 * @param {(file: string, text: string) => {kind: string, index: number, match: string}[]} find
 * @returns {string[]}
 */
function placesOf(file, find) {
	const text = readText(file);
	if (text === null) return [];
	return find(file, text).map(
		({ kind, index, match }) =>
			`${file}:${text.slice(0, index).split('\n').length} ${kind} ${JSON.stringify(match)}`
	);
}

/**
 * Runs the gate from the command line: the check, or `--self-test` alone.
 * @param {{name: string, hint: string, exemptGlobs: string[], exemptFiles: string[],
 *   find: (file: string, text: string) => {kind: string, index: number, match: string}[],
 *   selfTest: () => void}} gate The hint tells the author how to write the place instead.
 */
function runZeroGate(gate) {
	gate.selfTest();
	if (process.argv.includes('--self-test')) {
		console.log(`${gate.name}: self-test passed (planted literals fail the gate).`);
		return;
	}
	const scope = changeScope();
	const files = scannedFiles(gate, scope);
	const places = files.flatMap((file) => placesOf(file, gate.find));
	if (places.length > 0) {
		console.error(`${gate.name}: ${places.length} place(s); ${gate.hint}:`);
		for (const place of places.slice(0, SHOWN)) console.error(`  ${place}`);
		process.exitCode = 1;
		return;
	}
	console.log(`${gate.name}: ok, none in ${files.length} file(s)${scope ? ' of the change' : ''}.`);
}

module.exports = { placesOf, runZeroGate };
