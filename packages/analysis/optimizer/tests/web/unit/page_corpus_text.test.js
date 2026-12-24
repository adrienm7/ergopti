// packages/analysis/optimizer/tests/web/unit/page_corpus_text.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Own Text Tests
 * DESCRIPTION:
 * Holds what the « Prepare » view does with the reader's own text, pasted or
 * opened from a file: its limits, its refusals, what it keeps and what the
 * search reads of it.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, change, fire, openPage, said, settle } = require('../support/optimizer_page.js');
const { storedKeys } = require('../support/stored_keys.js');

const MEGABYTE = 1024 * 1024;

// ====================================
// ======= 1/ Helpers =================
// ====================================

const status = (page) => page.$('lo-text-status').textContent;
const isError = (page) => page.$('lo-text-status').classList.contains('lo-error');
const ready = (chars) => said('layout_optimizer.corpus.text_ready', { chars });
const short = (chars) => said('layout_optimizer.corpus.text_short', { chars, min: '200' });

/** Picks « Your own text » and types it, past the pause the page waits. */
async function type(page, text) {
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), text);
	await page.clock.advance(400);
}

/** Opens a file with the file button. */
async function openFile(page, file) {
	page.$('lo-file').files = [file];
	fire(page.$('lo-file'), 'change');
	await settle();
}

/** A text file of a given name and content, its size as a browser gives it. */
const fileOf = (name, content, size = content.length) => ({
	name,
	size,
	text: async () => content,
	arrayBuffer: async () => new TextEncoder().encode(content).buffer
});

// ====================================
// ======= 2/ The reader’s own text ===
// ====================================

test('a text under 200 characters is refused with its length', async () => {
	const page = openPage();

	await type(page, 'a');
	assert.equal(status(page), short('1'));
	assert.equal(isError(page), true);

	await type(page, 'a'.repeat(199));
	assert.equal(status(page), short('199'));
});

test('200 characters are enough and clear the refusal', async () => {
	const page = openPage();
	await type(page, 'a');

	await type(page, 'a'.repeat(200));

	assert.equal(status(page), ready('200'));
	assert.equal(isError(page), false);
});

test('characters are counted as read, without the space around the text', async () => {
	const page = openPage();

	await type(page, `  \n${'😀'.repeat(199)}   \n`);

	assert.equal(status(page), short('199'));
});

test('an emptied box says nothing and forgets the text kept', async () => {
	const { text: STORED_TEXT } = await storedKeys();
	const page = openPage();
	await type(page, 'a'.repeat(200));
	await type(page, 'a');
	assert.equal(page.local.json(STORED_TEXT).text, 'a'.repeat(200), 'a short text replaces none');

	await type(page, '   ');

	assert.equal(status(page), '');
	assert.equal(isError(page), false);
	assert.equal(page.local.getItem(STORED_TEXT), null);
});

test('a text is kept trimmed, and typed again unchanged it is not written again', async () => {
	const { text: STORED_TEXT } = await storedKeys();
	const page = openPage();
	await type(page, ` ${TEXT} `);
	assert.deepEqual(page.local.json(STORED_TEXT), { text: TEXT });
	page.local.removeItem(STORED_TEXT);

	await type(page, `${TEXT}\n`);
	assert.equal(page.local.getItem(STORED_TEXT), null);
	assert.equal(status(page), ready(String(TEXT.length)));

	await type(page, `${TEXT} Encore.`);
	assert.deepEqual(page.local.json(STORED_TEXT), { text: `${TEXT} Encore.` });
});

test('a run reads the text typed last, not the one before', async () => {
	const page = openPage({ workers: true });
	await type(page, 'a'.repeat(200));
	await type(page, 'b'.repeat(300));

	fire(page.$('lo-run'), 'click');
	await settle();

	const { tables } = page.workers[0].sent[0].request;
	const expected = page.E.ngramsFromText('b'.repeat(300));
	assert.deepEqual(tables, JSON.parse(JSON.stringify(expected)));
});

test('opening the page leaves the text kept as it found it', async () => {
	const { text: STORED_TEXT, choices: STORED_CHOICES } = await storedKeys();
	for (const kept of [JSON.stringify({ text: ` ${TEXT} ` }), JSON.stringify({ text: '' })]) {
		// The page reads the text back only beside the reader's saved choices.
		const page = openPage({ local: { [STORED_CHOICES]: '{}', [STORED_TEXT]: kept } });

		assert.equal(page.local.getItem(STORED_TEXT), kept);
		assert.equal(page.$('lo-text').value, JSON.parse(kept).text);
	}
});

test('five million characters are taken and one more is refused', async () => {
	const page = openPage();

	await type(page, 'a'.repeat(5_000_000));
	assert.equal(status(page), ready('5,000,000'));

	await type(page, 'a'.repeat(5_000_001));
	assert.equal(
		status(page),
		said('layout_optimizer.corpus.text_long', { chars: '5,000,001', max: '5,000,000' })
	);
	assert.equal(isError(page), true);
});

// ====================================
// ======= 3/ An opened file ==========
// ====================================

test('an opened file fills the box and is counted', async () => {
	const page = openPage();
	change(page.$('lo-corpus'), 'custom');

	await openFile(page, fileOf('notes.txt', TEXT));

	assert.equal(page.$('lo-text').value, TEXT);
	assert.equal(status(page), ready(String(TEXT.length)));
});

test('a file over 50 MB is refused before it is read', async () => {
	const page = openPage();
	change(page.$('lo-corpus'), 'custom');
	let reads = 0;
	const huge = fileOf('notes.txt', TEXT, 73.5 * MEGABYTE);
	huge.text = async () => {
		reads += 1;
		return TEXT;
	};

	await openFile(page, huge);

	assert.equal(
		status(page),
		said('layout_optimizer.corpus.file_large', { size: '73.5', max: '50' })
	);
	assert.equal(isError(page), true);
	assert.equal(reads, 0);
	assert.equal(page.$('lo-text').value, '');
});

test('a file of exactly 50 MB is read', async () => {
	const page = openPage();

	await openFile(page, fileOf('notes.txt', TEXT, 50 * MEGABYTE));

	assert.equal(status(page), ready(String(TEXT.length)));
});

test('each file the page cannot read is refused in its own words', async () => {
	const page = openPage();
	const unreadable = fileOf('notes.txt', TEXT);
	unreadable.text = async () => {
		throw new Error('the disk is gone');
	};
	const refusals = [
		[fileOf('photo.png', 'x'), 'layout_analysis.corpus.file_unsupported'],
		[fileOf('locked.pdf', '%PDF-1.7\n/Encrypt'), 'layout_analysis.corpus.pdf_encrypted'],
		[fileOf('scan.pdf', '%PDF-1.7\n'), 'layout_analysis.corpus.pdf_no_text'],
		[unreadable, 'layout_analysis.corpus.file_unreadable']
	];

	for (const [file, key] of refusals) {
		await openFile(page, file);

		assert.equal(status(page), said(key), file.name);
		assert.equal(isError(page), true, file.name);
	}
});

test('a text far over the limit is refused without being put in the box', async () => {
	const page = openPage();

	await openFile(page, fileOf('big.txt', 'a'.repeat(10_000_000), MEGABYTE));
	assert.equal(page.$('lo-text').value.length, 10_000_000);

	page.$('lo-text').value = 'before';
	await openFile(page, fileOf('bigger.txt', 'a'.repeat(10_000_001), MEGABYTE));

	assert.equal(page.$('lo-text').value, 'before');
	assert.equal(
		status(page),
		said('layout_optimizer.corpus.text_long', { chars: '10,000,001', max: '5,000,000' })
	);
});
