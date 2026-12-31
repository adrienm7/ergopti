// tools/lib/host/while_present.cjs

/**
 * ==============================================================================
 * MODULE: Reading A File That May Leave
 * DESCRIPTION:
 * A scan lists the files of the checkout, then reads them one by one. Another
 * program may remove one of its own in between (a test's private runner): that
 * file is not source any more, and it must not end the scan.
 * ==============================================================================
 */

'use strict';

/**
 * Runs a read, unless its file is gone.
 * @template T
 * @param {() => T} read Reads one listed file.
 * @returns {T|undefined} What it gives, undefined for a file that is gone.
 * @throws {Error} Any other refusal: a file nobody could read was not checked.
 */
function whilePresent(read) {
	try {
		return read();
	} catch (error) {
		if (error.code === 'ENOENT') return undefined;
		throw error;
	}
}

module.exports = { whilePresent };
