// apps/ergotype/tests/web/unit/page-host.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Host Tests
 * DESCRIPTION:
 * What reaches the trainer from around it: an app window (its bridge, the
 * layout its driver types, the corpora it serves and checks), a layout file
 * the visitor imports, and the layouts open in the Lab's editor.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { createHash } = require('node:crypto');
const { openPage, plain, say, settle, uncaught, ORIGIN, TABLES } = require('./page-fixture.cjs');

const READERS = [
	'layout_analysis/analysis_engine.js',
	'layout_composer/_generated/composer_data.js',
	'layout_composer/composer_model.js',
	'layout_editor/toml_prelude.js',
	'vendor/smol-toml.js',
	'layout_analysis/layout_formats.js',
	'layout_analysis/readers/layout_us_keys.js',
	'layout_analysis/readers/layout_formats_keyman.js',
	'layout_analysis/readers/layout_formats_system.js',
	'layout_analysis/readers/layout_formats_touch.js',
	'layout_analysis/readers/layout_formats_firmware.js'
];
const EDITOR_EVENT = 'ergopti-studio:editor-layouts';

/** The sentence shown as an error, or null when none is. */
const refusal = (page) => (page.$('tr-error').hidden ? null : page.text('tr-error'));

// ============================
// ======= 1/ App window ======
// ============================

/** Opens the page in a WebView2 window that writes down what it is told. */
async function openHosted(options = {}) {
	const posted = [];
	const page = await openPage({
		tables: null,
		...options,
		before(window, handle) {
			window.chrome = {
				webview: {
					postMessage: (raw) => posted.push(raw === 'ready' ? raw : JSON.parse(raw))
				}
			};
			if (options.before) options.before(window, handle);
		}
	});
	return { page, posted };
}

/** Answers the page's last request for tables as a host does. */
async function serveTables(page, request) {
	page.window.LAYOUT_ANALYSIS_CORPORA.fr_books_words = TABLES;
	page.window.studioCorpus({ request, ok: true });
	await settle();
}

test('an app window is told ready, and its layout is trained with its text', async () => {
	const { page, posted } = await openHosted();
	assert.deepEqual(posted, ['ready']);
	assert.equal(page.board.mounts.length, 0, 'the first text waits for the host');
	assert.equal(page.field().disabled, true);
	page.window.initData({ layout: 'zeta' });
	await settle();
	assert.equal(page.$('tr-layout').value, 'zeta');
	assert.deepEqual(posted.slice(1), [
		{ action: 'studio_corpus', request: 1, id: 'fr_books_words' }
	]);
	await serveTables(page, 1);
	assert.equal(page.field().disabled, false);
	// The driver types this layout: its text is read, the toggle locked and explained.
	assert.equal(page.$('tr-native').checked, true);
	assert.equal(page.$('tr-native').disabled, true);
	assert.equal(page.$('tr-native-note').hidden, false);
	assert.throws(() => page.pick('tr-native', false), {
		message: 'typing trainer: the driver types this layout'
	});
	assert.equal(page.saved().native, false, "the visitor's choice is not the driver's");
	const [, , expected] = page.progress();
	page.down('KeyF');
	page.insert(expected);
	assert.equal(page.progress()[0], expected);
	assert.equal(page.down('Backspace').defaultPrevented, true);
	assert.equal(page.progress()[0], '', "the driver's Backspace takes its character back");

	// Another layout is read through its keys, the toggle free again.
	page.pick('tr-layout', 'azerty');
	assert.equal(page.$('tr-native').checked, false);
	assert.equal(page.$('tr-native').disabled, false);
	assert.equal(page.$('tr-native-note').hidden, true);
});

test('the host names its layout once; one the library lacks changes nothing', async () => {
	for (const data of [{ layout: 'gone' }, { layout: 12 }, undefined]) {
		const { page } = await openHosted({ search: '?layout=azerty' });
		page.window.initData(data);
		await settle();
		assert.equal(page.$('tr-layout').value, 'azerty');
		assert.equal(page.$('tr-native').disabled, false);
		page.window.initData({ layout: 'zeta' });
		await settle();
		assert.equal(page.$('tr-layout').value, 'azerty', 'the first answer stands');
	}
});

