// tools/test/analyzer-comparer/layouts-blend.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Corpus Blends
 * DESCRIPTION:
 * The blend's form, its refusals, the tables it compares on, what it saves,
 * shares and mixes again.
 *
 * FEATURES & RATIONALE:
 * 1. The blended tables are checked against the engine's own blendNgrams on
 *    the same parts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, read } = require('../lib/comparer-mount.cjs');
const { say, trim, ranking, run } = require('./layouts-helpers.cjs');

const options = (select) => select.options.map((option) => [option.value, option.textContent]);
const status = (page) => page.text('la-blend-status');
const part = (page, i) => page.$(`la-blend-corpus-${i}`);
const weight = (page, i) => page.$(`la-blend-weight-${i}`);
const form = (page) => [0, 1, 2].map((i) => [part(page, i).value, weight(page, i).value]);
const chars = (tables) => read('LAYOUT_ANALYSIS').prepareNgrams(tables).chars;
const builtinTables = (id) =>
	read('window.LAYOUT_ANALYSIS_FILES').builtinTables(
		read('LAYOUT_ANALYSIS_DATA').corpora.find((corpus) => corpus.id === id)
	);

const waitFor = async (ready) => {
	for (let turn = 0; turn < 3000 && !ready(); turn++)
		await new Promise((resolve) => setTimeout(resolve, 2));
	assert.ok(ready(), 'the page never got there');
};

/** The blend's title from its parts' names and shares. */
function title(parts) {
	const INFO = read('window.LAYOUT_ANALYSIS_INFO');
	const worded = parts.map(([name, value]) =>
		say('blend.entry_part', { name, share: INFO.measure(value, 0, '%') })
	);
	return say('blend.entry', { parts: worded.join(', ') });
}

/** Fills the blend's form. */
function fill(page, parts) {
	parts.forEach(([id, value], i) => {
		part(page, i).value = id;
		weight(page, i).value = String(value);
	});
}

/** Mixes and waits for the outcome. */
async function mix(page) {
	page.$('la-blend-use').click();
	await waitFor(() => status(page) !== say('blend.loading'));
	await page.settle();
}

async function blend(page, parts) {
	fill(page, parts);
	await mix(page);
}

/** Copies the link and returns it. */
async function copied(page) {
	const before = page.clipboard.length;
	await page.press('la-share');
	await waitFor(() => page.clipboard.length > before && !page.$('la-share-status').hidden);
	return page.clipboard.at(-1);
}

/** The form at start: named parts, built-in corpora, two halves. */
async function formAtStart({ page }) {
	for (let i = 0; i < 3; i++) {
		assert.equal(page.text(`la-blend-corpus-label-${i}`), say('blend.corpus', { n: i + 1 }));
		assert.equal(page.text(`la-blend-weight-label-${i}`), say('blend.weight', { n: i + 1 }));
	}
	assert.deepEqual(form(page), [
		['fr_swann', '50'],
		['en_subtitles_words', '50'],
		['code_python', '0']
	]);
	// The user's own texts first; the empty pasted text is no part.
	assert.deepEqual(options(part(page, 0))[0], ['my_typing', say('corpus.my_typing')]);
	assert.equal(part(page, 0).querySelector('option[value="custom"]'), null);
}

/** A negative weight or none above zero is refused in words. */
async function refusals({ page }) {
	await blend(page, [
		['fr_swann', -1],
		['code_python', 1]
	]);
	assert.equal(status(page), say('blend.weight_invalid', { n: 1 }));
	await blend(page, [
		['fr_swann', 1],
		['code_python', -5]
	]);
	assert.equal(status(page), say('blend.weight_invalid', { n: 2 }));
	await blend(page, [
		['fr_swann', 0],
		['code_python', 0],
		['fr_swann', 0]
	]);
	assert.equal(status(page), say('blend.empty'));
	assert.equal(page.$('la-corpus').value, 'my_typing');
}

/** Two built-in corpora, 3 to 1; the part of weight 0 is left out. */
async function builtinBlend({ page, seen }) {
	fill(page, [
		['code_python', 3],
		['en_carroll_alice', 0],
		['fr_swann', 1]
	]);
	const picked = [0, 2].map((i) => part(page, i).selectedOptions[0].textContent);
	page.$('la-blend-use').click();
	assert.equal(status(page), say('blend.loading'));
	await waitFor(() => status(page) !== say('blend.loading'));
	await page.settle();
	const mixed = title([
		[picked[0], 75],
		[picked[1], 25]
	]);
	assert.equal(status(page), say('blend.done', { title: mixed }));
	const picker = page.$('la-corpus');
	assert.equal(picker.value, 'blend');
	assert.equal(picker.selectedOptions[0].textContent, mixed);
	assert.equal(page.saved().corpus, 'blend');
	assert.deepEqual(page.saved().blend, [
		{ id: 'code_python', weight: 3 },
		{ id: 'fr_swann', weight: 1 }
	]);
	const expected = read('LAYOUT_ANALYSIS').blendNgrams([
		{ ngrams: await builtinTables('code_python'), weight: 3 },
		{ ngrams: await builtinTables('fr_swann'), weight: 1 }
	]);
	assert.deepEqual(seen.tables.chars, chars(expected));
}

