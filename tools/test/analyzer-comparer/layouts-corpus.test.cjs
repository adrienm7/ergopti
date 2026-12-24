// tools/test/analyzer-comparer/layouts-corpus.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Texts And Share Link
 * DESCRIPTION:
 * The share link and what it can carry, the corpus list with the user's own
 * texts, the blend of corpora, the text mode and the corpus's information.
 *
 * FEATURES & RATIONALE:
 * 1. The library and the built-in corpora are cut to a few: a mount of the
 *    whole catalogue costs a second more.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, strings, read, corpusOf } = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const say = (key, values = {}) =>
	EN[`layout_analysis.${key}`].replace(/\{(\w+)\}/g, (all, name) => String(values[name]));

const KEPT = ['bepo', 'ergol', 'ergopti', 'qwerty', 'azerty'];
const BUILTINS = ['fr_swann', 'en_subtitles_words', 'code_python', 'en_carroll_alice'];

/** Cuts the generated data before the page reads it. */
function trim(corpora = BUILTINS) {
	const data = read('LAYOUT_ANALYSIS_DATA');
	const whole = trim.whole || (trim.whole = data.corpora);
	data.layouts = data.layouts.filter((layout) => KEPT.includes(layout.id));
	data.corpora = whole.filter((corpus) => corpora.includes(corpus.id));
}

/** A built-in corpus as the data lists it. */
const builtin = (id) => read('LAYOUT_ANALYSIS_DATA').corpora.find((corpus) => corpus.id === id);

/** A layout in the library shape, on QWERTY's keys. */
function layout(id, name) {
	const qwerty = read('LAYOUT_ANALYSIS')
		.libraryLayouts()
		.find((entry) => entry.id === 'qwerty');
	return { id, name, rows: JSON.parse(JSON.stringify(qwerty.rows)) };
}

/** Saves a layout as imported from a file on an earlier visit. */
function keepImported(page, list) {
	const key = read('window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY');
	const saved = JSON.parse(page.localStorage.getItem(key));
	page.localStorage.setItem(key, JSON.stringify({ ...saved, imported: list }));
}

/** The options of a select as [value, label]. */
const options = (select) => select.options.map((option) => [option.value, option.textContent]);

/** The last ranking's tables, as the page publishes them. */
function published(page) {
	const seen = {};
	page.comparer.onResults((results, tables) => {
		seen.tables = tables;
	});
	return seen;
}

const waitFor = async (ready) => {
	for (let turn = 0; turn < 3000 && !ready(); turn++)
		await new Promise((resolve) => setTimeout(resolve, 2));
	assert.ok(ready(), 'the page never got there');
};

// =============================
// ===== 1) The share link =====
// =============================

/** Copies the link and returns what reached the clipboard. */
async function copied(page) {
	const before = page.clipboard.length;
	await page.press('la-share');
	await waitFor(() => !page.$('la-share-status').hidden);
	assert.equal(page.clipboard.length, before + 1);
	return page.clipboard.at(-1);
}