test('only a window with a bridge for the trainer is an app window', async () => {
	const posted = [];
	const bridge = { postMessage: (message) => posted.push(message) };
	const waits = async (globals) => {
		const page = await openPage({ before: (window) => Object.assign(window, globals) });
		return page.board.mounts.length === 0;
	};
	assert.equal(await waits({ webkit: { messageHandlers: { ergotype_bridge: bridge } } }), true);
	assert.deepEqual(posted, ['ready']);
	assert.equal(await waits({ webkit: { messageHandlers: { another_bridge: bridge } } }), false);
	assert.equal(await waits({ webkit: {} }), false);
	assert.equal(await waits({ chrome: {} }), false);
	assert.deepEqual(posted, ['ready']);
});

test('a host that refuses its tables is said, one that forgets them is not hidden', async () => {
	const { page } = await openHosted();
	page.window.initData({});
	await settle();
	const answer = page.window.studioCorpus;
	answer(undefined);
	answer({ request: 99, ok: true });
	assert.equal(page.window.studioCorpusText, answer, 'one door for tables and texts');
	answer({ request: 1, ok: false });
	await settle();
	assert.equal(refusal(page), say('.error.corpus_unavailable'));

	const { loadCorpus } = page.window.LAYOUT_ANALYSIS_HOST;
	const refused = loadCorpus('a');
	const plainly = loadCorpus('b');
	answer({ request: 2, ok: false, code: 'no_network' });
	answer({ request: 3, ok: false });
	await assert.rejects(refused, { message: 'no_network', code: 'corpus_text_unavailable' });
	await assert.rejects(plainly, { message: 'host refused', code: 'corpus_text_unavailable' });
	const missing = 'typing trainer: the host ran no tables for the corpus 7';
	const empty = loadCorpus(7);
	answer({ request: 4, ok: true });
	await assert.rejects(empty, { message: missing });
	delete page.window.LAYOUT_ANALYSIS_CORPORA;
	const none = loadCorpus(7);
	answer({ request: 5, ok: true });
	await assert.rejects(none, { message: missing, code: 'corpus_tables_unavailable' });
});

test("the host's own functions are kept, and texts asked of it only when it has them", async () => {
	const { page } = await openHosted({
		before: (window) => (window.LAYOUT_ANALYSIS_HOST = { openLink: 'kept' })
	});
	page.window.initData({ corpus_text: 'yes' });
	const host = page.window.LAYOUT_ANALYSIS_HOST;
	assert.deepEqual(Object.keys(host).sort(), ['loadCorpus', 'openLink']);
	page.window.initData({ corpus_text: true });
	assert.equal(page.window.LAYOUT_ANALYSIS_HOST, host);
	assert.deepEqual(Object.keys(host).sort(), ['loadCorpus', 'loadCorpusText', 'openLink']);
	await settle();
});

/** A corpus text as the register pins it, from its bytes. */
function pinned(bytes) {
	return {
		text: {
			path: 'texts/pinned.txt',
			sha256: createHash('sha256').update(bytes).digest('hex'),
			bytes: bytes.length
		}
	};
}

test("a text of the host is checked against the register's pin, then read", async () => {
	const { page, posted } = await openHosted();
	page.window.initData({ corpus_text: true });
	await settle();
	const { loadCorpusText } = page.window.LAYOUT_ANALYSIS_HOST;
	const answered = (corpus, bytes) => {
		const loading = loadCorpusText(corpus);
		const { request } = posted.at(-1);
		page.window.studioCorpusText({ request, ok: true, data: bytes.toString('base64') });
		return loading;
	};
	const bytes = Buffer.from('déjà vu 1', 'utf8');
	const corpus = pinned(bytes);
	assert.match(corpus.text.sha256, /^(..)*0[0-9a-f]/, 'a byte of the digest needs its zero');
	assert.equal(await answered(corpus, bytes), 'déjà vu 1');
	assert.deepEqual(posted.at(-1), {
		action: 'studio_corpus_text',
		request: 2,
		path: 'texts/pinned.txt',
		sha256: corpus.text.sha256,
		bytes: bytes.length
	});
	const code = 'corpus_text_unavailable';
	await assert.rejects(answered(corpus, bytes.subarray(1)), { message: 'corpus text size', code });
	const other = Buffer.from('déjà vu 2', 'utf8');
	await assert.rejects(answered(corpus, other), { message: 'corpus text digest', code });
	// Bytes that are no UTF-8 are refused, never read as something else.
	const broken = Buffer.from([0x61, 0xff]);
	await assert.rejects(answered(pinned(broken), broken), { name: 'TypeError' });
	// A window without Web Crypto cannot check the text.
	page.window.crypto = {};
	await assert.rejects(answered(corpus, bytes), { message: 'corpus text size', code });
});

