// tools/test/analyzer-comparer/bug-shortcuts-ticked.test.cjs

/**
 * ==============================================================================
 * MODULE: Shortcuts Ticked on a Comparison Test
 * DESCRIPTION:
 * Ticking « typed with the shortcuts » while layouts are compared looked for
 * their savings before any was measured: the page stopped there, busy for ever.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');
const { say, nameOf, typeText } = require('./state-helpers.cjs');
require('./state-fast-ids.cjs');

const TEXT = 'bonjour bonjour bonjour le monde';

async function main() {
	const page = await mount({
		saved: { corpus: 'custom', selected: ['qwerty', 'bepo'] },
		host: {
			loadHotstrings: async () => ({
				sections: [],
				personal: [{ trigger: 'bj', output: 'bonjour' }]
			})
		}
	});
	await typeText(page, TEXT);
	const compared = () => page.text('la-status').match(/^(\d+)\s+layouts\s+compared/)[1];
	const savings = () =>
		page.all('#la-shortcuts-savings-list li').map((item) => item.textContent.split(':')[0].trim());
	assert.equal(compared(), '2');
	assert.equal(page.$('la-shortcuts-savings').hidden, true);

	await page.press('la-shortcuts');
	assert.equal(page.$('la-results').getAttribute('aria-busy'), 'false');
	assert.equal(compared(), '2');
	assert.equal(
		page.text('la-shortcuts-report'),
		say('layout_analysis.plus_typing.report', {
			replaced: '3',
			saved: '15',
			share: '46.9',
			undos: '0'
		})
	);
	assert.deepEqual(savings().sort(), [nameOf('bepo'), nameOf('qwerty')].sort());

	assert.equal(page.$('la-shortcuts-savings').hidden, false);

	await page.press('la-shortcuts');
	assert.equal(page.$('la-shortcuts-report').hidden, true, 'the text as written again');
	assert.equal(compared(), '2');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