async function shareWithOwn() {
	const host = {};
	const page = await mount({
		host: { ...host },
		saved: { corpus: 'fr_swann', selected: ['qwerty', 'bepo', 'user_one'] },
		search: '?details=bepo&versus=qwerty&lang=fr',
		before: (p) => {
			trim();
			keepImported(p, [layout('user_one', 'One')]);
		}
	});
	const status = () => page.text('la-share-status');
	const format = read('LAYOUT_ANALYSIS').defaultKeyboardFormat();

	// The user's own layout travels in the fragment, the others by their id.
	const link = await copied(page);
	const [url, fragment] = link.split('#');
	assert.equal(
		url,
		'https://ergopti.test/studio/comparer/index.html?corpus=fr_swann&keyboard=iso' +
			`&format=${format}&layouts=bepo,qwerty&details=bepo&versus=qwerty&tab=details&lang=fr`
	);
	const carried = await read('window.LAYOUT_FORMATS').fromLink(
		`#${fragment}`,
		read('LAYOUT_ANALYSIS')
	);
	assert.deepEqual(
		carried.map((entry) => entry.name),
		['One']
	);
	assert.equal(status(), say('share.copied'));

	// A browser that cannot deflate says so, and copies nothing.
	const compression = globalThis.CompressionStream;
	globalThis.CompressionStream = undefined;
	const count = page.clipboard.length;
	await page.press('la-share');
	await waitFor(() => !page.$('la-share-status').hidden);
	globalThis.CompressionStream = compression;
	assert.equal(page.clipboard.length, count);
	assert.equal(status(), say('formats.refused.link_unsupported', { detail: 'CompressionStream' }));

	// Own layout out of the comparison: no fragment. The Pareto tab's two values.
	const own = page
		.all('.la-layout-item')
		.find((node) => node.querySelector('.la-layout-name').textContent === 'One');
	await page.press(own.querySelector('input'));
	await page.openView('pareto');
	const x = page.$('la-pareto-x').value;
	const y = page.$('la-pareto-y').value;
	const pareto = await copied(page);
	assert.ok(pareto.endsWith(`&tab=pareto&px=${x}&py=${y}&lang=fr`), pareto);
	assert.ok(!pareto.includes('#'));
	assert.ok(!pareto.includes('text='));

	// Nothing is announced before the copy is done.
	const writeText = navigator.clipboard.writeText;
	let release;
	navigator.clipboard.writeText = () => new Promise((resolve) => (release = resolve));
	await page.press('la-share');
	assert.equal(page.$('la-share-status').hidden, true);
	release();
	await waitFor(() => !page.$('la-share-status').hidden);
	assert.equal(status(), say('share.copied'));

	// A clipboard that refuses: the link is shown to be copied by hand.
	let offered;
	navigator.clipboard.writeText = (text) => {
		offered = text;
		return Promise.reject(new Error('denied'));
	};
	await page.press('la-share');
	await waitFor(() => !page.$('la-share-status').hidden);
	assert.equal(status(), say('share.failed', { url: offered }));
	assert.ok(offered.startsWith('https://ergopti.test/'));
	navigator.clipboard.writeText = writeText;

	// Where the link opens.
	const shown = () => copied(page).then((text) => text.split('?')[0]);
	const site = 'https://ergopti.fr/lab/comparer';
	const own_address = 'https://ergopti.test/studio/comparer/index.html';
	const framing = {
		origin: 'https://ergopti.test',
		protocol: 'https:',
		pathname: '/lab/framing'
	};
	const framedBy = async (top) => {
		globalThis.top = top;
		try {
			return await shown();
		} finally {
			globalThis.top = globalThis;
		}
	};
	assert.equal(await framedBy({ location: framing }), 'https://ergopti.test/lab/framing');
	assert.equal(
		await framedBy({ location: { ...framing, origin: 'https://other.test' } }),
		own_address
	);
	assert.equal(
		await framedBy({
			get location() {
				throw new Error('cross-origin');
			}
		}),
		own_address
	);
	const protocol = page.location.protocol;
	for (const [scheme, base] of [
		['http:', own_address],
		['file:', site],
		['app+https:', site],
		['https:x', site]
	]) {
		page.location.protocol = scheme;
		assert.equal(await shown(), base, scheme);
	}
	page.location.protocol = protocol;

	// The host's address wins; a link too long for a chat says its size.
	const hosted = globalThis.LAYOUT_ANALYSIS_HOST;
	hosted.shareUrl = 'https://host.test/c';
	assert.equal(await shown(), 'https://host.test/c');
	const long = read('window.LAYOUT_FORMATS').LINK_LONG;
	const rest = (await copied(page)).length - hosted.shareUrl.length;
	hosted.shareUrl = 'h'.repeat(long - rest);
	assert.equal((await copied(page)).length, long);
	assert.equal(status(), say('share.copied'));
	hosted.shareUrl = 'h'.repeat(20480 - rest);
	await copied(page);
	const size = read('window.LAYOUT_ANALYSIS_INFO').format(20, 0);
	assert.equal(status(), say('share.copied_long', { size }));
	hosted.shareUrl = 'h'.repeat(long - rest + 1);
	await copied(page);
	assert.equal(
		status(),
		say('share.copied_long', {
			size: read('window.LAYOUT_ANALYSIS_INFO').format((long + 1) / 1024, 0)
		})
	);
}

