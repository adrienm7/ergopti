// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-keys-dead.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Dead Keys and Caps Lock
 * DESCRIPTION:
 * The « Dead keys » tool (a dead key, what it types alone, its rules and its
 * chains) and the Caps Lock properties of a key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const keys = require('../lib/mutation-layout-editor-keys.cjs');

const { onKey, applyMapping, undoStep, texts, choices } = keys;

const deadKey = (page, id) => (page.doc().dead_keys || []).find((entry) => entry.id === id);
const listed = (page) => texts(page, '#le-dead-keys [data-dead]');
const rows = (page) =>
	page.$$('#le-rules tr').map((row) => [row.children[0].textContent, row.children[1].textContent]);

/** The « Dead keys » tool, with one new dead key « acute » typing « ´ » chosen. */
async function withAcute() {
	const page = await boot();
	await page.openTool('dead_keys');
	page.type('#le-dead-id', ' acute ');
	page.type('#le-dead-terminator', '´');
	page.click('#le-dead-add');
	return page;
}

function addRule(page, input, output, chain) {
	page.type('#le-rule-input', input);
	page.type('#le-rule-output', output);
	if (chain !== undefined) page.choose('#le-rule-next', chain);
	page.click('#le-rule-add');
}

// ===============================
// ======= 1/ Dead keys ==========
// ===============================

test('the tool lists each dead key with what it types alone, none chosen', async () => {
	const page = await boot();
	await page.openTool('dead_keys');
	assert.equal(listed(page)[0], 's1_circumflex ^');
	assert.equal(page.$$('#le-dead-keys [aria-current]').length, 0);
	assert.equal(page.$('#le-rules'), null);
	assert.equal(page.$('#le-dead-remove'), null);
});

test('« Add » creates a dead key with its terminator and chooses it', async () => {
	const page = await withAcute();
	assert.deepEqual(deadKey(page, 'acute'), { id: 'acute', terminator: '´', rules: [] });
	assert.equal(listed(page).at(-1), 'acute ´');
	const tab = page.get('#le-dead-keys [data-dead="acute"]');
	assert.equal(tab.getAttribute('aria-current'), 'true');
	assert.equal(tab.getAttribute('class'), 'le-tab active');
	assert.equal(page.get('#le-dead-keys [data-dead="s2_currency"]').getAttribute('class'), 'le-tab');
	assert.equal(undoStep(page), 'change dead key acute');
	assert.equal(page.text('#le-dead-remove'), 'Remove the dead key acute');
});

test('a refused dead key is not chosen', async () => {
	const page = await boot();
	await page.openTool('dead_keys');
	page.click('#le-dead-add');
	assert.equal(page.message().kind, 'error');
	assert.equal(page.$('#le-rules'), null);
});

test('choosing a dead key shows its own rules', async () => {
	const page = await boot();
	await page.openTool('dead_keys');
	page.click('#le-dead-keys [data-dead="s2_currency"]');
	assert.equal(page.$$('#le-rules tr').length, 49);
	const tab = page.get('#le-dead-keys [data-dead="s2_currency"]');
	assert.equal(tab.getAttribute('aria-current'), 'true');
});

test('a rule types its text, or chains to another dead key', async () => {
	const page = await withAcute();
	assert.deepEqual(choices(page, '#le-rule-next')[0], ['', 'No chain']);
	assert.equal(page.get('#le-rule-next').value, '');
	addRule(page, 'e', 'é');
	addRule(page, 'u', 'ignored', 's3_diaeresis');
	assert.deepEqual(deadKey(page, 'acute').rules, [
		{ input: 'e', text: 'é' },
		{ input: 'u', next: 's3_diaeresis' }
	]);
	assert.deepEqual(rows(page), [
		['e', 'é'],
		['u', '→ s3_diaeresis']
	]);
	assert.equal(undoStep(page), 'change dead key acute');
});

test('each rule has its own « Remove »', async () => {
	const page = await withAcute();
	addRule(page, 'e', 'é');
	addRule(page, 'a', 'á');
	page.click(page.$$('#le-rules button')[0]);
	assert.deepEqual(deadKey(page, 'acute').rules, [{ input: 'a', text: 'á' }]);
	assert.equal(undoStep(page), 'change dead key acute');
});

test('a key given the dead key shows its terminator, and keeps it from removal', async () => {
	const page = await withAcute();
	await page.selectKey('Tab');
	applyMapping(page, 'dead_key', { '#le-dead': 'acute' });
	assert.equal(page.get('#le-board [data-code="Tab"]').textContent.includes('´'), true);
	await page.openTool('dead_keys');
	page.click('#le-dead-remove');
	assert.equal(page.message().kind, 'error');
	assert.equal(deadKey(page, 'acute').id, 'acute');
	const tab = page.get('#le-dead-keys [data-dead="acute"]');
	assert.equal(tab.getAttribute('aria-current'), 'true');
});

test('« Remove the dead key » takes it away and chooses none', async () => {
	const page = await withAcute();
	page.click('#le-dead-remove');
	assert.equal(deadKey(page, 'acute'), undefined);
	assert.equal(page.$('#le-rules'), null);
	assert.equal(page.$$('#le-dead-keys [aria-current]').length, 0);
	assert.equal(undoStep(page), 'change dead key acute');
});

