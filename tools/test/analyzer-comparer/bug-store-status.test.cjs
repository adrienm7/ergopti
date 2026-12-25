// tools/test/analyzer-comparer/bug-store-status.test.cjs

/**
 * ==============================================================================
 * MODULE: A Failed Host Store Stays Said
 * DESCRIPTION:
 * The host store fails while the layouts are still being compared: the message
 * was written first and the end of the comparison replaced it, so the reader
 * never learnt that their layouts were missing. The status line keeps it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, strings } = require('../lib/comparer-mount.cjs');

async function main() {
	const failure = strings('en')['layout_analysis.status.store_failed'];
	const page = await mount({
		host: { store: { list: () => Promise.reject(new Error('disk')) } }
	});
	await page.settle();
	assert.ok(page.text('la-status').includes(failure), page.text('la-status'));
	// A later comparison says it too: the layouts are still missing.
	await page.choose('la-keyboard', 'ansi');
	assert.ok(page.text('la-status').endsWith(` ${failure}`), page.text('la-status'));
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