// ============================
// ======= 2/ Import ==========
// ============================

/** The rows a file or the editor gives a layout. */
const rowsOf = (letter) => ({ KeyA: [letter, null, null, null] });

/**
 * Runs the readers the page asked for, one by one, as the browser loads them:
 * stand-ins with the real scripts' globals and shapes, that write down their calls.
 */
async function readersArrive(page, options = {}) {
	const calls = { read: [], checked: [], idle: page.idle };
	const stand = {
		'analysis_engine.js': () => {
			page.window.LAYOUT_ANALYSIS = {
				layoutFromRows(layout) {
					if (typeof layout.id !== 'string')
						throw new Error('layout_analysis: a layout needs an id');
					calls.checked.push(plain(layout));
					return { name: layout.id, fingering: 'standard', geometry: '', dead: {}, ...layout };
				}
			};
		},
		// A top-level const of a classic script: a global that is not a window property.
		'composer_data.js': () => page.evaluate('const LAYOUT_COMPOSER_DATA = { table: 1 };'),
		'composer_model.js': () => (page.window.LayoutComposer = { composer: 1 }),
		'toml_prelude.js': () => {
			if (!options.withoutToml) page.window.exports = {};
		},
		'smol-toml.js': () => {
			if (!options.withoutToml) page.window.exports.parse = () => 'toml';
		},
		'layout_formats.js': () => {
			page.window.LAYOUT_FORMATS = {
				EXTENSIONS: ['toml', 'klc', 'kb'],
				readBytes(name, bytes, tools) {
					calls.read.push({ name, bytes: [...bytes], tools });
					if (name === 'bad.klc') throw Object.assign(new Error('bad'), { code: 'unreadable' });
					return { format: 'toml', layout: { id: 'mine', name, rows: rowsOf('e') }, unmapped: [] };
				},
				refusalMessage: (error) => ({
					key: 'layout_analysis.layouts.import_failed',
					values: { reason: error.code || error.message }
				})
			};
		}
	};
	// The readers of more formats join LAYOUT_FORMATS: run after it, or they have nothing to join.
	for (const name of READERS.filter((reader) => reader.includes('/readers/')))
		stand[name.split('/').at(-1)] = () =>
			assert.ok(page.window.LAYOUT_FORMATS, `${name} runs once the formats are there`);
	for (const [index, name] of READERS.entries()) {
		assert.deepEqual(
			page.wanted(),
			READERS.slice(0, index + 1).map((reader) => `${ORIGIN}ui/${reader}`),
			'each reader is asked for once the one before it has run'
		);
		stand[name.split('/').at(-1)]();
		page.script(name).onload();
		await settle();
	}
	return calls;
}

/** Opens a page whose readers may be run by hand. */
function openReading(options = {}) {
	return openPage({
		...options,
		before(window, page) {
			const vm = require('node:vm');
			page.evaluate = (code) => vm.runInContext(code, window);
			if (options.before) options.before(window, page);
		}
	});
}

/** The visitor picks a file. */
async function importFile(page, name, content = 'x') {
	const picker = page.$('tr-import-file');
	picker.files = name
		? [{ name, arrayBuffer: async () => Uint8Array.from(Buffer.from(content)).buffer }]
		: [];
	picker.value = name ?? '';
	const event = picker.dispatch('change');
	await Promise.all(event.results);
	await settle();
	return picker;
}

