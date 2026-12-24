// packages/analysis/optimizer/tests/web/unit/page_corpus.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Corpus Tests
 * DESCRIPTION:
 * Holds what the « Prepare » view says about the text the search reads: the
 * report of « Typed with the Ergopti+ shortcuts » after a run's start, and the
 * corpus picker.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, change, fire, openPage, said, settle } = require('../support/optimizer_page.js');

// ====================================
// ======= 1/ Helpers =================
// ====================================

/** Picks « Your own text » and types it, past the pause the page waits. */
async function type(page, text) {
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), text);
	await page.clock.advance(400);
}

/** A run started as far as the text being typed with the hotstrings of the app. */
async function runWithShortcuts(start) {
	const host = {
		loadHotstrings: async () => ({
			sections: [],
			personal: [{ trigger: 'ch★', output: 'chat', is_word: false, auto_expand: true }]
		})
	};
	const page = openPage({ host });
	change(page.$('lo-start'), start);
	await type(page, TEXT);
	change(page.$('lo-shortcuts'), true);
	fire(page.$('lo-run'), 'click');
	await settle();
	return page;
}

const report = (layouts) => {
	const sentence = said('layout_analysis.plus_typing.report', {
		replaced: '1',
		saved: '1',
		share: '0.5',
		undos: '0'
	});
	if (!layouts) return sentence;
	return `${sentence} ${said('layout_analysis.plus_typing.trigger_not_typeable', { layouts })}`;
};
const savings = (page) =>
	page.$('lo-shortcuts-savings-list').children.map((item) => item.textContent);

// ====================================
// ======= 2/ Ergopti+ shortcuts ======
// ====================================

test('a run typed with the shortcuts reports them, the magic key and the presses saved', async () => {
	const page = await runWithShortcuts('azerty');

	assert.equal(page.$('lo-shortcuts').checked, true);
	assert.equal(
		page.$('lo-shortcuts-source').textContent,
		said('layout_analysis.plus_typing.source_host', { sections: 0, personal: 1 })
	);
	assert.equal(page.$('lo-shortcuts-report').textContent, report());
	assert.deepEqual(savings(page), [
		said('layout_analysis.plus_typing.saving', {
			layout: 'AZERTY (FR)',
			saved: '1',
			share: '0.4'
		})
	]);
	assert.equal(page.$('lo-shortcuts-magic').hidden, false);
	assert.equal(
		page.$('lo-shortcuts-magic').textContent,
		said('layout_optimizer.plus_typing.magic_char', { char: 'ù', layout: 'AZERTY (FR)' })
	);
});

test('a start that cannot type the magic key is named and counts no saving', async () => {
	const page = await runWithShortcuts('bepo');

	assert.equal(page.$('lo-shortcuts-report').textContent, report('bépo (★ ×1)'));
	assert.deepEqual(savings(page), []);
	assert.equal(
		page.$('lo-shortcuts-magic').textContent,
		said('layout_optimizer.plus_typing.magic_char', { char: '★', layout: 'bépo' })
	);
});

test('switching the shortcuts off takes the magic key line and the report away', async () => {
	const page = await runWithShortcuts('azerty');

	change(page.$('lo-shortcuts'), false);

	assert.equal(page.$('lo-shortcuts-magic').hidden, true);
	assert.equal(page.$('lo-shortcuts-magic').textContent, '');
	assert.equal(page.$('lo-shortcuts-report').hidden, true);
});

test('before a run the option shows no magic key line', () => {
	const page = openPage();

	change(page.$('lo-shortcuts'), true);

	assert.equal(page.$('lo-shortcuts').checked, true);
	assert.equal(page.$('lo-shortcuts-report').textContent, said('layout_analysis.plus_typing.none'));
	assert.equal(page.$('lo-shortcuts-magic').hidden, true);
	assert.equal(page.$('lo-shortcuts-magic').textContent, '');
});

test('a corpus the shortcuts cannot type says why beside the option', async () => {
	const page = openPage();
	page.api.setCorpus({ id: 'keys', title: 'My keys', tables: page.E.ngramsFromText(TEXT) });
	change(page.$('lo-corpus'), 'keys');
	change(page.$('lo-shortcuts'), true);

	fire(page.$('lo-run'), 'click');
	await settle();

	assert.equal(
		page.$('lo-shortcuts-report').textContent,
		said('layout_analysis.plus_typing.error.corpus_already_typed')
	);
	assert.equal(page.$('lo-shortcuts-magic').hidden, true);
});

// ====================================
// ======= 3/ The corpus picker =======
// ====================================

const offered = (page) => page.$('lo-corpus').options.map((option) => option.value);

test('the picker opens on the default text and offers the reader’s own first', () => {
	const page = openPage();

	assert.equal(page.$('lo-corpus').value, 'fr_swann');
	assert.equal(offered(page)[0], 'custom');
	assert.equal(page.$('lo-corpus').options[0].textContent, said('layout_optimizer.corpus.custom'));
	assert.equal(page.$('lo-custom').hidden, true);
});

test('the languages of the picker are named in the page’s language', () => {
	const page = openPage({
		before: (window) => {
			window._i18n_strings['_meta.locale'] = 'fr';
		}
	});
	const groups = page.$('lo-corpus').querySelectorAll('optgroup');

	assert.equal(groups[1].label, 'Français');
});

test('the host’s corpora come first and the text box follows « Your own text » only', () => {
	const page = openPage();
	page.api.setCorpus({ id: 'keys', title: 'My keys', tables: page.E.ngramsFromText(TEXT) });

	assert.deepEqual(offered(page).slice(0, 2), ['keys', 'custom']);
	assert.equal(page.$('lo-corpus').options[0].textContent, 'My keys');
	change(page.$('lo-corpus'), 'custom');
	assert.equal(page.$('lo-custom').hidden, false);
	change(page.$('lo-corpus'), 'keys');
	assert.equal(page.$('lo-custom').hidden, true);
});

test('the text chosen stays chosen when the language arrives', () => {
	const page = openPage();
	change(page.$('lo-corpus'), 'fr_zola_germinal');

	fire(page.document, 'i18n:applied');

	assert.equal(page.$('lo-corpus').value, 'fr_zola_germinal');
});
