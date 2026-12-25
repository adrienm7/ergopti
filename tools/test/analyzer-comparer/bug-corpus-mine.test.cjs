// tools/test/analyzer-comparer/bug-corpus-mine.test.cjs

/**
 * ==============================================================================
 * MODULE: The Mark of the Reader's Own Typing
 * DESCRIPTION:
 * The corpus list is marked while « My typing » is compared. The mark was set
 * only when the list was built, so choosing another text left it on, and
 * choosing « My typing » by hand left it off.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf } = require('../lib/comparer-mount.cjs');

async function main() {
	// The host's corpora are built once the page's engine is there.
	const page = await mount({
		saved: { corpus: 'custom' },
		host: { corpora: [] }
	});
	const marked = () => page.$('la-corpus').classList.contains('la-corpus-mine');
	page.comparer.setCorpus({
		id: 'my_typing',
		tables: corpusOf('typing').tables,
		default: true
	});
	await page.settle();
	assert.equal(page.$('la-corpus').value, 'my_typing');
	assert.equal(marked(), true);
	await page.choose('la-corpus', 'custom');
	assert.equal(marked(), false, 'another text is not marked');
	await page.choose('la-corpus', 'my_typing');
	assert.equal(marked(), true, 'the reader’s own choice is');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