test('the readers load while the page is idle, and name the files they open', async () => {
	const idle = [];
	const page = await openReading({
		before: (window) => (window.requestIdleCallback = (run) => idle.push(run))
	});
	assert.deepEqual(page.wanted(), [], 'the first paint waits for none of them');
	assert.equal(page.$('tr-import-file').accept, undefined);
	idle[0]();
	await settle();
	await readersArrive(page);
	assert.equal(page.$('tr-import-file').accept, '.toml,.klc,.kb');
	assert.equal(page.$('tr-import-file').closest('label').getAttribute('aria-disabled'), null);
	// A browser without that call uses a timer.
	const timed = await openReading();
	assert.deepEqual(timed.wanted(), []);
	timed.clock.advance(0);
	await settle();
	assert.deepEqual(timed.wanted(), [`${ORIGIN}ui/${READERS[0]}`]);
});

test('an imported file becomes a layout of the list, trained at once', async () => {
	const page = await openReading();
	page.clock.advance(0);
	await settle();
	const calls = await readersArrive(page);
	const picker = await importFile(page, 'mine.toml', 'hé');
	assert.equal(picker.value, '', 'the same file can be picked again');
	assert.equal(calls.read.length, 1);
	const { name, bytes, tools } = calls.read[0];
	assert.equal(name, 'mine.toml');
	assert.deepEqual(bytes, [...Buffer.from('hé')]);
	assert.deepEqual(Object.keys(tools).sort(), [
		'analysis',
		'composer',
		'parseToml',
		'scancodes',
		'table'
	]);
	assert.equal(tools.parseToml(), 'toml');
	assert.equal(tools.scancodes, page.window.LAYOUT_ANALYSIS_DATA.scancodes);
	assert.equal(tools.composer, page.window.LayoutComposer);
	assert.deepEqual(plain(tools.table), { table: 1 });
	assert.equal(tools.analysis, page.window.LAYOUT_ANALYSIS);
	assert.deepEqual(calls.checked, [
		{ id: 'mine', name: 'mine.toml', rows: rowsOf('e'), origin: 'user', source: 'mine.toml' }
	]);
	assert.equal(page.$('tr-layout').value, 'import:1');
	const listed = () => {
		const [group] = page.$('tr-layout').children;
		return [group.label, ...group.children.map((node) => `${node.value}=${node.textContent}`)];
	};
	assert.deepEqual(listed(), [say('.origin_imported'), 'import:1=mine.toml']);
	assert.equal(Object.hasOwn(page.saved(), 'layout'), false, 'a file is not there next time');
	await importFile(page, 'other.toml');
	assert.equal(page.$('tr-layout').value, 'import:2');
	assert.equal(page.text('tr-board-title'), say('.board_title', { name: 'other.toml' }));
	assert.deepEqual(listed(), [
		say('.origin_imported'),
		'import:1=mine.toml',
		'import:2=other.toml'
	]);
	// A layout that fails to load gives this one back.
	page.pick('tr-layout', 'thin');
	page.script('layouts.js').onerror();
	await settle();
	assert.equal(page.$('tr-layout').value, 'import:2');
	page.pick('tr-layout', 'import:1');
	assert.equal(page.text('tr-board-title'), say('.board_title', { name: 'mine.toml' }));
	await settle();
});

test('a file no reader opens is refused in its words; no file changes nothing', async () => {
	const page = await openReading();
	page.clock.advance(0);
	await settle();
	const calls = await readersArrive(page, { withoutToml: true });
	await importFile(page, 'bad.klc');
	assert.equal(calls.read[0].tools.parseToml, undefined);
	assert.equal(
		refusal(page),
		say('layout_analysis.layouts.import_failed', { reason: 'unreadable' })
	);
	assert.equal(page.$('tr-layout').value, 'ergopti');
	assert.equal(page.$('tr-layout').children.length, 3, 'nothing is listed for it');
	await importFile(page, null);
	assert.equal(calls.read.length, 1);
	assert.equal(
		refusal(page),
		say('layout_analysis.layouts.import_failed', { reason: 'unreadable' })
	);
});

