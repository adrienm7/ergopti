// tools/test/analyzer-comparer/state-texts.test.cjs

/**
 * ==============================================================================
 * MODULE: The Texts the Comparer Types
 * DESCRIPTION:
 * The pasted text's tables, the two texts of « My typing » and a text typed
 * with the Ergopti+ shortcuts.
 * ==============================================================================
 */

'use strict';

require('./state-fast-ids.cjs');
const assert = require('node:assert/strict');
const { mount, corpusOf, read } = require('../lib/comparer-mount.cjs');
const { say, ticked, nameOf, typeText, IDLE } = require('./state-helpers.cjs');

/** The pasted text is counted once, with its words and its analysers' counts. */
async function pastedText() {
	const E = read('LAYOUT_ANALYSIS');
	const text = 'the cat and the hat';
	const counted = () => ({
		...E.ngramsFromText(text),
		analysers: read('window.LAYOUT_ANALYSER_SCORES').textTables(text)
	});
	const kept = { hash: E.hashText(text), tables: counted(), words: { marker: 1 } };
	const p = await mount({ saved: { ...IDLE, custom: kept } });
	const paste = async (content) => {
		await typeText(p, content);
		return p.saved().custom;
	};
	const chars = () => p.text('la-status').match(/on\s+([\d,]+)\s+characters/)[1];
	assert.deepEqual((await paste(`  ${text}  `)).words, { marker: 1 }, 'the same text is kept');
	assert.equal(chars(), String(E.prepareNgrams(E.ngramsFromText(text)).totalChars));
	const words = JSON.parse(JSON.stringify(E.wordsFromText(text)));
	const other = await paste(`${text} sat`);
	assert.equal(other.hash, E.hashText(`${text} sat`));
	assert.equal(other.words.sat, 1);
	assert.ok(other.tables.analysers, 'the analysers’ own counts are kept with it');
	assert.equal(await paste('   '), null, 'an emptied field forgets the text');
	assert.equal(p.text('la-status'), say('layout_analysis.status.empty'));

	// A text saved by an older visit without its words or analysers is counted again.
	for (const stale of [
		{ hash: E.hashText(text), tables: counted() },
		{ hash: E.hashText(text), tables: E.ngramsFromText(text), words: { marker: 1 } }
	]) {
		const q = await mount({ saved: { ...IDLE, custom: stale } });
		await typeText(q, text);
		assert.deepEqual(q.saved().custom.words, words);
		assert.ok(q.saved().custom.tables.analysers);
	}
}

/** « My typing » brings two texts; the mode picks which each layout types. */
async function textModes() {
	const typed = corpusOf('my_typing', 'aaaa bbbb cccc dddd').tables;
	typed.final = corpusOf('final', 'eeee ffff').tables;
	const sample = corpusOf('sample', 'abc abc');
	sample.tables.final = corpusOf('final', 'abcdefgh').tables;
	const p = await mount({
		saved: { corpus: 'my_typing', selected: ['qwerty'], plus: ['bepo'], textMode: 'final' },
		host: { corpora: [{ id: 'my_typing', tables: typed }, sample] }
	});
	const E = read('LAYOUT_ANALYSIS');
	const total = (tables) => String(E.prepareNgrams(tables).totalChars);
	const status = () =>
		p
			.text('la-status')
			.match(/^(\d+)\s+layouts\s+compared\s+on\s+([\d,]+)\s/)
			.slice(1);
	assert.deepEqual(status(), ['1', total(typed.final)]);
	assert.equal(p.$('la-text-mode-field').hidden, false);
	assert.equal(p.$('la-text-mode').disabled, false);
	assert.equal(p.text('la-text-mode-info'), say('layout_analysis.text_mode.info_final'));
	await p.choose('la-text-mode', 'typed');
	assert.deepEqual(status(), ['1', total(typed)]);
	await p.choose('la-text-mode', 'mixed');
	// The « + » layout joins the ticked one; the others type the final text.
	assert.deepEqual(status(), ['2', total(typed.final)]);
	await p.choose('la-corpus', 'sample');
	assert.equal(p.$('la-text-mode-field').hidden, true);
	assert.deepEqual(status(), ['1', total(sample.tables)], 'one text everywhere else');
}

/** Typed with the Ergopti+ shortcuts: the host's hotstrings, the report. */
async function shortcuts() {
	const E = read('LAYOUT_ANALYSIS');
	const text = 'bonjour bonjour bonjour le monde';
	const host = {
		corpora: [corpusOf('sample', text)],
		loadHotstrings: async () => ({
			sections: [],
			personal: [{ trigger: 'bj', output: 'bonjour' }]
		})
	};
	const p = await mount({ saved: { corpus: 'custom', selected: ['qwerty'] }, host });
	const report = () => [p.$('la-shortcuts-report').hidden, p.text('la-shortcuts-report')];
	await p.press('la-shortcuts');
	assert.equal(p.saved().plusTyping, true);
	assert.deepEqual(
		report(),
		[false, say('layout_analysis.plus_typing.error.corpus_text_unavailable')],
		'an empty pasted text cannot be typed'
	);
	await p.choose('la-corpus', 'sample');
	assert.equal(
		report()[1],
		say('layout_analysis.plus_typing.error.corpus_already_typed'),
		'the host’s corpus already holds the keys typed'
	);
	assert.equal(p.text('la-status'), say('layout_analysis.plus_typing.error.corpus_already_typed'));
	await p.choose('la-corpus', 'custom');
	await typeText(p, text);
	assert.equal(
		report()[1],
		say('layout_analysis.plus_typing.report', {
			replaced: '3',
			saved: '15',
			share: '46.9',
			undos: '0'
		})
	);
	const count = () => p.text('la-status').match(/on\s+([\d,]+)\s+characters/)[1];
	assert.ok(Number(count()) < E.prepareNgrams(E.ngramsFromText(text)).totalChars, count());
	assert.equal(p.$('la-shortcuts-savings').hidden, false);
	assert.equal(p.all('#la-shortcuts-savings-list li').length, 1);
	assert.ok(p.text('la-shortcuts-savings-list').startsWith(nameOf('qwerty')));
	await p.press('la-shortcuts');
	assert.equal(p.saved().plusTyping, false);
	assert.equal(report()[0], true);
	assert.equal(Number(count()), E.prepareNgrams(E.ngramsFromText(text)).totalChars);

	// Without a host the visitor ticks the sections, which are saved.
	const site = await mount({ saved: { corpus: 'custom', selected: ['qwerty'] } });
	await site.press('la-shortcuts');
	const box = site.one('#la-shortcuts-list input');
	await site.press(box);
	assert.deepEqual(site.saved().plusSections, [box.value]);
}

async function main() {
	// The first mount loads the page scripts the helpers read.
	await mount({ saved: IDLE });
	await pastedText();
	await textModes();
	await shortcuts();
	console.log('[OK] the Comparer’s texts');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