async function shareTraceAndOwnText() {
	const page = await mount({
		saved: { selected: ['qwerty', 'bepo'] },
		search: '?tab=trace&text=a,b+c&details=azerty&versus=user_one',
		before: (p) => {
			trim();
			keepImported(p, [layout('user_one', 'One')]);
		}
	});
	const format = read('LAYOUT_ANALYSIS').defaultKeyboardFormat();
	const link = await copied(page);
	// A layout not compared, or not shareable, is named neither in detail nor
	// against; the trace's text travels; the user's own text does not.
	const query = new URLSearchParams(link.split('?')[1]);
	assert.equal(query.get('layouts'), 'bepo,qwerty');
	assert.equal(query.has('corpus'), false);
	assert.equal(query.has('blend'), false);
	assert.equal(query.has('lang'), false);
	assert.equal(query.get('format'), format);
	assert.equal(query.get('tab'), 'trace');
	assert.equal(query.get('text'), 'a,b c');
	assert.ok(link.includes('text=a,b'));
	assert.ok(query.get('details') !== 'azerty');
	assert.ok(query.get('versus') !== 'user_one');
	assert.equal(page.text('la-share-status'), say('share.copied_partial'));
	// Another tab carries no text.
	await page.openView('table');
	assert.ok(!(await copied(page)).includes('text='));
}

// ============================================
// ===== 2) The corpus list and its info ======
// ============================================

async function corpusList() {
	const typed = corpusOf('my_typing', 'abc abc abc');
	delete typed.title;
	typed.tables.final = corpusOf('final', 'xyz xyz xyz').tables;
	const page = await mount({
		host: { corpora: [corpusOf('sample', 'the cat sat')] },
		saved: { selected: ['qwerty'], textMode: 'final' },
		before: () => trim()
	});
	const seen = published(page);
	const E = read('LAYOUT_ANALYSIS');
	const INFO = read('window.LAYOUT_ANALYSIS_INFO');
	const picker = page.$('la-corpus');
	const mine = () => options(picker.querySelector('optgroup'));
	const info = () => page.text('la-corpus-info');
	const describe = (entry) =>
		say('corpus.info', {
			chars: INFO.format(entry.characters, 0),
			licence: entry.licence,
			source: `${entry.attribution} — ${entry.source}`
		});
	const state = async (detail) => {
		page.document.dispatchEvent(new CustomEvent('studio-ngrams-state', { detail }));
		await page.settle();
	};

	assert.deepEqual(mine(), [
		['sample', 'Corpus sample'],
		['custom', say('corpus.custom')]
	]);
	assert.equal(picker.value, 'sample');
	assert.equal(picker.querySelectorAll('option').length, 2 + BUILTINS.length);
	assert.equal(info(), say('corpus.private'));
	assert.equal(page.$('la-custom').hidden, true);
	const extensions = read('window.LAYOUT_ANALYSIS_FILES').FILE_EXTENSIONS;
	assert.equal(
		page.text('la-file-formats'),
		say('corpus.file_formats', {
			formats: extensions.map((extension) => extension.toUpperCase()).join(', ')
		})
	);
	assert.equal(page.$('la-text-mode-field').hidden, true);

	// « My typing » listed, greyed, while the app reads it or when it cannot.
	const typing = () => picker.querySelector('option[value="my_typing"]');
	await state({ state: 'loading' });
	assert.deepEqual(mine()[0], ['my_typing', say('corpus.my_typing_loading')]);
	assert.equal(typing().disabled, true);
	assert.equal(typing().title, '');
	await state({ state: 'failed', reason: 'locked file' });
	assert.deepEqual(mine()[0], ['my_typing', say('corpus.my_typing_unavailable')]);
	assert.equal(typing().disabled, true);
	assert.equal(typing().title, 'locked file');
	await state(null);
	assert.equal(typing(), null);
	await state({ state: 'loading' });

	// Read: it takes the greyed entry's place, is chosen and marked, with its text mode.
	assert.equal(picker.classList.contains('la-corpus-mine'), false);
	page.document.dispatchEvent(new CustomEvent('studio-ngrams', { detail: typed.tables }));
	await page.settle();
	assert.deepEqual(mine(), [
		['my_typing', say('corpus.my_typing')],
		['sample', 'Corpus sample'],
		['custom', say('corpus.custom')]
	]);
	assert.equal(typing().disabled, false);
	assert.equal(picker.value, 'my_typing');
	assert.equal(picker.classList.contains('la-corpus-mine'), true);
	assert.equal(info(), say('corpus.private'));
	const select = page.$('la-text-mode');
	const modeInfo = () => page.text('la-text-mode-info');
	assert.equal(page.$('la-text-mode-field').hidden, false);
	assert.equal(select.value, 'final');
	assert.equal(select.disabled, false);
	assert.equal(modeInfo(), say('text_mode.info_final'));
	const chars = (tables) => E.prepareNgrams(tables).chars;
	assert.deepEqual(seen.tables.chars, chars(typed.tables.final));
	await page.choose('la-text-mode', 'typed');
	await page.choose('la-corpus', 'sample');
	assert.equal(page.$('la-text-mode-field').hidden, true);
	// The list drawn again keeps the mark for « My typing » alone.
	await state(null);
	assert.equal(picker.classList.contains('la-corpus-mine'), false);

	// A read with its own title keeps it, and one of a single text greys the mode.
	page.comparer.setCorpus({ id: 'my_typing', title: 'Last week', tables: typed.tables.final });
	await page.settle();
	await page.choose('la-corpus', 'my_typing');
	assert.deepEqual(mine()[0], ['my_typing', 'Last week']);
	assert.equal(select.disabled, true);
	assert.equal(modeInfo(), say('text_mode.one_text'));
	assert.deepEqual(options(page.$('la-blend-corpus-0'))[0], ['my_typing', 'Last week']);
	page.comparer.setCorpus({ id: 'my_typing', tables: typed.tables });
	await page.settle();
	assert.deepEqual(options(page.$('la-blend-corpus-0'))[0], ['my_typing', say('corpus.my_typing')]);

	// A built-in corpus names its licence and source; a word list, what it leaves out.
	await page.choose('la-corpus', 'fr_swann');
	assert.equal(info(), describe(builtin('fr_swann')));
	await page.choose('la-corpus', 'en_subtitles_words');
	assert.equal(info(), `${describe(builtin('en_subtitles_words'))} ${say('corpus.word_list')}`);
	// The pasted text's field, only when it is chosen.
	await page.choose('la-corpus', 'custom');
	assert.equal(page.$('la-custom').hidden, false);
	assert.equal(info(), say('corpus.local'));
}

