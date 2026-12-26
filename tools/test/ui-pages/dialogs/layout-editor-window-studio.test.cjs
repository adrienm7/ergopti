// tools/test/ui-pages/dialogs/layout-editor-window-studio.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Window — Studio Data
 * DESCRIPTION:
 * Runs the window's real script and pins the Studio's data path: the read of
 * « My typing », the host requests matched by number, the personal layout
 * store, corpora, hotstrings, workspace and the export adapter.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const vm = require('node:vm');
const test = require('node:test');

const {
	exchange,
	outcome,
	plain,
	ready,
	rejected,
	resolved,
	states
} = require('../support/mutation-layout-editor-window-page.cjs');

const UNREADABLE = 'layout_editor.studio.keystats.keystats_unreadable';
const ABSENT = 'layout_editor.studio.keystats.keystats_absent';

// ===================================
// ===================================
// ======= 1/ « My typing » ==========
// ===================================
// ===================================

test('the window reads « My typing » once, when the host has it', () => {
	const page = ready();
	for (const keystats of [undefined, false, 'yes']) page.window.initData({ keystats });
	assert.deepEqual(page.flush(), []);
	page.window.initData({ keystats: true });
	assert.deepEqual(page.flush(), [{ action: 'keystats_ngrams' }]);
	assert.deepEqual(states(page), [{ state: 'loading', reason: '' }]);
	page.window.keystatsNgrams({ ok: false });
	page.window.initData({ keystats: true });
	assert.deepEqual(page.flush(), []);
});

test('one read runs at a time and an answer frees the next', () => {
	const page = ready();
	page.window.loadKeystats();
	page.window.loadKeystats();
	assert.deepEqual(page.flush(), [{ action: 'keystats_ngrams' }]);
	assert.equal(states(page).length, 1);
	page.window.keystatsNgrams(null);
	page.window.loadKeystats();
	assert.deepEqual(page.flush(), [{ action: 'keystats_ngrams' }]);
});

test('a missing store is « absent » only for the automatic read', () => {
	const refusal = { ok: false, code: 'keystats_absent' };
	const automatic = ready();
	automatic.window.initData({ keystats: true });
	automatic.window.keystatsNgrams(refusal);
	assert.deepEqual(states(automatic)[1], { state: 'absent', reason: ABSENT });

	const unreadable = ready();
	unreadable.window.initData({ keystats: true });
	unreadable.window.keystatsNgrams({ ok: false, code: 'keystats_unreadable' });
	assert.deepEqual(states(unreadable)[1], { state: 'failed', reason: UNREADABLE });

	const asked = ready();
	asked.window.loadKeystats();
	asked.window.keystatsNgrams(refusal);
	assert.deepEqual(states(asked)[1], { state: 'failed', reason: ABSENT });

	const unsolicited = ready();
	unsolicited.window.keystatsNgrams(refusal);
	assert.deepEqual(states(unsolicited), [{ state: 'failed', reason: ABSENT }]);
});

test('every other answer reads as unreadable and keeps the data', () => {
	const chars = {};
	const notAnObject = Object.assign(() => {}, { chars });
	const answers = [
		null,
		{},
		{ ok: false, ngrams: { chars } },
		{ ok: 'yes', ngrams: { chars } },
		{ ok: true },
		{ ok: true, ngrams: null },
		{ ok: true, ngrams: notAnObject },
		{ ok: true, ngrams: {} },
		{ ok: true, ngrams: { chars: 'abc' } },
		{ ok: false, code: 'other' },
		{ ok: false, code: 'toString' },
		{ ok: false, code: ['keystats_absent'] }
	];
	for (const answer of answers) {
		const page = ready();
		page.window.keystatsNgrams(answer);
		assert.deepEqual(states(page), [{ state: 'failed', reason: UNREADABLE }]);
		assert.deepEqual(page.record.calls, []);
		assert.equal(vm.runInContext('_keystatsNgrams', page.context), null);
	}
});

test('the refusal is shown translated', () => {
	const page = ready();
	page.window.initData({ strings: { [ABSENT]: 'Rien encore' } });
	page.window.keystatsNgrams({ ok: false, code: 'keystats_absent' });
	assert.deepEqual(states(page), [{ state: 'failed', reason: 'Rien encore' }]);
});

