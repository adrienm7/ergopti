// tools/test/ui-pages/dialogs/layout-editor-window-panels.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Window Export Adapter And Panel Host
 * DESCRIPTION:
 * The export adapter the window builds or takes from its host, and the host
 * object it gives its panels.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const test = require('node:test');

const {
	exchange,
	outcome,
	ready,
	rejected,
	resolved
} = require('../support/mutation-layout-editor-window-page.cjs');

// ===================================
// ===================================
// ======= 4/ Export Adapter =========
// ===================================
// ===================================

test('without a host Lua the page builds its own adapter, once', () => {
	const page = ready();
	const first = page.window.hostExportAssets();
	assert.equal(page.window.hostExportAssets(), first);
	const built = page.record.calls.filter((call) => call[0] === 'runner.assets');
	assert.equal(built.length, 1);
	assert.equal(built[0][1], vm.runInContext('window', page.context));
	assert.equal(built[0][2], page.window.LayoutExportAssetData);
	assert.equal(built[0][3], page.window.LayoutKlcGenerator);
});

test('a host Lua runs each export step', async () => {
	const page = ready();
	page.window.initData({ lua_export: true, source_export: true });
	page.window.sourceData({});
	const exportAssets = page.record.mounts[0].options.exportAssets;
	const assets = exportAssets();
	assert.equal(exportAssets(), assets);
	assert.equal(assets.keysyms, page.window.LayoutExportAssetData.keysyms);
	assert.equal(assets.template, 'tpl');
	assert.equal(assets.types, 'typ');
	assert.equal(assets.generator, page.window.LayoutKlcGenerator);
	assert.deepEqual(Object.keys(assets), ['lua', 'keysyms', 'template', 'types', 'generator']);
	const round = await exchange(page, () => assets.lua.call('xkb', { a: 1 }), 'luaExportResult', {
		ok: true,
		output: '{"out":[2]}'
	});
	assert.deepEqual(round.sent, {
		action: 'lua_export',
		request: 1,
		step: 'xkb',
		input: '{"a":1}'
	});
	assert.deepEqual(round.result, resolved({ out: [2] }));
	assert.equal(page.record.calls.filter((call) => call[0] === 'runner.assets').length, 0);
});

test('the sources the editor saved are listed and opened by the host', async () => {
	const page = ready();
	page.window.initData({ source_saved: true });
	page.window.sourceData({});
	const { savedSources, openSaved } = page.record.mounts[0].options;
	const sources = [{ file: 'a.toml', name: 'A' }];
	let round = await exchange(page, () => savedSources(), 'sourceSaved', { ok: true, sources });
	assert.deepEqual(round.sent, { action: 'source_saved', request: 1 });
	assert.deepEqual(round.result, resolved(sources));
	// An empty Lua list crosses as an object or not at all.
	round = await exchange(page, () => savedSources(), 'sourceSaved', { ok: true });
	assert.deepEqual(round.result, resolved([]));
	round = await exchange(page, () => openSaved('a.toml'), 'sourceSaved', {
		ok: false,
		code: 'saved_layout_unreadable',
		detail: 'gone'
	});
	assert.deepEqual(round.sent, { action: 'source_saved', request: 3, filename: 'a.toml' });
	assert.deepEqual(round.result, rejected('saved_layout_unreadable', 'gone'));
});

test('the Windows installer is read from the host as bytes', async () => {
	const page = ready();
	page.window.initData({ source_export: true, setup_stub: true });
	page.window.sourceData({});
	const setupStub = page.record.mounts[0].options.setupStub;
	let round = await exchange(page, () => setupStub(), 'kbdSetupStub', {
		ok: true,
		data: Buffer.from([0, 200, 255]).toString('base64')
	});
	assert.deepEqual(round.sent, { action: 'kbd_setup_stub', request: 1 });
	assert.deepEqual(round.result, resolved(Uint8Array.from([0, 200, 255])));
	round = await exchange(page, () => setupStub(), 'kbdSetupStub', { ok: true });
	assert.deepEqual(round.result, rejected('kbd_setup_stub_unavailable', 'kbd_setup_stub'));
});

// ===================================
// ===================================
// ======= 5/ Panel Host =============
// ===================================
// ===================================

test('the panels keep the host object already there', () => {
	const existing = { kept: true };
	const page = ready({ analysisHost: existing });
	assert.equal(page.window.LAYOUT_ANALYSIS_HOST, existing);
	assert.equal(existing.kept, true);
	assert.equal(typeof existing.openLink, 'function');
});

test('a panel link opens through the host', () => {
	const page = ready();
	page.window.LAYOUT_ANALYSIS_HOST.openLink({ toString: () => 'https://x.test/' });
	assert.deepEqual(page.flush(), [{ action: 'open_link', url: 'https://x.test/' }]);
});

test('panel files go to the Downloads folder when the host writes there', async () => {
	const page = ready();
	const host = page.window.LAYOUT_ANALYSIS_HOST;
	for (const source_export of [undefined, 'yes']) {
		if (source_export) page.window.initData({ source_export });
		assert.deepEqual(
			await outcome(host.saveFile('s.json', 'x')),
			rejected('host_save_failed', 's.json')
		);
		assert.deepEqual(
			await outcome(host.saveBinary('i.png', new Uint8Array(1))),
			rejected('host_save_failed', 'i.png')
		);
	}
	assert.deepEqual(page.flush(), []);
	page.window.initData({ source_export: true });
	for (const [start, data] of [
		[() => host.saveFile('s.json', 'é'), 'w6k='],
		[() => host.saveBinary('s.json', Uint8Array.from([1, 2])), 'AQI=']
	]) {
		const promise = start();
		assert.deepEqual(page.flush(), [{ action: 'source_export', filename: 's.json', data }]);
		page.window.exportResult({ ok: true, path: 'p' });
		assert.deepEqual(await outcome(promise), resolved('p'));
	}
});
