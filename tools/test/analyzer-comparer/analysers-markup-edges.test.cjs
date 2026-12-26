// tools/test/analyzer-comparer/analysers-markup-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Tab Bar Holds Its Entries Alone
 * DESCRIPTION:
 * Nothing is written between the entries of the list of tabs: a reader would
 * meet it as words of the bar.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');

(async () => {
	await mount();
	const parsed = new DOMParser().parseFromString(window.LAYOUT_ANALYSIS_TABS('la', null));
	const list = parsed.querySelector('ul');
	assert.ok(list.querySelectorAll('li').length > 1);
	assert.equal(list.textContent.trim(), '');
	console.log("the comparer's tab bar: OK");
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
