// tools/test/ui-pages/dialogs/layout-editor-window-host.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Window — Page Load And Host Actions
 * DESCRIPTION:
 * Runs the window's real script and pins its language, its translations, the
 * allowlist of actions and each request it settles with the host: save,
 * install, emulate, sources, pick, navigation layer and downloads.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');

const {
	element,
	loadPage,
	outcome,
	plain
} = require('../support/mutation-layout-editor-window-page.cjs');

const ACTIONS = [
	'ready',
	'close',
	'composer_open',
	'composer_save',
	'composer_emulate',
	'source_open',
	'source_save',
	'source_pick',
	'source_export',
	'nav_save',
	'keystats_ngrams',
	'open_link',
	'studio_layouts',
	'studio_layout_save',
	'studio_layout_remove',
	'studio_corpus',
	'studio_profile_load',
	'studio_profile_save',
	'studio_workspace_load',
	'studio_workspace_save',
	'studio_hotstrings',
	'studio_corpus_text',
	'lua_export',
	'kbd_setup_stub'
];

/** A loaded page whose « ready » message is already delivered. */
function ready(options) {
	const page = loadPage(options);
	page.flush();
	return page;
}

test('the page names its bridge and posts ready once, deferred', () => {
	const page = loadPage({ locale: 'de' });
	assert.deepEqual(page.record.bridges, ['layout_editor_window_bridge']);
	assert.deepEqual(page.record.posted, []);
	assert.deepEqual(page.record.delays, [0]);
	assert.deepEqual(page.flush(), [{ action: 'ready' }]);
});

test('a seeded locale sets the page language', () => {
	const page = loadPage({ locale: 'de' });
	assert.deepEqual(page.record.locales, ['de']);
	assert.deepEqual(page.record.errors, []);
});

test('no usable locale is reported and leaves the language alone', () => {
	for (const options of [{}, { locale: '' }, { locale: 5 }]) {
		const page = loadPage(options);
		assert.deepEqual(page.record.locales, []);
		assert.deepEqual(page.record.errors, [
			['layout editor window: no window._i18n_locale seeded; the page language stays fr']
		]);
	}
});

test('every allowlisted action is posted, with its extra fields', () => {
	const page = ready();
	for (const action of ACTIONS) {
		page.window.send(action);
		assert.deepEqual(page.flush(), [{ action }]);
	}
	page.window.send('close', { why: 'x' });
	assert.deepEqual(page.flush(), [{ action: 'close', why: 'x' }]);
});

test('an unknown action throws and posts nothing', () => {
	const page = ready();
	assert.throws(() => page.window.send('delete_all'), {
		message: 'layout editor window: unknown action delete_all'
	});
	assert.throws(() => page.window.send(''));
	assert.deepEqual(page.flush(), []);
});

/** The elements one translation pass visits. */
function translatable() {
	const icon = element('svg', { 'aria-hidden': 'true' });
	const upperIcon = element('SVG', { 'aria-hidden': 'true' });
	const shownSvg = element('svg');
	const hiddenSpan = element('SPAN', { 'aria-hidden': 'true' });
	const withChild = (child, key) => {
		const el = element('BUTTON', { 'data-i18n': key });
		el.firstElementChild = child;
		return el;
	};
	const labels = {
		plain: element('P', { 'data-i18n': 'a' }),
		missing: element('P', { 'data-i18n': 'absent' }),
		inherited: element('P', { 'data-i18n': 'toString' }),
		icon: withChild(icon, 'a'),
		upperIcon: withChild(upperIcon, 'a'),
		shownSvg: withChild(shownSvg, 'a'),
		hiddenSpan: withChild(hiddenSpan, 'a'),
		title: element('TITLE', { 'data-i18n': 'b' })
	};
	const inputs = {
		named: element('INPUT', { 'data-i18n-placeholder': 'b' }),
		missing: element('INPUT', { 'data-i18n-placeholder': 'absent' })
	};
	const select = element('SELECT', { 'data-i18n-option-prefix': 'opt' });
	const known = element('OPTION');
	known.value = 'one';
	const unknown = element('OPTION');
	unknown.value = 'two';
	select.children = [known, unknown];
	return {
		icons: { icon, upperIcon },
		labels,
		inputs,
		options: { known, unknown },
		translated: {
			'[data-i18n]': Object.values(labels),
			'[data-i18n-placeholder]': Object.values(inputs),
			'select[data-i18n-option-prefix]': [select]
		}
	};
}

