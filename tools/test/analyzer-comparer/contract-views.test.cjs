// tools/test/analyzer-comparer/contract-views.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Names Of Every View
 * DESCRIPTION:
 * Every view of the page, opened in turn: each element it builds has a name a
 * browser accepts (the test DOM refuses others) and each class it gives is one
 * its style sheet can name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');

// A class a style sheet can name without escaping.
const CLASS_NAME = /^[a-z][a-z0-9_-]*$/i;

async function main() {
	const page = await mount({
		search: '?details=qwerty&versus=bepo',
		saved: {
			selected: ['qwerty', 'azerty', 'bepo', 'ergopti'],
			heats: { count: 2 },
			userMetrics: [{ id: 'm1', name: 'Mine', window: 'bigram', query: 'same_finger & !same_key' }]
		}
	});
	const views = [...read('window.LAYOUT_ANALYSIS_MARKUP').matchAll(/ id="view_(\w+)"/g)].map(
		([, view]) => view
	);
	const strangers = new Map();
	for (const view of views) {
		await page.openView(view);
		for (const node of page.root.querySelectorAll('*'))
			for (const name of (node.getAttribute('class') || '').split(/\s+/))
				if (name && !CLASS_NAME.test(name)) strangers.set(name, `${view} ${node.localName}`);
	}
	assert.deepEqual([...strangers], []);
	console.log('comparer views names: ok');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
