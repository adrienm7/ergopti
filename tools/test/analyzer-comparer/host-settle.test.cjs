// tools/test/analyzer-comparer/host-settle.test.cjs

/**
 * ==============================================================================
 * MODULE: A Settled Comparer Has Compared
 * DESCRIPTION:
 * The pages a test file mounted earlier keep listening to the fingering editor,
 * whose scripts load once, and compare again beside the page under test, in the
 * same document. One of them ending first must not pass for the end of the
 * page's own comparison: that failed « compared again » on a loaded machine.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, someLayouts } = require('../lib/comparer-mount.cjs');

async function main() {
	// An earlier page with one layout: it compares again in a single turn.
	await mount();
	const [only] = someLayouts(1);
	await mount({ saved: { selected: [only] } });
	// The page under test compares enough layouts to take several turns.
	const page = await mount({ saved: { selected: someLayouts(40) } });
	let count = 0;
	page.comparer.onResults(() => count++);
	const before = count;
	const select = page.one('#la-fingering select');
	select.value = 'angle';
	await page.fire(select, 'change');
	assert.equal(count, before + 1, 'settling waits for the page’s own comparison');
	console.log("the comparer's settling: OK");
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