test('a reader that does not load is named when a file is picked', async () => {
	const page = await openReading();
	page.clock.advance(0);
	await settle();
	page.script('analysis_engine.js').onerror();
	await settle();
	assert.equal(page.wanted().length, 1, 'the next ones are not asked for');
	await assert.rejects(importFile(page, 'mine.toml'), {
		message: 'typing trainer: ../layout_analysis/analysis_engine.js did not load'
	});
});

test('a window that inlines its scripts turns the import off and says why', async () => {
	const page = await openReading({ inlined: true });
	const picker = page.$('tr-import-file');
	assert.equal(picker.disabled, true);
	assert.equal(picker.closest('label').getAttribute('aria-disabled'), 'true');
	assert.equal(picker.closest('label').title, say('.import_unavailable'));
	page.clock.advance(0);
	await settle();
	assert.deepEqual(page.wanted(), []);
	await assert.rejects(importFile(page, 'mine.toml'), { message: 'inlined' });
	// Its editor's layouts cannot be read either: the list stays as it is.
	page.windowEvent(EDITOR_EVENT, { detail: [{ id: 'one', rows: rowsOf('e') }] });
	await settle();
	assert.equal(page.$('tr-layout').children.length, 3);
	// A page run without its own element (a host's evaluation) has no address either.
	const evaluated = await openPage({
		before: (window, { document }) =>
			Object.defineProperty(document, 'currentScript', { get: () => null, set() {} })
	});
	assert.equal(evaluated.$('tr-import-file').disabled, true);
	assert.equal(evaluated.field().disabled, false);
});

// ============================
// ======= 3/ Editor ==========
// ============================

test("the editor's layouts lead the list, follow it and fall back to Ergopti", async () => {
	const page = await openReading();
	const publish = async (detail) => {
		page.windowEvent(EDITOR_EVENT, { detail });
		await settle();
	};
	await publish([{ id: 'draft', name: 'Draft', rows: rowsOf('e') }]);
	assert.equal(page.$('tr-layout').children.length, 3, 'the readers come first');
	page.clock.advance(0);
	await settle();
	const calls = await readersArrive(page);
	const listed = () => {
		const [group] = page.$('tr-layout').children;
		return [group.label, ...group.children.map((node) => `${node.value}=${node.textContent}`)];
	};
	assert.deepEqual(listed(), [say('.origin_editor'), 'editor:draft=Draft']);
	assert.equal(calls.checked.length, 1);
	assert.equal(page.$('tr-layout').value, 'ergopti');

	page.pick('tr-layout', 'editor:draft');
	await settle();
	assert.equal(page.saved().layout, 'editor:draft');
	assert.equal(page.text('tr-board-title'), say('.board_title', { name: 'Draft' }));
	// Still open: the text under way goes on.
	const updates = page.board.updates.length;
	await publish([
		{ id: 'draft', name: 'Draft 2', rows: rowsOf('e') },
		{ id: 'other', name: 'Other', rows: rowsOf('a') }
	]);
	assert.deepEqual(listed(), [say('.origin_editor'), 'editor:draft=Draft 2', 'editor:other=Other']);
	assert.equal(page.$('tr-layout').value, 'editor:draft');
	assert.equal(page.board.updates.length, updates);
	page.pick('tr-layout', 'editor:other');
	assert.equal(page.text('tr-board-title'), say('.board_title', { name: 'Other' }));
	await settle();
	// Closed: Ergopti is trained again. Anything but a list is an empty one.
	await publish('closed');
	assert.equal(page.$('tr-layout').children.length, 3);
	assert.equal(page.$('tr-layout').value, 'ergopti');
	assert.equal(page.saved().layout, 'ergopti');
});

test('an empty editor list waits for no reader', async () => {
	const reasons = await uncaught(async () => {
		const page = await openReading({ inlined: true });
		page.clock.advance(0);
		await settle();
		page.windowEvent(EDITOR_EVENT, { detail: [] });
	});
	assert.deepEqual(reasons, []);
});