test('the counts become checked tables announced to the panels', () => {
	const page = ready();
	const ngrams = { chars: {}, source: 'store' };
	page.window.keystatsNgrams({ ok: true, ngrams });
	assert.deepEqual(page.calls('analysis.ngramsFromKeystats'), [[ngrams, { tokens: true }]]);
	assert.deepEqual(page.calls('analysis.prepareNgrams'), [[{ from: 'store' }]]);
	assert.deepEqual(page.record.events, [{ type: 'studio-ngrams', detail: { from: 'store' } }]);
	assert.deepEqual(plain(vm.runInContext('_keystatsNgrams', page.context)), { from: 'store' });
});

test('the final table is checked too', () => {
	const page = ready();
	page.window.LAYOUT_ANALYSIS.ngramsFromKeystats = () => ({ id: 'all', final: { id: 'final' } });
	page.window.keystatsNgrams({ ok: true, ngrams: { chars: {} } });
	assert.deepEqual(page.calls('analysis.prepareNgrams'), [
		[{ id: 'all', final: { id: 'final' } }],
		[{ id: 'final' }]
	]);
});

test('a table the engine refuses is logged and the previous one stays', () => {
	const page = ready();
	page.window.keystatsNgrams({ ok: true, ngrams: { chars: {}, source: 'first' } });
	const error = new Error('bad table');
	page.window.LAYOUT_ANALYSIS.prepareNgrams = () => {
		throw error;
	};
	page.record.events.length = 0;
	page.record.errors.length = 0;
	page.window.keystatsNgrams({ ok: true, ngrams: { chars: {}, source: 'second' } });
	assert.equal(page.record.errors.length, 1);
	assert.equal(page.record.errors[0][0], error);
	assert.deepEqual(page.record.events, [
		{ type: 'studio-ngrams-state', detail: { state: 'failed', reason: UNREADABLE } }
	]);
	assert.deepEqual(plain(vm.runInContext('_keystatsNgrams', page.context)), { from: 'first' });
});

test('a translation replaces its numbered arguments only', () => {
	const page = ready();
	page.window.initData({ strings: { k: '{1}-{2}-{1} {3} {10} {x}' } });
	assert.equal(page.window.tr('k', 'a', 0), 'a-0-a {3} {10} {x}');
	const ten = Array.from({ length: 10 }, (unused, i) => 'v' + (i + 1));
	assert.equal(page.window.tr('k', ...ten), 'v1-v2-v1 v3 v10 {x}');
	assert.equal(page.window.tr('no.such {1}', 'z'), 'no.such z');
	assert.equal(page.window.tr('toString'), 'toString');
});

// ===================================
// ===================================
// ======= 2/ Host Requests ==========
// ===================================
// ===================================

test('answers settle the request they number', async () => {
	const page = ready();
	const first = page.window.studioRequest('studio_layouts');
	const second = page.window.studioRequest('studio_corpus', { id: 'x' });
	assert.deepEqual(page.flush(), [
		{ action: 'studio_layouts', request: 1 },
		{ action: 'studio_corpus', request: 2, id: 'x' }
	]);
	page.window.studioLayouts(null);
	page.window.studioLayouts({ request: 99, ok: true });
	assert.deepEqual(await outcome(first), { state: 'pending' });
	page.window.studioLayouts({ request: 2, ok: true, n: 2 });
	assert.deepEqual(await outcome(second), resolved({ request: 2, ok: true, n: 2 }));
	assert.deepEqual(await outcome(first), { state: 'pending' });
	page.window.studioLayouts({ request: 1, ok: 'yes' });
	assert.deepEqual(await outcome(first), rejected('host_save_failed'));
	const third = page.window.studioRequest('close');
	page.window.studioLayouts({ request: 3, ok: false, code: 'c', detail: 'd' });
	assert.deepEqual(await outcome(third), rejected('c', 'd'));
});

test('every reply handler of the host settles a request', async () => {
	const page = ready();
	for (const handler of [
		'sourceSaved',
		'studioLayouts',
		'studioLayoutResult',
		'studioCorpus',
		'luaExportResult',
		'kbdSetupStub',
		'studioWorkspace',
		'studioWorkspaceResult',
		'studioProfile',
		'studioProfileResult',
		'studioHotstrings',
		'studioCorpusText'
	]) {
		const { result } = await exchange(page, () => page.window.studioRequest('close'), handler, {
			ok: true
		});
		assert.equal(result.state, 'resolved', handler);
	}
});

test('the store waits for the host to offer it', async () => {
	const page = ready();
	const listed = page.window.LAYOUT_ANALYSIS_HOST.store.list();
	await outcome(listed);
	assert.deepEqual(page.flush(), []);
	page.window.initData({ studio_store: true });
	await outcome(listed);
	assert.deepEqual(page.flush(), [{ action: 'studio_layouts', request: 1 }]);
	page.window.studioLayouts({ request: 1, ok: true, layouts: ['{"id":"a"}', '{"id":"b"}'] });
	assert.deepEqual(await outcome(listed), resolved([{ id: 'a' }, { id: 'b' }]));
});