// =======================
// ===== 3) Blends =======
// =======================

const status = (page) => page.text('la-blend-status');
const part = (page, i) => page.$(`la-blend-corpus-${i}`);
const weight = (page, i) => page.$(`la-blend-weight-${i}`);

/** Fills the blend's form and mixes, waiting for the outcome. */
async function blend(page, parts) {
	parts.forEach(([id, value], i) => {
		part(page, i).value = id;
		weight(page, i).value = String(value);
	});
	await page.press('la-blend-use');
	await waitFor(() => status(page) !== say('blend.loading'));
	await page.settle();
}

async function blends() {
	const own = corpusOf('my_typing', 'abc abc abc');
	own.tables.final = corpusOf('final', 'xyz xyz xyz').tables;
	delete own.title;
	const page = await mount({
		host: { corpora: [own] },
		saved: { selected: ['qwerty'], corpus: 'my_typing', textMode: 'final' },
		before: () => trim()
	});
	const E = read('LAYOUT_ANALYSIS');
	const FILES = read('window.LAYOUT_ANALYSIS_FILES');
	const INFO = read('window.LAYOUT_ANALYSIS_INFO');
	const seen = published(page);
	const share = (value) => INFO.measure(value, 0, '%');
	const title = (parts) =>
		say('blend.entry', {
			parts: parts
				.map(([name, value]) => say('blend.entry_part', { name, share: share(value) }))
				.join(', ')
		});

	for (let i = 0; i < 3; i++) {
		assert.equal(page.text(`la-blend-corpus-label-${i}`), say('blend.corpus', { n: i + 1 }));
		assert.equal(page.text(`la-blend-weight-label-${i}`), say('blend.weight', { n: i + 1 }));
	}
	assert.deepEqual(
		[0, 1, 2].map((i) => [part(page, i).value, weight(page, i).value]),
		[
			['fr_swann', '50'],
			['en_subtitles_words', '50'],
			['code_python', '0']
		]
	);
	// The user's own texts first; the empty pasted text is no part.
	assert.deepEqual(options(part(page, 0))[0], ['my_typing', say('corpus.my_typing')]);
	assert.equal(part(page, 0).querySelector('option[value="custom"]'), null);

	// Refusals, in words.
	const choices = [
		['fr_swann', -1],
		['code_python', 1]
	];
	await blend(page, choices);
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

	// Two built-in corpora, 3 to 1; the part of weight 0 is left out.
	part(page, 0).value = 'code_python';
	weight(page, 0).value = '3';
	part(page, 1).value = 'en_carroll_alice';
	weight(page, 1).value = '0';
	part(page, 2).value = 'fr_swann';
	weight(page, 2).value = '1';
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
	const expected = E.blendNgrams([
		{ ngrams: await FILES.builtinTables(builtin('code_python')), weight: 3 },
		{ ngrams: await FILES.builtinTables(builtin('fr_swann')), weight: 1 }
	]);
	assert.deepEqual(seen.tables.chars, E.prepareNgrams(expected).chars);
	// A blend is no part of another; the form keeps what was chosen.
	assert.equal(part(page, 0).querySelector('option[value="blend"]'), null);
	assert.deepEqual(
		[0, 1, 2].map((i) => [part(page, i).value, weight(page, i).value]),
		[
			['code_python', '3'],
			['en_carroll_alice', '0'],
			['fr_swann', '1']
		]
	);
	// A blend of built-in corpora travels in the link.
	const link = await copied(page);
	assert.ok(link.includes('?blend=code_python%3A3,fr_swann%3A1&'), link);
	assert.ok(!link.includes('corpus='));
	assert.equal(page.text('la-share-status'), say('share.copied'));

	// The pasted text joins the parts once it has tables, and leaves with them.
	await page.choose('la-corpus', 'custom');
	assert.equal((await copied(page)).includes('blend='), false);
	const paste = async (text) => {
		await page.fire(Object.assign(page.$('la-text'), { value: text }), 'input');
		await new Promise((resolve) => setTimeout(resolve, FILES.TEXT_DEBOUNCE_MS + 50));
		await page.settle();
	};
	await paste('zzzz qqqq zzzz');
	assert.deepEqual(options(part(page, 0)).slice(0, 2), [
		['my_typing', say('corpus.my_typing')],
		['custom', say('corpus.custom')]
	]);
	part(page, 1).value = 'custom';
	await paste('');
	assert.equal(part(page, 1).value, 'en_subtitles_words');
	assert.equal(part(page, 0).value, 'code_python');
	await paste('zzzz qqqq zzzz');

	// The user's own texts: « My typing » by the keys typed, the pasted text.
	await blend(page, [
		['my_typing', 1],
		['custom', 1],
		['code_python', 0]
	]);
	const ownTitle = title([
		[say('corpus.my_typing'), 50],
		[say('corpus.custom'), 50]
	]);
	assert.equal(status(page), say('blend.done_own', { title: ownTitle }));
	const both = E.blendNgrams([
		{ ngrams: own.tables, weight: 1 },
		{ ngrams: E.ngramsFromText('zzzz qqqq zzzz'), weight: 1 }
	]);
	assert.deepEqual(seen.tables.chars, E.prepareNgrams(both).chars);
	const private_link = await copied(page);
	assert.ok(!private_link.includes('blend='));
	assert.ok(!private_link.includes('corpus='));
	assert.equal(page.text('la-share-status'), say('share.copied_partial'));
	// One own part is enough to keep the blend on this device.
	await blend(page, [
		['code_python', 1],
		['my_typing', 1]
	]);
	assert.ok(status(page).startsWith(say('blend.done_own', { title: '' }).slice(0, 10)));
	assert.ok(!(await copied(page)).includes('blend='));
}

/** A link's blend is mixed again, the parts it does not name weighing nothing. */
async function linkedBlend() {
	const page = await mount({
		saved: { selected: ['qwerty'] },
		search: '?blend=code_python:3,fr_swann:1',
		before: () => trim()
	});
	await waitFor(() => page.$('la-corpus').value === 'blend');
	assert.deepEqual(
		[0, 1].map((i) => [part(page, i).value, weight(page, i).value]),
		[
			['code_python', '3'],
			['fr_swann', '1']
		]
	);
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

async function main() {
	await shareWithOwn();
	await shareTraceAndOwnText();
	await corpusList();
	await blends();
	await linkedBlend();
	await fewCorpora();
	console.log('analyzer-comparer/layouts-corpus: OK');
	process.exit(0);
}

main().catch((error) => {
	process.stderr.write(`${error.stack}\n`);
	process.exit(1);
});
