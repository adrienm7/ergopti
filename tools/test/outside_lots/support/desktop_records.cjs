// tools/test/outside_lots/support/desktop_records.cjs

/**
 * ==============================================================================
 * MODULE: Desktop Launch Records
 * DESCRIPTION:
 * What the hosted Windows and macOS starts leave when they passed, in a folder of the
 * case.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const OTHER = '7'.repeat(64);

/** Runs a case in a folder of its own, some variables of the environment set. */
function inFolder(variables, act) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-launch-record-'));
	const before = { ...process.env };
	Object.assign(process.env, variables);
	try {
		return act((name) => path.join(folder, name), folder);
	} finally {
		for (const name of Object.keys(variables))
			if (before[name] === undefined) delete process.env[name];
			else process.env[name] = before[name];
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

const write = (file, value) => fs.writeFileSync(file, JSON.stringify(value));

module.exports = { OTHER, inFolder, write };
