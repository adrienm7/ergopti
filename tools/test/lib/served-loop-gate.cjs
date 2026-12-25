// tools/test/lib/served-loop-gate.cjs

/**
 * ==============================================================================
 * MODULE: Another Text Served As The Loop Gate
 * DESCRIPTION:
 * The menu readers borrow the comment masker of the AHK loop capture gate by
 * reading its source. Their tests serve them a moved or damaged one.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const GATE = path.join(__dirname, '..', 'test-ahk-loop-capture.cjs');
const gate = fs.readFileSync(GATE, 'utf8');
const start = gate.indexOf('function codeLines(src) {');
const masker = gate.slice(start, gate.indexOf('/**', start));

/** What `judge` answers while `text` is read in place of the loop gate. */
function servedBy(text, judge) {
	const { readFileSync } = fs;
	fs.readFileSync = (file, ...rest) =>
		path.resolve(String(file)) === GATE ? text : readFileSync.call(fs, file, ...rest);
	try {
		return judge();
	} finally {
		fs.readFileSync = readFileSync;
	}
}

module.exports = { gate, masker, servedBy };
