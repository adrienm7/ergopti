// tools/test/analyzer-comparer/host-controls-text.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's text and board controls
 * DESCRIPTION:
 * The corpus, text mode, keyboard, format, pasted text and file controls, and
 * what the page then shows and saves.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	open,
	words,
	read,
	corpusOf,
	SAMPLE,
	tr,
	watch,
	item,
	input
} = require('./host-helpers.cjs');

const FORMAT_KEY = 'ergopti.studio.keyboard_format.v1';
const values = (select) => select.options.map((option) => option.value);
const labels = (select) => select.options.map((option) => option.textContent);
const ticked = (page) =>
	page
		.all('.la-layout-item')
		.filter((item) => item.querySelector('.la-layout input').checked)
		.map((item) => item.querySelector('.la-layout-name').textContent)
		.sort();

/** A « My typing » of two texts, the final one shorter. */
function typingCorpus() {
	const keys = corpusOf('my_typing', SAMPLE.repeat(3));
	keys.tables.final = corpusOf('final', SAMPLE).tables;
	keys.title = 'Typed';
	return keys;
}

async function corpusAndTextMode() {
	const page = await open({
		host: { corpora: [corpusOf('sample'), corpusOf('second', SAMPLE), typingCorpus()] }
	});
	const seen = watch(page);
	const chars = () => seen.tables.totalChars;
	const whole = chars();

	await page.choose('la-corpus', 'second');
	assert.equal(page.saved().corpus, 'second');
	assert.ok(chars() < whole, 'the second corpus is compared');
	assert.equal(page.$('la-custom').hidden, true);
	assert.equal(page.$('la-text-mode-field').hidden, true);
	assert.equal(page.all('.la-plus').length, 0);

	// « My typing » brings its mode control; its boxes « + » come with the mixed mode.
	await page.choose('la-corpus', 'my_typing');
	assert.equal(page.$('la-text-mode-field').hidden, false);
	const keysTyped = chars();
	await page.choose('la-text-mode', 'mixed');
	assert.equal(page.saved().textMode, 'mixed');
	assert.equal(page.all('.la-plus').length, 5);
	assert.ok(chars() < keysTyped, 'the mixed mode types the final text');

	// Leaving « My typing » drops the boxes, coming back lists them again.
	await page.choose('la-corpus', 'sample');
	assert.equal(page.all('.la-plus').length, 0);
	await page.choose('la-corpus', 'my_typing');
	assert.equal(page.all('.la-plus').length, 5);

	await page.choose('la-text-mode', 'typed');
	assert.equal(page.saved().textMode, 'typed');
	assert.equal(page.all('.la-plus').length, 0);
	assert.equal(chars(), keysTyped);

	// The pasted text shows its field, and compares nothing while it is empty.
	await page.choose('la-corpus', 'custom');
	assert.equal(page.$('la-custom').hidden, false);
	assert.equal(page.text('la-corpus-info'), tr('layout_analysis.corpus.local'));
	assert.equal(page.text('la-status'), tr('layout_analysis.status.empty'));
}

async function formats() {
	const page = await open({ saved: null });
	const seen = watch(page);
	const format = page.$('la-format');
	const usual = format.value;
	assert.throws(() => page.api.setFormat('90'), Error);
	page.api.setFormat(usual);
	await page.settle();
	assert.equal(seen.count, 1, 'the same format changes nothing');
	assert.equal(page.localStorage.getItem(FORMAT_KEY), null);

	page.api.setFormat('65');
	await page.settle();
	assert.equal(format.value, '65');
	assert.equal(page.localStorage.getItem(FORMAT_KEY), '65');
	assert.equal(seen.count, 2);
	assert.equal(
		page.$('la-undo').getAttribute('aria-label'),
		tr('edit_history.undo_step', { step: tr('edit_history.step.format') })
	);
	await page.press('la-undo');
	assert.equal(format.value, usual);
}

async function keyboardAndFormat() {
	const page = await open({
		saved: { selectionChosen: false, keyboard: 'iso' },
		before: (p) => p.localStorage.setItem(FORMAT_KEY, '75')
	});
	const DATA = read('LAYOUT_ANALYSIS_DATA');
	const E = read('LAYOUT_ANALYSIS');
	const keyboards = Object.keys(DATA.model.keyboards);
	assert.deepEqual(values(page.$('la-keyboard')), keyboards);
	assert.deepEqual(
		labels(page.$('la-keyboard')),
		keyboards.map((id) => tr(`layout_analysis.keyboard.${id}`))
	);
	assert.equal(page.$('la-keyboard').value, 'iso');
	const formats = E.keyboardFormats().map((entry) => entry.id);
	assert.deepEqual(values(page.$('la-format')), formats);
	assert.deepEqual(
		labels(page.$('la-format')),
		formats.map((id) => tr(`layout_analysis.format.${id}`))
	);
	assert.equal(page.$('la-format').value, '75');

	// An untouched selection follows the board: Ergopti's twin of the other one.
	assert.deepEqual(ticked(page), ['Ergo-L', 'Ergopti', 'QWERTY (US)', 'bépo']);
	const seen = watch(page);
	const drawn = page.$('la-fingering').innerHTML;
	await page.choose('la-keyboard', 'ansi');
	assert.equal(page.saved().keyboard, 'ansi');
	assert.equal(seen.context.keyboard, 'ansi');
	assert.deepEqual(ticked(page), ['Ergo-L', 'Ergopti ANSI', 'QWERTY (US)', 'bépo']);
	assert.notEqual(page.$('la-fingering').innerHTML, drawn, 'the fingering follows the board');

	const before = seen.count;
	await page.choose('la-format', '60');
	assert.equal(page.localStorage.getItem(FORMAT_KEY), '60');
	assert.equal(seen.count, before + 1);

	// A selection the visitor made stays theirs on another board.
	await page.press('la-clear');
	page.all('.la-layout input')[0].click();
	await page.settle();
	const chosen = ticked(page);
	await page.choose('la-keyboard', 'iso');
	assert.deepEqual(ticked(page), chosen);
}

