// tools/test/analyzer-comparer/corpus-words.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Word Tables of the Built-in Corpora Test
 * DESCRIPTION:
 * A built-in corpus ships its words with its tables. Typed with the drivers'
 * shortcuts, only its text is read: a trace opens words once the tables are
 * loaded, and none before.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, mount } = require('../lib/comparer-mount.cjs');
require('./state-fast-ids.cjs');

const CORPUS = 'en_carroll_alice';
const TEXT = 'the bed was red and the cat fed';

/** The page on its trace of « ed », one finger on QWERTY, typed with the shortcuts. */
const openTyped = () =>
	mount({
		saved: {
			corpus: CORPUS,
			selected: ['qwerty'],
			tab: 'trace',
			traceText: 'ed',
			plusTyping: true
		},
		host: {
			loadCorpusText: async () => TEXT,
			loadHotstrings: async () => ({
				sections: [],
				personal: [{ trigger: 'zz', output: 'the' }]
			}),
			loadCorpus: async (id) => {
				const E = read('LAYOUT_ANALYSIS');
				window.LAYOUT_ANALYSIS_CORPORA = {
					[id]: { ...E.ngramsFromText(TEXT), words: { bed: 1, red: 1, fed: 1 } }
				};
			}
		}
	});

/** The buttons that open the words of a penalized pair. */
const openers = (page) => page.$('la-trace-out').querySelectorAll('.la-trace-words-button').length;

async function main() {
	const page = await openTyped();
	assert.equal(window.LAYOUT_ANALYSIS_CORPORA, undefined, 'the text alone was read');
	assert.ok(page.$('la-trace-out').querySelector('.la-trace-groups li'), 'the pair is penalized');
	assert.equal(openers(page), 0);

	await page.press('la-shortcuts');
	assert.equal(openers(page), 1, 'the tables loaded bring the words');

	// Another corpus typed with the shortcuts, its tables not loaded, has none.
	await page.press('la-shortcuts');
	assert.equal(openers(page), 1, 'the words loaded stay');
	await page.choose('la-corpus', 'en_austen_pride');
	assert.equal(openers(page), 0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
