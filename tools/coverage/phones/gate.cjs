// tools/coverage/phones/gate.cjs

/**
 * ==============================================================================
 * MODULE: Phone Coverage Gate
 * DESCRIPTION:
 * Refuses a phone file that has more lines or branches no test runs than its ledger
 * admits, and a reason that no longer names anything. The two lists of a phone are
 * in its tests folder: coverage.json and coverage-reasons.json.
 *
 * USAGE:
 *     npm run test:android -- --places    # what no test runs and no reason explains
 *     npm run test:ios -- --places
 *     npm run test:android -- --raise     # writes the counts that went down
 *     npm run test:ios -- --raise
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const ledger = require('./ledger.cjs');

/**
 * Judges a measure, prints its summary and throws when something got worse.
 * @param {Record<string, object[]>} found ledger.places() by file.
 * @param {string} folder The tests folder of the phone, with its two lists.
 * @param {{raise?: boolean, places?: boolean}} [options] Writes what went down; prints each place left.
 */
function judge(found, folder, { raise = false, places = false } = {}) {
	const file = path.join(folder, ledger.LEDGER_FILE);
	const kept = JSON.parse(fs.readFileSync(file, 'utf8'));
	const reasons = JSON.parse(fs.readFileSync(path.join(folder, ledger.REASONS_FILE), 'utf8'));
	const judged = ledger.explain(found, reasons);
	if (places)
		for (const [name, list] of Object.entries(judged.open))
			for (const { line, at, missed } of list)
				console.log(`${name}:${line}: ${missed ? `(${missed}) ` : ''}${at}`);
	console.log(ledger.summary(judged));
	const against = ledger.problems(judged, kept.files);
	if (against.length > 0)
		throw new Error(
			`Code no test runs: add the test, or say why none can in ${ledger.REASONS_FILE}\n${against.join('\n')}`
		);
	if (!raise) return;
	const files = ledger.shrunk(judged, kept.files);
	fs.writeFileSync(file, `${JSON.stringify({ ...kept, files }, null, '\t')}\n`);
}

module.exports = { judge };
