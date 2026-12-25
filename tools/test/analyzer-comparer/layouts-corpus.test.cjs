// tools/test/analyzer-comparer/layouts-corpus.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Corpus List
 * DESCRIPTION:
 * The corpus list with the user's own texts, « My typing » as it is read, the
 * text mode and what each corpus says of itself.
 *
 * FEATURES & RATIONALE:
 * 1. The app's events and host API bring the corpora, as in its Studio window.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, read } = require('../lib/comparer-mount.cjs');
const { say, BUILTINS, trim, ranking, run } = require('./layouts-helpers.cjs');

const options = (select) => select.options.map((option) => [option.value, option.textContent]);
const mine = (page) => options(page.$('la-corpus').querySelector('optgroup'));
const info = (page) => page.text('la-corpus-info');
const typing = (page) => page.$('la-corpus').querySelector('option[value="my_typing"]');
const marked = (page) => page.$('la-corpus').classList.contains('la-corpus-mine');
const builtin = (id) => read('LAYOUT_ANALYSIS_DATA').corpora.find((corpus) => corpus.id === id);

/** A built-in corpus's line: its size, licence and attributed source. */
const described = (id) => {
	const entry = builtin(id);
	return say('corpus.info', {
		chars: read('window.LAYOUT_ANALYSIS_INFO').format(entry.characters, 0),
		licence: entry.licence,
		source: `${entry.attribution} — ${entry.source}`
	});
};

/** The app's state of its keystats read. */
async function reading(page, detail) {
	page.document.dispatchEvent(new CustomEvent('studio-ngrams-state', { detail }));
	await page.settle();
}

/** The list at start: the host's and the pasted text, then the built-in ones. */
async function atStart({ page }) {
	assert.deepEqual(mine(page), [
		['sample', 'Corpus sample'],
		['custom', say('corpus.custom')]
	]);
	assert.equal(page.$('la-corpus').value, 'sample');
	assert.equal(page.$('la-corpus').querySelectorAll('option').length, 2 + BUILTINS.length);
	assert.equal(info(page), say('corpus.private'));
	assert.equal(page.$('la-custom').hidden, true);
	const extensions = read('window.LAYOUT_ANALYSIS_FILES').FILE_EXTENSIONS;
	const formats = extensions.map((extension) => extension.toUpperCase()).join(', ');
	assert.equal(page.text('la-file-formats'), say('corpus.file_formats', { formats }));
	assert.equal(page.$('la-text-mode-field').hidden, true);
}

/** « My typing » listed, greyed, while the app reads it or when it cannot. */
async function greyedWhileRead({ page }) {
	await reading(page, { state: 'loading' });
	assert.deepEqual(mine(page)[0], ['my_typing', say('corpus.my_typing_loading')]);
	assert.equal(typing(page).disabled, true);
	assert.equal(typing(page).title, '');
	await reading(page, { state: 'failed', reason: 'locked file' });
	assert.deepEqual(mine(page)[0], ['my_typing', say('corpus.my_typing_unavailable')]);
	assert.equal(typing(page).disabled, true);
	assert.equal(typing(page).title, 'locked file');
	await reading(page, null);
	assert.equal(typing(page), null);
	await reading(page, { state: 'loading' });
}

/** Read: it takes the greyed entry's place, is chosen and marked, with its mode. */
async function typingArrives({ page, typed, seen }) {
	assert.equal(marked(page), false);
	page.document.dispatchEvent(new CustomEvent('studio-ngrams', { detail: typed.tables }));
	await page.settle();
	assert.deepEqual(mine(page), [
		['my_typing', say('corpus.my_typing')],
		['sample', 'Corpus sample'],
		['custom', say('corpus.custom')]
	]);
	assert.equal(typing(page).disabled, false);
	assert.equal(page.$('la-corpus').value, 'my_typing');
	assert.equal(marked(page), true);
	assert.equal(info(page), say('corpus.private'));
	const select = page.$('la-text-mode');
	assert.equal(page.$('la-text-mode-field').hidden, false);
	assert.deepEqual([select.value, select.disabled], ['final', false]);
	assert.equal(page.text('la-text-mode-info'), say('text_mode.info_final'));
	const E = read('LAYOUT_ANALYSIS');
	assert.deepEqual(seen.tables.chars, E.prepareNgrams(typed.tables.final).chars);
	await page.choose('la-text-mode', 'typed');
	await page.choose('la-corpus', 'sample');
	assert.equal(page.$('la-text-mode-field').hidden, true);
	// The list drawn again keeps the mark for « My typing » alone.
	await reading(page, null);
	assert.equal(marked(page), false);
}

/** A read with its own title keeps it, and one of a single text greys the mode. */
async function titleAndOneText({ page, typed }) {
	page.comparer.setCorpus({ id: 'my_typing', title: 'Last week', tables: typed.tables.final });
	await page.settle();
	await page.choose('la-corpus', 'my_typing');
	assert.deepEqual(mine(page)[0], ['my_typing', 'Last week']);
	assert.equal(page.$('la-text-mode').disabled, true);
	assert.equal(page.text('la-text-mode-info'), say('text_mode.one_text'));
	assert.deepEqual(options(page.$('la-blend-corpus-0'))[0], ['my_typing', 'Last week']);
	page.comparer.setCorpus({ id: 'my_typing', tables: typed.tables });
	await page.settle();
	const first = options(page.$('la-blend-corpus-0'))[0];
	assert.deepEqual(first, ['my_typing', say('corpus.my_typing')]);
}

/** A built-in corpus names its licence and source, a word list its limit. */
async function corpusInfo({ page }) {
	await page.choose('la-corpus', 'fr_swann');
	assert.equal(info(page), described('fr_swann'));
	await page.choose('la-corpus', 'en_subtitles_words');
	const words = `${described('en_subtitles_words')} ${say('corpus.word_list')}`;
	assert.equal(info(page), words);
	// The pasted text's field, only when it is chosen.
	await page.choose('la-corpus', 'custom');
	assert.equal(page.$('la-custom').hidden, false);
	assert.equal(info(page), say('corpus.local'));
}

async function corpusList() {
	let typed;
	const page = await mount({
		saved: { selected: ['qwerty'], textMode: 'final' },
		before: () => {
			trim();
			typed = corpusOf('my_typing', 'abc abc abc');
			delete typed.title;
			typed.tables.final = corpusOf('final', 'xyz xyz xyz').tables;
			globalThis.LAYOUT_ANALYSIS_HOST.corpora = [corpusOf('sample', 'the cat sat')];
		}
	});
	const context = { page, typed, seen: ranking(page) };
	for (const step of [atStart, greyedWhileRead, typingArrives, titleAndOneText, corpusInfo])
		await step(context);
}

run('layouts-corpus', [corpusList]);
