// tools/test/analyzer-comparer/host-dom-report.test.cjs

/**
 * ==============================================================================
 * MODULE: A Failed Assertion on an Element Stays Small
 * DESCRIPTION:
 * A node holds its whole document: printed whole in an assertion's message, it
 * ran a failing test out of memory instead of saying what failed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');

(async () => {
	const page = await mount();
	assert.throws(
		() => assert.equal(page.$('la-results'), page.$('la-weight-sfb')),
		(error) => error.message.length < 5000 && error.message.includes('la-weight-sfb')
	);
	console.log("the comparer's assertion messages: OK");
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