/** A blend of built-in corpora travels in the link; it is no part of another. */
async function builtinBlendShared({ page }) {
	assert.equal(part(page, 0).querySelector('option[value="blend"]'), null);
	assert.deepEqual(form(page), [
		['code_python', '3'],
		['en_carroll_alice', '0'],
		['fr_swann', '1']
	]);
	const link = await copied(page);
	assert.ok(link.includes('?blend=code_python%3A3,fr_swann%3A1&'), link);
	assert.ok(!link.includes('corpus='));
	assert.equal(page.text('la-share-status'), say('share.copied'));
	await page.choose('la-corpus', 'custom');
	assert.equal((await copied(page)).includes('blend='), false);
}

/** Types in the paste field and waits out its delay. */
async function paste(page, text) {
	page.$('la-text').value = text;
	await page.fire('la-text', 'input');
	const delay = read('window.LAYOUT_ANALYSIS_FILES').TEXT_DEBOUNCE_MS;
	await new Promise((resolve) => setTimeout(resolve, delay + 50));
	await page.settle();
}

/** The pasted text joins the parts once it has tables, and leaves with them. */
async function pastedPart({ page }) {
	await paste(page, 'zzzz qqqq zzzz');
	assert.deepEqual(options(part(page, 0)).slice(0, 2), [
		['my_typing', say('corpus.my_typing')],
		['custom', say('corpus.custom')]
	]);
	part(page, 1).value = 'custom';
	await paste(page, '');
	assert.equal(part(page, 1).value, 'en_subtitles_words');
	assert.equal(part(page, 0).value, 'code_python');
	await paste(page, 'zzzz qqqq zzzz');
}

/** The user's own texts: « My typing » by the keys typed, the pasted text. */
async function ownBlend({ page, seen, own }) {
	await blend(page, [
		['my_typing', 1],
		['custom', 1],
		['code_python', 0]
	]);
	const mixed = title([
		[say('corpus.my_typing'), 50],
		[say('corpus.custom'), 50]
	]);
	assert.equal(status(page), say('blend.done_own', { title: mixed }));
	const E = read('LAYOUT_ANALYSIS');
	const expected = E.blendNgrams([
		{ ngrams: own.tables, weight: 1 },
		{ ngrams: E.ngramsFromText('zzzz qqqq zzzz'), weight: 1 }
	]);
	assert.deepEqual(seen.tables.chars, chars(expected));
	const link = await copied(page);
	assert.ok(!link.includes('blend='));
	assert.ok(!link.includes('corpus='));
	assert.equal(page.text('la-share-status'), say('share.copied_partial'));
}

/** One own part is enough to keep the blend on this device. */
async function mixedBlend({ page }) {
	fill(page, [
		['code_python', 1],
		['my_typing', 1],
		['fr_swann', 0]
	]);
	const names = [0, 1].map((i) => part(page, i).selectedOptions[0].textContent);
	await mix(page);
	const mixed = title([
		[names[0], 50],
		[names[1], 50]
	]);
	assert.equal(status(page), say('blend.done_own', { title: mixed }));
	assert.ok(!(await copied(page)).includes('blend='));
}

async function blends() {
	let own;
	const page = await mount({
		saved: { selected: ['qwerty'], corpus: 'my_typing', textMode: 'final' },
		before: () => {
			trim();
			own = corpusOf('my_typing', 'abc abc abc');
			own.tables.final = corpusOf('final', 'xyz xyz xyz').tables;
			delete own.title;
			globalThis.LAYOUT_ANALYSIS_HOST.corpora = [own];
		}
	});
	const context = { page, own, seen: ranking(page) };
	for (const step of [
		formAtStart,
		refusals,
		builtinBlend,
		builtinBlendShared,
		pastedPart,
		ownBlend,
		mixedBlend
	])
		await step(context);
}

/** A link's blend is mixed again, the parts it does not name weighing nothing. */
async function linkedBlend() {
	const page = await mount({
		saved: { selected: ['qwerty'] },
		search: '?blend=code_python:3,fr_swann:1',
		before: () => trim()
	});
	await waitFor(() => page.$('la-corpus').value === 'blend');
	assert.deepEqual(form(page).slice(0, 2), [
		['code_python', '3'],
		['fr_swann', '1']
	]);
	assert.equal(weight(page, 2).value, '0');
}

/** With two built-in corpora only, the third part starts on the first. */
async function fewCorpora() {
	const page = await mount({
		saved: { selected: ['qwerty'] },
		before: () => trim(['code_python', 'fr_swann'])
	});
	const ids = [0, 1, 2].map((i) => part(page, i).value);
	assert.equal(new Set(ids.slice(0, 2)).size, 2);
	assert.equal(ids[2], ids[0]);
}

run('layouts-blend', [blends, linkedBlend, fewCorpora]);