test('host strings overlay the seeded ones and translate the document', () => {
	const dom = translatable();
	const seeded = { a: 'seeded A', b: 'seeded B' };
	const page = ready({ seeded, translated: dom.translated });
	page.window.initData({ strings: { a: 'host A', 'opt.one': 'One' } });

	assert.deepEqual(plain(page.window._i18n_strings), {
		a: 'host A',
		b: 'seeded B',
		'opt.one': 'One'
	});
	assert.deepEqual(seeded, { a: 'seeded A', b: 'seeded B' });
	assert.equal(dom.labels.plain.textContent, 'host A');
	assert.equal(dom.labels.plain.replaced, null);
	assert.equal(dom.labels.missing.textContent, 'untouched');
	assert.equal(dom.labels.inherited.textContent, 'untouched');
	for (const name of ['icon', 'upperIcon']) {
		assert.equal(dom.labels[name].replaced.length, 2);
		assert.equal(dom.labels[name].replaced[0], dom.icons[name]);
		assert.equal(dom.labels[name].replaced[1], 'host A');
		assert.equal(dom.labels[name].textContent, 'untouched');
	}
	for (const name of ['shownSvg', 'hiddenSpan']) {
		assert.equal(dom.labels[name].textContent, 'host A');
		assert.equal(dom.labels[name].replaced, null);
	}
	assert.equal(page.document.title, 'seeded B');
	assert.equal(dom.labels.title.textContent, 'untouched');
	assert.equal(dom.inputs.named.placeholder, 'seeded B');
	assert.equal('placeholder' in dom.inputs.missing, false);
	assert.equal(dom.options.known.textContent, 'One');
	assert.equal(dom.options.unknown.textContent, 'untouched');
	assert.deepEqual(page.record.events, [{ type: 'i18n:applied', detail: null }]);
});

test('strings translate without a seeded catalogue', () => {
	const page = ready();
	page.window.initData({ strings: { a: 'A' } });
	assert.deepEqual(plain(page.window._i18n_strings), { a: 'A' });
});

test('initData without an object of strings translates nothing', () => {
	const page = ready();
	for (const strings of [undefined, null, 'text']) page.window.initData({ strings });
	assert.deepEqual(page.record.events, []);
	assert.equal(page.window._i18n_strings, undefined);
});

test('initData ignores anything but an object', async () => {
	const page = ready();
	for (const data of [undefined, null, '', 'junk', 7]) page.window.initData(data);
	// An ignored call must not have refused the store either.
	const listed = page.window.LAYOUT_ANALYSIS_HOST.store.list();
	page.window.initData({ studio_store: true });
	assert.deepEqual(await outcome(listed), { state: 'pending' });
	assert.deepEqual(page.flush(), [{ action: 'studio_layouts', request: 1 }]);
});

test('a save posts the file and settles on sourceResult', async () => {
	const page = ready();
	const saved = page.window.hostSave('a.toml', 'body', 'text/plain', { c: 1 });
	assert.deepEqual(page.flush(), [
		{ action: 'source_save', filename: 'a.toml', text: 'body', compiled: { c: 1 } }
	]);
	const busy = page.window.hostSave('b.toml', 'other');
	assert.deepEqual(await outcome(busy), {
		state: 'rejected',
		error: { code: 'save_busy', path: 'b.toml' }
	});
	assert.deepEqual(page.flush(), []);
	assert.deepEqual(await outcome(saved), { state: 'pending' });
	page.window.sourceResult({ ok: true });
	assert.deepEqual(await outcome(saved), { state: 'resolved', value: undefined });

	const next = page.window.hostSave('b.toml', 'other');
	assert.deepEqual(page.flush(), [{ action: 'source_save', filename: 'b.toml', text: 'other' }]);
	page.window.sourceResult({ ok: true });
	assert.equal((await outcome(next)).state, 'resolved');
});

/**
 * Checks the refusals one reply handler makes.
 * @param {Function} start Opens a fresh request and returns its promise.
 * @param {Function} answer Delivers the host's answer.
 */
async function refusals(start, answer) {
	for (const [result, error] of [
		[null, { code: 'host_save_failed', path: '' }],
		[{}, { code: 'host_save_failed', path: '' }],
		[{ ok: 'yes' }, { code: 'host_save_failed', path: '' }],
		[
			{ ok: false, code: 'denied', detail: 'why' },
			{ code: 'denied', path: 'why' }
		]
	]) {
		const promise = start();
		answer(result);
		assert.deepEqual(await outcome(promise), { state: 'rejected', error });
	}
}