test('a host without a store refuses every store call', async () => {
	for (const studio_store of [false, undefined, 'yes']) {
		const page = ready();
		const store = page.window.LAYOUT_ANALYSIS_HOST.store;
		const early = store.list();
		page.window.initData({ studio_store });
		const results = await Promise.all(
			[
				early,
				store.save({ id: 'a' }),
				store.remove('a'),
				store.loadProfile(),
				store.saveProfile(null)
			].map(outcome)
		);
		for (const result of results) assert.deepEqual(result, rejected('studio_store_unavailable'));
		assert.deepEqual(page.flush(), []);
	}
});

test('the store posts and reads its layouts and profile', async () => {
	const page = ready();
	page.window.initData({ studio_store: true });
	const store = page.window.LAYOUT_ANALYSIS_HOST.store;
	const run = (start, answer) => exchange(page, start, 'studioLayoutResult', answer);

	for (const layouts of [undefined, 'abc']) {
		const { result } = await run(() => store.list(), { ok: true, layouts });
		assert.deepEqual(result, resolved([]));
	}

	let round = await run(() => store.save({ id: 'a', n: 1 }), { ok: true });
	assert.deepEqual(round.sent, {
		action: 'studio_layout_save',
		request: round.sent.request,
		id: 'a',
		text: '{"id":"a","n":1}'
	});
	assert.deepEqual(round.result, resolved(undefined));

	round = await run(() => store.remove('a'), { ok: true });
	assert.deepEqual(round.sent, {
		action: 'studio_layout_remove',
		request: round.sent.request,
		id: 'a'
	});
	assert.deepEqual(round.result, resolved(undefined));

	round = await run(() => store.loadProfile(), { ok: true, profile: '{"f":2}' });
	assert.deepEqual(round.sent, { action: 'studio_profile_load', request: round.sent.request });
	assert.deepEqual(round.result, resolved({ f: 2 }));
	round = await run(() => store.loadProfile(), { ok: true });
	assert.deepEqual(round.result, resolved(null));

	round = await run(() => store.saveProfile({ f: 3 }), { ok: true });
	assert.deepEqual(round.sent, {
		action: 'studio_profile_save',
		request: round.sent.request,
		text: '{"f":3}'
	});
	assert.deepEqual(round.result, resolved(undefined));
	round = await run(() => store.saveProfile(null), { ok: true });
	assert.deepEqual(round.sent, {
		action: 'studio_profile_save',
		request: round.sent.request,
		reset: true
	});
});

test('a corpus is loaded by the host and checked in the page', async () => {
	const page = ready();
	const load = (id) =>
		exchange(page, () => page.window.LAYOUT_ANALYSIS_HOST.loadCorpus(id), 'studioCorpus', {
			ok: true
		});
	/** The load must fail on the missing tables, naming the corpus. */
	const missing = async (id) => {
		const { result } = await load(id);
		assert.equal(result.state, 'rejected');
		assert.equal(result.error.message, 'the host ran no tables for the corpus ' + id);
	};

	const promise = page.window.LAYOUT_ANALYSIS_HOST.loadCorpus(7);
	assert.deepEqual(page.flush(), [{ action: 'studio_corpus', request: 1, id: '7' }]);
	page.window.studioCorpus({ request: 1, ok: false, code: 'gone' });
	assert.deepEqual(await outcome(promise), rejected('gone'));

	await missing('fr');
	page.window.LAYOUT_ANALYSIS_CORPORA = { en: { t: 1 } };
	await missing('fr');
	assert.deepEqual((await load('en')).result, resolved(undefined));
});

test('the workspace is read and saved as text', async () => {
	const page = ready();
	page.window.initData({ studio_workspace: true });
	page.window.sourceData({});
	const workspace = page.record.mounts[0].options.workspace;
	let round = await exchange(page, () => workspace.load(), 'studioWorkspace', {
		ok: true,
		workspace: '{"t":1}'
	});
	assert.deepEqual(round.sent, { action: 'studio_workspace_load', request: 1 });
	assert.deepEqual(round.result, resolved('{"t":1}'));
	round = await exchange(page, () => workspace.load(), 'studioWorkspace', { ok: true });
	assert.deepEqual(round.result, resolved(null));
	round = await exchange(page, () => workspace.save('text'), 'studioWorkspaceResult', {
		ok: true
	});
	assert.deepEqual(round.sent, { action: 'studio_workspace_save', request: 3, text: 'text' });
	assert.deepEqual(round.result, resolved(undefined));
});

