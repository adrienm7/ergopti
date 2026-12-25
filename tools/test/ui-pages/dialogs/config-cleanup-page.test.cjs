// tools/test/ui-pages/dialogs/config-cleanup-page.test.cjs

/**
 * ==============================================================================
 * MODULE: Configuration Cleanup Page Behaviour
 * DESCRIPTION:
 * Pins what the cleanup window shows for every host answer, which answers it
 * accepts, and every message its buttons and Escape post.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { STRINGS, loadConfigCleanup } = require('../support/mutation-config-cleanup-page.cjs');
const { picture } = require('../support/mutation-layout-manager-page.cjs');

const answer = (over = {}) => ({
	session: 's1',
	status: 'ready',
	path: '/c/config.toml',
	keys: [
		{ section: 'a.b', key: 'old', value: '1' },
		{ section: '', key: 'root', value: '"x"' }
	],
	...over
});

/** The page with the host's handles on it. */
function open(globals) {
	const page = loadConfigCleanup(globals);
	const el = (id) => page.byId.get(id);
	const take = () => page.messages.splice(0);
	return { ...page, el, take, receive: (message) => page.context.receiveConfigCleanup(message) };
}

// ===== Before the first answer =====
{
	const page = open();
	assert.deepEqual(page.take(), ['ready']);
	assert.equal(page.el('count').textContent, 'Loading');
	assert.equal(page.el('btn-clean').disabled, true);
	assert.equal(page.el('btn-refresh').disabled, true);
	assert.equal(page.el('path').textContent, '');
	assert.equal(page.el('settings').hidden, false);
	// A disabled button posts nothing even when an event reaches it.
	page.el('btn-clean').dispatch('click');
	page.el('btn-refresh').dispatch('click');
	assert.deepEqual(page.take(), []);
	page.el('btn-close').click();
	assert.deepEqual(page.take(), [{ action: 'close', session: '' }]);
	const escape = page.document.dispatch('keydown', { key: 'Escape' });
	assert.equal(escape.defaultPrevented, true);
	assert.deepEqual(page.take(), [{ action: 'close', session: '' }]);
}

// ===== What an answer draws =====
{
	const page = open();
	page.take();
	page.receive(answer());
	assert.equal(page.el('count').textContent, 'count=2');
	assert.equal(page.el('path').textContent, '/c/config.toml');
	assert.equal(page.el('settings').hidden, false);
	assert.equal(page.el('btn-clean').disabled, false);
	assert.equal(page.el('btn-refresh').disabled, false);
	assert.equal(page.el('status').textContent, '');
	const row = (key, value) => [
		'li',
		{},
		[
			['code', { class: 'setting-key' }, key],
			['code', { class: 'setting-value' }, value]
		]
	];
	const rows = [row('[a.b] old', '1'), row('root', '"x"')];
	assert.deepEqual(page.el('keys').children.map(picture), rows);
	page.receive(answer());
	assert.deepEqual(page.el('keys').children.map(picture), rows, 'a redraw replaces the rows');

	const status = page.el('status');
	const state = () => [
		status.textContent,
		status.classList.contains('removed'),
		status.classList.contains('failed'),
		status.classList.contains('cleanup-status'),
		page.el('btn-clean').disabled
	];
	page.receive(answer({ status: 'removed', removed: 3, backup: '/b', keys: [] }));
	assert.deepEqual(state(), ['removed 3 to /b', true, false, true, true]);
	assert.equal(page.el('settings').hidden, true);
	assert.equal(page.el('keys').textContent, '');
	assert.equal(page.el('count').textContent, 'count=0');
	page.receive(answer({ status: 'failed', reason_key: 'reason.locked' }));
	assert.deepEqual(state(), ['failed: file is locked', false, true, true, true]);
	page.receive(answer({ status: 'empty', keys: [] }));
	assert.deepEqual(state(), ['none in /c/config.toml', false, false, true, true]);
	page.receive(answer({ status: 'changed' }));
	assert.deepEqual(state(), ['changed', false, false, true, true]);
	page.receive(answer({ keys: [] }));
	assert.deepEqual(state(), ['', false, false, true, true], 'ready with nothing to clean');
	page.receive(answer());
	assert.equal(page.el('btn-clean').disabled, false);
}

