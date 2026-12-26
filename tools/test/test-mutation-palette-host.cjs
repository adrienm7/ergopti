// tools/test/test-mutation-palette-host.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Host Messages Tests
 * DESCRIPTION:
 * What the shipped hotstring palette accepts from its host: malformed or foreign
 * messages, the first state's history, query and digit labels, the Linux
 * response envelope, and the request to turn into the short choice list.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load, hostState, SESSION } = require('./support/mutation-palette-page.cjs');

// =====================================
// ===== 1) What is not a state =====
// =====================================

for (const message of [
	null,
	{ entries: [] },
	{ session: 4, entries: [] },
	{ session: SESSION },
	{ session: SESSION, entries: 'none' }
]) {
	const it = load();
	it.receive(message);
	assert.equal(it.page().state, null, `${JSON.stringify(message)} is ignored`);
	assert.equal(it.rows().length, 0);
}

// ==================================
// ===== 2) The first state =====
// ==================================

{
	const it = load();
	it.open({ history: undefined, query: 'cv' });
	assert.equal(it.elements.search.value, 'cv', 'a query the host asks for');
	assert.deepEqual(it.triggers(), ['cv★']);
	assert.equal(it.focused(), it.elements.search);
	it.type('');
	it.key('ArrowUp');
	assert.equal(it.elements.search.value, '', 'no past search was given');
}
{
	const history = ['eme'];
	const it = load();
	it.open({ history });
	assert.equal(it.elements.search.value, '', 'no query asked: the field stays empty');
	assert.equal(it.rows().length, 3);
	it.type('cv');
	it.key('Enter');
	assert.deepEqual(it.last().history, ['cv', 'eme']);
	assert.deepEqual(history, ['eme'], 'the host’s own list is not rewritten');
	it.open({ history: ['other'], query: 'sig' });
	assert.equal(it.elements.search.value, 'cv', 'a later state keeps what one typed');
}
{
	const digits = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i'];
	const it = load();
	it.open({ keys: { modifier: 'ctrl', modifier_label: '', digits } });
	assert.equal(it.rows()[0].children[3].text, 'a', 'the labels of the emulated layout');
}
for (const isBase64 of [false, true]) {
	const it = load();
	const json = JSON.stringify(hostState());
	const payload = isBase64 ? Buffer.from(json).toString('base64') : encodeURIComponent(json);
	it.sandbox.__hostBridgeResponse('dl_bridge', isBase64, payload);
	assert.equal(it.rows().length, 0, 'another page’s answer is not read');
	it.sandbox.__hostBridgeResponse('hotstring_palette_bridge', isBase64, payload);
	assert.equal(it.rows().length, 3);
	assert.equal(it.triggers()[1], 'cv★', 'accents survive the transport');
}

// =================================
// ===== 3) The choice list =====
// =================================

const CHOICES = {
	session: 'choice-1',
	mode: 'choose',
	entries: [
		{ id: 'r1', output: 'Hello' },
		{ id: 'r2', output: 'Hey' }
	],
	keys: { modifier: 'ctrl', modifier_label: 'Ctrl+' }
};
{
	const it = load();
	it.receive(CHOICES);
	const caps = () => it.rows().map((row) => row.children[1].text);
	assert.deepEqual(caps(), ['1', '2']);
	assert.equal(it.elements.search.hidden, true);
	it.receive({ ...CHOICES, entries: [{ id: 'other', output: 'no' }] });
	assert.equal(it.rows().length, 2, 'the list opens once');
	it.pageKey({ key: 'Escape' });
	assert.deepEqual(it.last(), { action: 'cancel', session: 'choice-1' }, 'one answer, its own');
	assert.equal(it.sent().length, 2);
}
{
	const digits = ['&', 'é', '"', "'", '(', '-', 'è', '_', 'ç'];
	const it = load();
	it.receive({ ...CHOICES, keys: { digits } });
	assert.deepEqual(
		it.rows().map((row) => row.children[1].text),
		['&', 'é']
	);
}
{
	const it = load();
	it.open();
	it.receive(CHOICES);
	assert.equal(it.elements.search.hidden, false, 'the search is not replaced once shown');
	assert.equal(it.rows().length, 3);
}

(async () => {
	const keyboard = { getLayoutMap: () => Promise.resolve(new Map([['Digit1', 'q']])) };
	const it = load({ keyboard });
	it.receive(CHOICES);
	await new Promise((resolve) => setImmediate(resolve));
	assert.equal(it.rows()[0].children[1].text, 'Q', 'the list redraws once the layout answers');
	console.log('PASS hotstring palette host messages (refused, first state, envelope, choices)');
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