test('hotstrings are offered only by a host that reads them', async () => {
	const page = ready();
	const host = page.window.LAYOUT_ANALYSIS_HOST;
	assert.equal(host.loadHotstrings, undefined);
	page.window.initData({ studio_hotstrings: true });
	const round = await exchange(page, () => host.loadHotstrings(), 'studioHotstrings', {
		ok: true,
		hotstrings: [{ t: 'a' }]
	});
	assert.deepEqual(round.sent, {
		action: 'studio_hotstrings',
		request: 1,
		sections: ['first', 'second']
	});
	assert.deepEqual(round.result, resolved([{ t: 'a' }]));
	page.window.initData({ studio_hotstrings: 'yes' });
	assert.equal('loadHotstrings' in host, false);
});

// ===================================
// ===================================
// ======= 3/ Corpus Text ============
// ===================================
// ===================================

const TEXT = 'été ✓';
const BYTES = Buffer.from(TEXT, 'utf8');
const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const pinned = (bytes) => ({ path: 'c/fr.txt', sha256: sha(bytes), bytes: bytes.length });
const UNAVAILABLE = rejected('corpus_text_unavailable', 'c/fr.txt');

/**
 * Asks for a corpus text and answers each request with the next bytes.
 * @param {object} text The pinned description.
 * @param {Array<Buffer|undefined>} answers
 */
async function corpusText(text, answers) {
	const page = ready();
	page.window.initData({ studio_corpus_text: true });
	const promise = page.window.LAYOUT_ANALYSIS_HOST.loadCorpusText({ text });
	const sent = [];
	for (const bytes of answers) {
		await outcome(promise);
		const messages = page.flush();
		assert.equal(messages.length, 1);
		sent.push(messages[0]);
		page.window.studioCorpusText({
			request: messages[0].request,
			ok: true,
			data: bytes && bytes.toString('base64')
		});
	}
	const result = await outcome(promise);
	assert.deepEqual(page.flush(), []);
	return { sent, result };
}

test('a corpus text matching its pin is decoded at once', async () => {
	const { sent, result } = await corpusText(pinned(BYTES), [BYTES]);
	assert.deepEqual(sent, [
		{ action: 'studio_corpus_text', request: 1, ...pinned(BYTES), refresh: false }
	]);
	assert.deepEqual(result, resolved(TEXT));
});

test('a stale copy is asked again past the cache, once', async () => {
	// Same length, other bytes; then same hash claim, other length.
	const stale = Buffer.from(BYTES);
	stale[0] ^= 1;
	for (const bad of [stale, Buffer.from('short')]) {
		const { sent, result } = await corpusText(pinned(BYTES), [bad, BYTES]);
		assert.deepEqual(
			sent.map((message) => message.refresh),
			[false, true]
		);
		assert.deepEqual(result, resolved(TEXT));
		const refused = await corpusText(pinned(BYTES), [bad, bad]);
		assert.deepEqual(refused.result, UNAVAILABLE);
	}
});

test('the length is checked as well as the hash', async () => {
	const wrong = { ...pinned(BYTES), bytes: BYTES.length + 1 };
	const { result } = await corpusText(wrong, [BYTES, BYTES]);
	assert.deepEqual(result, UNAVAILABLE);
});

test('an answer without bytes is refused', async () => {
	const { result } = await corpusText(pinned(BYTES), [undefined]);
	assert.deepEqual(result, UNAVAILABLE);
});

test('bytes that are not UTF-8 are refused, never patched', async () => {
	const broken = Buffer.from([0x61, 0xff, 0x62]);
	const { result } = await corpusText(pinned(broken), [broken]);
	assert.equal(result.state, 'rejected');
});

test('a corpus without a pinned text asks nothing', async () => {
	const page = ready();
	page.window.initData({ studio_corpus_text: true });
	const host = page.window.LAYOUT_ANALYSIS_HOST;
	for (const corpus of [
		undefined,
		{},
		{ text: { bytes: 1 } },
		{ text: { sha256: 5, bytes: 1 } },
		{ text: { sha256: 'a' } },
		{ text: { sha256: 'a', bytes: 1.5 } },
		{ text: { sha256: 'a', bytes: '1' } }
	]) {
		assert.deepEqual(
			await outcome(host.loadCorpusText(corpus)),
			rejected('corpus_text_unavailable')
		);
	}
	assert.deepEqual(page.flush(), []);
	page.window.initData({ studio_corpus_text: 1 });
	assert.equal('loadCorpusText' in host, false);
});