// ===== Which answers are accepted =====
{
	const page = open();
	for (const junk of [
		null,
		undefined,
		{},
		{ keys: [] },
		{ session: 5, keys: [] },
		{ session: 's', keys: {} }
	])
		page.receive(junk);
	assert.equal(page.el('count').textContent, 'Loading');
	page.receive(answer());
	page.receive(answer({ session: 'other', keys: [] }));
	assert.equal(page.el('count').textContent, 'count=2', 'another session is ignored');
	page.receive(answer({ keys: [] }));
	assert.equal(page.el('count').textContent, 'count=0');
}

// ===== The buttons =====
{
	const page = open();
	page.take();
	for (const action of ['refresh', 'clean']) {
		page.receive(answer());
		page.el('btn-' + action).click();
		assert.deepEqual(page.take(), [{ action, session: 's1' }]);
		assert.equal(page.el('btn-clean').disabled, true, 'busy');
		assert.equal(page.el('btn-refresh').disabled, true, 'busy');
		page.el('btn-' + action).dispatch('click');
		assert.deepEqual(page.take(), []);
		page.receive(answer());
		assert.equal(page.el('btn-refresh').disabled, false);
	}
	page.el('btn-close').click();
	assert.deepEqual(page.take(), [{ action: 'close', session: 's1' }]);
	assert.equal(page.el('btn-refresh').disabled, false, 'close does not make the page busy');
}

// ===== Escape =====
{
	const page = open();
	page.receive(answer());
	page.take();
	for (const fields of [
		{ key: 'Enter' },
		{ key: 'Escape', isComposing: true },
		{ key: 'Escape', keyCode: 229 }
	])
		assert.equal(page.document.dispatch('keydown', fields).defaultPrevented, false);
	page.document.dispatch('keydown', { key: 'Escape', defaultPrevented: true });
	assert.deepEqual(page.take(), []);
	page.document.dispatch('keydown', { key: 'Escape', keyCode: 27 });
	assert.deepEqual(page.take(), [{ action: 'close', session: 's1' }]);
}

// ===== The Linux response hook =====
{
	const page = open();
	const encoded = encodeURIComponent(JSON.stringify(answer()));
	page.context.__hostBridgeResponse('another_bridge', false, encoded);
	assert.equal(page.el('count').textContent, 'Loading');
	page.context.__hostBridgeResponse('config_cleanup_bridge', false, encoded);
	assert.equal(page.el('count').textContent, 'count=2');
	const base64 = Buffer.from(JSON.stringify(answer({ keys: [] }))).toString('base64');
	page.context.__hostBridgeResponse('config_cleanup_bridge', true, base64);
	assert.equal(page.el('count').textContent, 'count=0');
}

// ===== Translations =====
{
	// Placeholders take their argument by number, two digits included.
	const page = open({
		_i18n_strings: { ...STRINGS, 'config_cleanup.count': '{1}|{01}|{10}|{a}' }
	});
	page.receive(answer());
	assert.equal(page.el('count').textContent, '2|2|undefined|{a}');
}
{
	const page = open({ _i18n_strings: undefined });
	assert.equal(page.el('count').textContent, 'common.loading');
	page.receive(answer());
	assert.equal(page.el('count').textContent, 'config_cleanup.count');
}
{
	// The labels arrive after the script: applying them draws the page again.
	const applied = [];
	const page = open({ _i18n_strings: undefined, i18n_apply: (strings) => applied.push(strings) });
	page.context._i18n_strings = STRINGS;
	page.context.i18n_apply(STRINGS);
	assert.equal(applied.length, 1);
	assert.equal(applied[0], STRINGS);
	assert.equal(page.el('count').textContent, 'Loading');
}
{
	const page = open({ _i18n_strings: undefined });
	page.context._i18n_strings = STRINGS;
	page.context.i18n_apply(STRINGS);
	assert.equal(page.el('count').textContent, 'Loading');
}

console.log('config cleanup page: all checks passed');