test('a refused save rejects with the host code and detail', async () => {
	const page = ready();
	page.window.sourceResult({ ok: true });
	page.window.sourceResult({ ok: false });
	await refusals(
		() => page.window.hostSave('a', 'b'),
		(result) => page.window.sourceResult(result)
	);
});

test('an install posts only the fields the source has', async () => {
	const page = ready();
	page.window.hostInstall({ source: 's', keylayout: 'k', dll_name: 'ignored' });
	assert.deepEqual(page.flush(), [
		{ action: 'composer_save', source: 's', keylayout: 'k', use: true }
	]);
	page.window.composerResult({ action: 'composer_save', ok: true });
	page.window.hostInstall({
		source: 's',
		keylayout: 'k',
		emulation: 'e',
		target: 't',
		dll_name: 'n',
		dlls: ['d']
	});
	assert.deepEqual(page.flush(), [
		{
			action: 'composer_save',
			source: 's',
			keylayout: 'k',
			use: true,
			emulation: 'e',
			target: 't',
			dll_name: 'n',
			dlls: ['d']
		}
	]);
});

test('an emulation posts the source and its table', () => {
	const page = ready();
	page.window.hostEmulate({ source: 's', keylayout: 'k', target: 't' });
	assert.deepEqual(page.flush(), [{ action: 'composer_emulate', source: 's', keylayout: 'k' }]);
	page.window.composerResult({ action: 'composer_emulate', ok: true });
	page.window.hostEmulate({ source: 's', keylayout: 'k', emulation: 'e' });
	assert.deepEqual(page.flush(), [
		{ action: 'composer_emulate', source: 's', keylayout: 'k', emulation: 'e' }
	]);
});

for (const [name, action] of [
	['hostInstall', 'composer_save'],
	['hostEmulate', 'composer_emulate']
]) {
	const other = action === 'composer_save' ? 'composer_emulate' : 'composer_save';
	const busy = { state: 'rejected', error: { code: 'save_busy', path: action } };

	test(name + ' refuses to run beside an install, an emulation or a save', async () => {
		const page = ready();
		page.window.hostInstall({});
		assert.deepEqual(await outcome(page.window[name]({})), busy);
		page.window.composerResult({ action: 'composer_save', ok: true });
		page.window.hostEmulate({});
		assert.deepEqual(await outcome(page.window[name]({})), busy);
		page.window.composerResult({ action: 'composer_emulate', ok: true });
		page.window.hostSave('a', 'b');
		page.flush();
		assert.deepEqual(await outcome(page.window[name]({})), busy);
		assert.deepEqual(page.flush(), []);
	});

	test(name + ' settles only on the answer to its own action', async () => {
		const page = ready();
		page.window.composerResult({ action, ok: true });
		const promise = page.window[name]({});
		page.window.composerResult(null);
		page.window.composerResult({ action: other, ok: true });
		assert.deepEqual(await outcome(promise), { state: 'pending' });
		page.window.composerResult({ action, ok: true, pending: true });
		assert.deepEqual(await outcome(promise), { state: 'resolved', value: { pending: true } });
		const next = page.window[name]({});
		page.window.composerResult({ action, ok: true, pending: 'yes' });
		assert.deepEqual(await outcome(next), { state: 'resolved', value: { pending: false } });
		await refusals(
			() => page.window[name]({}),
			// A null answer names no action and is ignored: it stands for a bare one here.
			(result) => page.window.composerResult({ action, ...result })
		);
	});
}

test('the composer sources are asked once at a time', async () => {
	const page = ready();
	page.window.composerData({ sources: [1] });
	const sources = page.window.hostSources();
	assert.deepEqual(page.flush(), [{ action: 'composer_open' }]);
	assert.deepEqual(await outcome(page.window.hostSources()), {
		state: 'rejected',
		error: { code: 'save_busy', path: 'composer_open' }
	});
	page.window.composerData({ sources: [{ id: 'x' }] });
	assert.deepEqual(await outcome(sources), { state: 'resolved', value: [{ id: 'x' }] });
	for (const data of [null, {}, { sources: 'abc' }]) {
		const promise = page.window.hostSources();
		page.window.composerData(data);
		assert.deepEqual(await outcome(promise), { state: 'resolved', value: [] });
	}
});