test('the last dead key removed leaves a layout with none', async () => {
	const page = await boot();
	await page.startFrom('blank');
	await page.openTool('dead_keys');
	page.type('#le-dead-id', 'acute');
	page.click('#le-dead-add');
	assert.deepEqual(listed(page), ['acute ∅']);
	page.click('#le-dead-remove');
	assert.equal(page.message(), null);
	assert.equal(page.doc().dead_keys, undefined);
	assert.deepEqual(listed(page), []);
	assert.equal(page.$('#le-dead-remove'), null);
});

test('a dead key refused in a layout that has none is neither added nor chosen', async () => {
	const page = await boot();
	await page.startFrom('blank');
	await page.openTool('dead_keys');
	page.type('#le-dead-id', 'Not an id');
	page.click('#le-dead-add');
	assert.equal(page.message().kind, 'error');
	assert.equal(page.doc().dead_keys, undefined);
	assert.equal(page.$('#le-dead-remove'), null);
});

test('a layout without dead keys says to create one first', async () => {
	const page = await boot();
	await page.startFrom('blank');
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'dead_key');
	assert.equal(page.text('.le-mapping-fields'), 'Create a dead key first, in the Dead keys panel.');
	await page.openTool('dead_keys');
	assert.deepEqual(listed(page), []);
});

// ===============================
// ======= 2/ Caps Lock ==========
// ===============================

const properties = (page, code) => (page.doc().keys || {})[code];

/** A key's « Caps Lock » group, unfolded. */
async function capsOf(code) {
	const page = await onKey(code);
	page.click('#le-group-key summary');
	return page;
}

test('a key with no property opens on « Not affected » and empty fields', async () => {
	const page = await capsOf('KeyA');
	assert.deepEqual(choices(page, '#le-caps'), [
		['unaffected', 'Not affected'],
		['shift', 'Acts as Shift'],
		['separate', 'Its own layers']
	]);
	assert.equal(page.get('#le-caps').value, 'unaffected');
	assert.equal(page.get('#le-key-name').value, '');
	assert.equal(page.get('#le-virtual-key').value, '');
	assert.equal(page.get('#le-virtual-key').getAttribute('min'), '0');
	assert.equal(page.get('#le-virtual-key').getAttribute('max'), '255');
	assert.equal(page.get('#le-caps-altgr').checked, false);
});

test('« Apply » writes the Caps Lock mode, name and virtual key', async () => {
	const page = await capsOf('KeyA');
	page.choose('#le-caps', 'shift');
	page.type('#le-key-name', 'AE');
	page.check('#le-caps-altgr', true);
	page.type('#le-virtual-key', '65');
	page.click('#le-key-apply');
	assert.deepEqual(properties(page, 'KeyA'), {
		caps_lock: 'shift',
		name: 'AE',
		caps_altgr: true,
		virtual_key: 65
	});
	assert.equal(undoStep(page), 'change the properties of key a');
	await page.selectKey('KeyB');
	await page.selectKey('KeyA');
	assert.equal(page.get('#le-caps').value, 'shift');
	assert.equal(page.get('#le-key-name').value, 'AE');
	assert.equal(page.get('#le-virtual-key').value, '65');
	assert.equal(page.get('#le-caps-altgr').checked, true);
});

test('separate layers are kept only in that mode, and clearing removes all', async () => {
	const page = await capsOf('KeyA');
	page.choose('#le-caps', 'separate');
	page.choose('#le-caps-layer', 'caps_lock');
	page.choose('#le-caps-shift-layer', 'shift_caps_lock');
	page.click('#le-key-apply');
	assert.deepEqual(properties(page, 'KeyA'), {
		caps_lock: 'separate',
		caps_layer: 'caps_lock',
		caps_shift_layer: 'shift_caps_lock'
	});
	assert.equal(page.get('#le-caps-layer').value, 'caps_lock');
	assert.equal(page.get('#le-caps-shift-layer').value, 'shift_caps_lock');
	page.choose('#le-caps', 'shift');
	page.click('#le-key-apply');
	assert.deepEqual(properties(page, 'KeyA'), { caps_lock: 'shift' });
	page.choose('#le-caps', 'unaffected');
	page.click('#le-key-apply');
	assert.equal(properties(page, 'KeyA'), undefined);
});

test('a virtual key out of range is refused with its range, and nothing changes', async () => {
	const page = await capsOf('KeyA');
	page.type('#le-key-name', 'AE');
	page.type('#le-virtual-key', '256');
	page.click('#le-key-apply');
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /255/);
	assert.equal(properties(page, 'KeyA'), undefined);
});

test('the key’s group stays open once unfolded, and folded once closed', async () => {
	const page = await capsOf('KeyA');
	await page.settle();
	await page.selectKey('KeyB');
	assert.equal(page.get('#le-group-key').hasAttribute('open'), true);
	assert.equal(page.get('#le-group-remap').hasAttribute('open'), false);
	page.click('#le-group-key summary');
	await page.settle();
	await page.selectKey('KeyA');
	assert.equal(page.get('#le-group-key').hasAttribute('open'), false);
});
