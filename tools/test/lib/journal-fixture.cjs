// tools/test/lib/journal-fixture.cjs

/** A JS suite timing journal with one passed, one red and one interrupted check. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');

/**
 * Writes the journal as run-js-suite.cjs leaves it when it is killed.
 * @param {string} folder Folder of one runner; created when absent.
 */
function writeJournal(folder) {
	const rows = [
		{ type: 'start', check_id: 'ok' },
		{ type: 'result', check_id: 'ok', status: 'PASS' },
		{ type: 'start', check_id: 'red' },
		{ type: 'result', check_id: 'red', status: 'FAIL' },
		{ type: 'start', check_id: 'killed' }
	];
	fs.mkdirSync(folder, { recursive: true });
	fs.writeFileSync(
		path.join(folder, 'timings.ndjson'),
		rows.map((row) => JSON.stringify(row)).join('\n')
	);
}

module.exports = { writeJournal };