test('a picked file settles on sourcePicked', async () => {
	const page = ready();
	page.window.sourcePicked({ text: 'x' });
	page.window.sourcePicked({ code: 'x' });
	const picked = page.window.hostPick();
	assert.deepEqual(page.flush(), [{ action: 'source_pick' }]);
	assert.deepEqual(await outcome(page.window.hostPick()), {
		state: 'rejected',
		error: { code: 'save_busy', path: 'source_pick' }
	});
	page.window.sourcePicked({ filename: 'f', text: '' });
	assert.deepEqual(await outcome(picked), {
		state: 'resolved',
		value: { filename: 'f', text: '' }
	});
	for (const [data, expected] of [
		[null, { state: 'resolved', value: null }],
		[{}, { state: 'resolved', value: null }],
		[{ text: 3 }, { state: 'resolved', value: null }],
		[
			{ code: 7, text: 't' },
			{ state: 'resolved', value: { code: 7, text: 't' } }
		],
		[{ code: 'bad' }, { state: 'rejected', error: { code: 'bad', path: '' } }],
		[
			{ code: 'bad', detail: 'd' },
			{ state: 'rejected', error: { code: 'bad', path: 'd' } }
		]
	]) {
		const promise = page.window.hostPick();
		page.window.sourcePicked(data);
		assert.deepEqual(await outcome(promise), expected);
	}
});

test('the navigation layer save settles on navResult', async () => {
	const page = ready();
	page.window.navResult({ saved: true });
	page.window.navResult({ saved: false });
	const applied = page.window.hostApplyNav('layers');
	assert.deepEqual(page.flush(), [{ action: 'nav_save', text: 'layers' }]);
	assert.deepEqual(await outcome(page.window.hostApplyNav('other')), {
		state: 'rejected',
		error: { code: 'save_busy', path: 'nav_save' }
	});
	page.window.navResult({ saved: true, applied: true });
	assert.deepEqual(await outcome(applied), { state: 'resolved', value: { applied: true } });
	const stored = page.window.hostApplyNav('t');
	page.window.navResult({ saved: true, applied: 'yes' });
	assert.deepEqual(await outcome(stored), { state: 'resolved', value: { applied: false } });

	const generic = { code: 'host_save_failed', path: '' };
	for (const [result, error] of [
		[null, generic],
		[{}, generic],
		[{ saved: 'yes' }, generic],
		[{ saved: false, errors: [] }, generic],
		[{ saved: false, errors: [null] }, generic],
		[{ saved: false, errors: [{}] }, generic],
		[{ saved: false, errors: { 0: { code: 'no', detail: 'no' } } }, generic],
		[
			{ saved: false, errors: [{ code: 'c1', detail: 'd1' }, { code: 'c2' }] },
			{ code: 'c1', path: 'd1' }
		]
	]) {
		const promise = page.window.hostApplyNav('t');
		page.window.navResult(result);
		assert.deepEqual(await outcome(promise), { state: 'rejected', error });
	}
});

test('a download posts its bytes as base64 and settles on exportResult', async () => {
	const page = ready();
	page.window.exportResult({ ok: true });
	page.window.exportResult({ ok: false });
	const saved = page.window.hostSaveBinary('f.bin', Uint8Array.from([0, 127, 255, 10]));
	assert.deepEqual(page.flush(), [
		{ action: 'source_export', filename: 'f.bin', data: 'AH//Cg==' }
	]);
	assert.deepEqual(await outcome(page.window.hostSaveBinary('g', new Uint8Array(1))), {
		state: 'rejected',
		error: { code: 'save_busy', path: 'g' }
	});
	page.window.exportResult({ ok: true, path: '/dl/f.bin' });
	assert.deepEqual(await outcome(saved), { state: 'resolved', value: '/dl/f.bin' });
	await refusals(
		() => page.window.hostSaveBinary('h', new Uint8Array(1)),
		(result) => page.window.exportResult(result)
	);
});

test('base64 encodes every chunk of a large file once, in order', () => {
	const page = ready();
	for (const size of [0, 0x8000 - 1, 0x8000, 0x8000 + 1, 0x8000 * 3 + 5]) {
		const bytes = Uint8Array.from({ length: size }, (unused, i) => (i * 7 + (i >> 15)) & 255);
		assert.equal(page.window.base64Of(bytes), Buffer.from(bytes).toString('base64'));
	}
});