/** Timers the test fires itself, to read a debounce. */
function fakeTimers() {
	const real = [global.setTimeout, global.clearTimeout];
	const timers = new Map();
	let next = 1;
	global.setTimeout = (run, delay) => {
		timers.set(next, { run, delay });
		return next++;
	};
	global.clearTimeout = (id) => timers.delete(id);
	return {
		timers,
		restore: () => ([global.setTimeout, global.clearTimeout] = real)
	};
}

async function pastedTextAndFiles() {
	const page = await open({ saved: { corpus: 'custom' } });
	const FILES = read('LAYOUT_ANALYSIS_FILES');

	// Only the text left after the reader stops typing is read.
	const clock = fakeTimers();
	try {
		await input(page, 'la-text', 'first words');
		await input(page, 'la-text', 'other words here');
		assert.equal(clock.timers.size, 1, 'the earlier read is cancelled');
		const [timer] = clock.timers.values();
		assert.equal(timer.delay, FILES.TEXT_DEBOUNCE_MS);
		assert.equal(page.saved().custom, undefined);
		timer.run();
	} finally {
		clock.restore();
	}
	await page.settle();
	const E = read('LAYOUT_ANALYSIS');
	assert.equal(page.saved().custom.hash, E.hashText('other words here'));

	assert.equal(page.$('la-file').accept, FILES.FILE_EXTENSIONS.map((e) => `.${e}`).join(','));
	const file = (name, text) => ({ name, text: () => Promise.resolve(text) });
	const pick = async (files) => {
		page.$('la-file').files = files;
		await page.fire('la-file', 'change');
	};

	await page.choose('la-corpus', 'sample');
	await pick([file('mine.txt', 'the text of a file')]);
	assert.equal(page.text('la-file-name'), 'mine.txt');
	assert.equal(page.$('la-file-error').hidden, true);
	assert.equal(page.$('la-text').value, 'the text of a file');
	assert.equal(page.$('la-corpus').value, 'custom');
	assert.equal(page.$('la-custom').hidden, false);
	assert.equal(page.saved().corpus, 'custom');
	assert.equal(page.saved().custom.hash, E.hashText('the text of a file'));

	// A second file on the pasted text replaces its text.
	await pick([file('again.md', 'another text')]);
	assert.equal(page.saved().custom.hash, E.hashText('another text'));
}

async function refusedFiles() {
	const E = read('LAYOUT_ANALYSIS');
	const FILES = read('LAYOUT_ANALYSIS_FILES');
	const page = await open({ saved: { corpus: 'sample' } });
	const file = (name, text) => ({ name, text: () => Promise.resolve(text) });
	const pick = async (files) => {
		page.$('la-file').files = files;
		await page.fire('la-file', 'change');
	};
	await pick([file('again.md', 'another text')]);

	// Each refusal in words.
	const real = FILES.readText;
	const refusals = [
		['pdf_encrypted', 'layout_analysis.corpus.pdf_encrypted'],
		['pdf_no_text', 'layout_analysis.corpus.pdf_no_text'],
		['other', 'layout_analysis.corpus.file_unreadable']
	];
	try {
		for (const [code, key] of refusals) {
			FILES.readText = () => Promise.reject(Object.assign(new Error(code), { code }));
			await pick([file('a.pdf', '')]);
			assert.equal(page.$('la-file-error').hidden, false, code);
			assert.equal(page.text('la-file-error'), tr(key), code);
		}
	} finally {
		FILES.readText = real;
	}
	await pick([file('a.zzz', '')]);
	assert.equal(page.text('la-file-error'), tr('layout_analysis.corpus.file_unsupported'));
	assert.equal(page.saved().custom.hash, E.hashText('another text'));

	// A cancelled choice: no name, no error, the text kept.
	for (const none of [[], undefined]) {
		page.$('la-file-name').textContent = 'stale';
		page.$('la-file-error').hidden = false;
		await pick(none);
		assert.equal(page.text('la-file-name'), '');
		assert.equal(page.$('la-file-error').hidden, true);
	}
	assert.equal(page.$('la-text').value, 'another text');

	// The layouts' import takes the files the readers open.
	assert.equal(
		page.$('la-import').accept,
		read('window.LAYOUT_FORMATS.EXTENSIONS')
			.map((e) => `.${e}`)
			.join(',')
	);
}

async function main() {
	// The first mount loads the page’s scripts, which the corpora are built with.
	await open();
	await corpusAndTextMode();
	await keyboardAndFormat();
	await pastedTextAndFiles();
	await refusedFiles();
	console.log("the comparer's text and board controls: OK");
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
