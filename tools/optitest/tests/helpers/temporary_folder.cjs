// tests/helpers/temporary_folder.cjs

/** A folder that goes with its test. */
'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { temporaryPrefix } = require('../../src/identity.cjs');

/**
 * Makes the folder.
 * @param {{after: Function}} t The test.
 * @param {string} purpose What it holds.
 * @returns {string} Its real path.
 */
function temporaryFolder(t, purpose) {
	const folder = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), temporaryPrefix(purpose))));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true, maxRetries: 5 }));
	return folder;
}

module.exports = { temporaryFolder };
