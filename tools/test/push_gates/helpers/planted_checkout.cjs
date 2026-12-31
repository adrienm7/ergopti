// tools/test/push_gates/helpers/planted_checkout.cjs

/** The files of the checkout replaced by those of one test. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../../../lib/repo-paths.cjs');

/**
 * Puts these files in the checkout until the test ends.
 * @param {{mock: object}} t The test.
 * @param {Record<string, string>} files Texts by repository path.
 * @returns {string[]} The files read since, in order.
 */
function plantedCheckout(t, files) {
	const reads = [];
	const own = (file) => path.relative(REPO_ROOT, file).split(path.sep).join('/');
	t.mock.method(fs, 'existsSync', (file) => Object.hasOwn(files, own(file)));
	t.mock.method(fs, 'readFileSync', (file, encoding) => {
		assert.equal(encoding, 'utf8');
		reads.push(own(file));
		return files[own(file)];
	});
	return reads;
}

module.exports = { plantedCheckout };
