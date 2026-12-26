// tools/test/ui-pages/dialogs/layout-editor-window-tabs.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Window — Editor Mount And Tabs
 * DESCRIPTION:
 * Runs the window's real script and pins how the editor is mounted from what
 * the host offers, and how the Studio's tabs, their keys and the hand-offs
 * between the editor, the Comparer and the Optimiser behave.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');

const { loadPage, plain } = require('../support/mutation-layout-editor-window-page.cjs');

/** A loaded page whose « ready » message is already delivered. */
function ready(options) {
	const page = loadPage(options);
	page.flush();
	return page;
}

/** A page with a mounted editor; returns the page and the mount's options. */
function mounted(data, source = {}) {
	const page = ready();
	if (data) page.window.initData(data);
	page.window.sourceData(source);
	return { page, options: page.record.mounts[0].options };
}

/** What the tab bar and the three panels show. */
function shown(page) {
	const tab = (id) => {
		const button = page.elements['studio-tab-' + id];
		return [button.attributes['aria-selected'], button.tabIndex];
	};
	return {
		edit: tab('edit'),
		compare: tab('compare'),
		editorHidden: page.elements['layout-editor'].hidden,
		comparerHidden: page.elements['studio-comparer'].hidden,
		optimizerHidden: page.elements['studio-optimizer'].hidden
	};
}

const chosen = ['true', 0];
const other = ['false', -1];
const EDIT = {
	edit: chosen,
	compare: other,
	editorHidden: false,
	comparerHidden: true,
	optimizerHidden: true
};
const COMPARE = {
	edit: other,
	compare: chosen,
	editorHidden: true,
	comparerHidden: false,
	optimizerHidden: true
};
const OPTIMIZE = {
	edit: other,
	compare: chosen,
	editorHidden: true,
	comparerHidden: true,
	optimizerHidden: false
};

/** The names of the recorded collaborator calls. */
const names = (page) => page.record.calls.map((call) => call[0]);

// ===================================
// ===================================
// ======= 1/ Editor Mount ===========
// ===================================
// ===================================

test('a bare host mounts the editor on a copy of Ergopti with no extras', () => {
	const page = ready();
	page.window.sourceData(null);
	const { target, options } = page.record.mounts[0];
	assert.equal(target, page.elements['layout-editor']);
	assert.equal(options.saveFile, page.window.hostSave);
	assert.equal(options.install, page.window.hostInstall);
	assert.equal(options.loadSources, page.window.hostSources);
	for (const name of [
		'emulate',
		'pickFile',
		'savedSources',
		'openSaved',
		'applyNav',
		'saveBinary',
		'exportAssets',
		'setupStub',
		'workspace',
		'startNav',
		'platform',
		'initial'
	])
		assert.equal(options[name], null, name);
	assert.equal(options.savedStatus, 'status.saved_in_app');
	assert.equal(options.startFrom, 'ergopti');
});

test('each capability the host states reaches the editor', () => {
	const { page, options } = mounted({
		source_pick: true,
		source_saved: true,
		nav_apply: true,
		emulate: true,
		source_export: true,
		setup_stub: true,
		studio_workspace: true,
		state: { platform: 'mac' }
	});
	assert.equal(options.pickFile, page.window.hostPick);
	assert.equal(options.savedSources, page.window.hostSavedSources);
	assert.equal(options.openSaved, page.window.hostOpenSaved);
	assert.equal(options.applyNav, page.window.hostApplyNav);
	assert.equal(options.emulate, page.window.hostEmulate);
	assert.equal(options.saveBinary, page.window.hostSaveBinary);
	assert.equal(options.exportAssets, page.window.hostExportAssets);
	assert.equal(options.setupStub, page.window.hostSetupStub);
	assert.deepEqual(Object.keys(options.workspace), ['load', 'save']);
	assert.equal(options.platform, 'mac');
});

test('a capability is offered only when the host says true', () => {
	const { options } = mounted({
		source_pick: 'yes',
		source_saved: 1,
		nav_apply: 1,
		emulate: 'yes',
		source_export: 'yes',
		setup_stub: true,
		studio_workspace: 'yes',
		lua_export: 'yes'
	});
	for (const name of [
		'emulate',
		'pickFile',
		'savedSources',
		'openSaved',
		'applyNav',
		'saveBinary',
		'exportAssets',
		'setupStub',
		'workspace'
	])
		assert.equal(options[name], null, name);
});

test('lua_export must be true for the host Lua to be used', () => {
	const { page, options } = mounted({ source_export: true, lua_export: 'yes' });
	options.exportAssets();
	assert.equal(names(page).includes('runner.assets'), true);
});

test('the installer needs both the downloads and the stub', () => {
	assert.equal(mounted({ source_export: true }).options.setupStub, null);
	assert.equal(mounted({ setup_stub: true }).options.setupStub, null);
});

test('the last platform the host stated is the editor platform', () => {
	const page = ready();
	page.window.updateState({ platform: 'linux' });
	for (const state of [null, undefined, 'windows', 0]) page.window.updateState(state);
	page.window.sourceData({});
	assert.equal(page.record.mounts[0].options.platform, 'linux');
});

test('a saved source opens as it is, even empty', () => {
	for (const text of ['body', '']) {
		const { options } = mounted(null, { text });
		assert.equal(options.initial, text);
		assert.equal(options.startFrom, null);
	}
	const { options } = mounted(null, { text: 5 });
	assert.equal(options.initial, null);
	assert.equal(options.startFrom, 'ergopti');
});

test('a later source opens in the mounted editor', () => {
	const { page } = mounted(null, { text: 'first' });
	page.window.sourceData({ text: 'second', filename: 'two.toml' });
	page.window.sourceData({ text: '', filename: 'empty.toml' });
	for (const data of [null, {}, { text: 5 }]) page.window.sourceData(data);
	assert.equal(page.record.mounts.length, 1);
	assert.deepEqual(page.calls('editor.open'), [
		['two.toml', 'second'],
		['empty.toml', '']
	]);
});

test('editor strings sent with the source join the seeded ones', () => {
	const seeded = { a: '1', b: '2' };
	const page = ready({ seeded });
	for (const data of [null, {}, { strings: null }, { strings: 'xy' }]) {
		page.window.sourceData(data);
		assert.equal(page.window._i18n_strings, seeded);
	}
	page.window.sourceData({ strings: { b: '3' } });
	assert.deepEqual(plain(page.window._i18n_strings), { a: '1', b: '3' });
	assert.deepEqual(seeded, { a: '1', b: '2' });

	const bare = ready();
	bare.window.sourceData({ strings: null });
	assert.equal(bare.window._i18n_strings, undefined);
	bare.window.sourceData({ strings: { c: '4' } });
	assert.deepEqual(plain(bare.window._i18n_strings), { c: '4' });
});

test('closing the editor saves its tabs before asking the host', () => {
	const { page, options } = mounted();
	options.onClose();
	// Nothing was queued yet when the autosave was flushed.
	assert.deepEqual(page.calls('editor.flushAutosave'), [[0]]);
	assert.deepEqual(page.flush(), [{ action: 'close' }]);
});

// ===================================
// ===================================
// ======= 2/ Navigation =============
// ===================================
// ===================================

test('a layer asked before the mount is shown by it', () => {
	const page = ready();
	const nav = { text: 't', hold: null };
	page.window.studioNav(nav);
	for (const junk of [null, undefined, '', 'x', 3]) page.window.studioNav(junk);
	page.window.sourceData({});
	assert.equal(page.record.mounts[0].options.startNav, nav);
});

test('a layer asked later comes back to the editor and shows it', () => {
	const { page } = mounted();
	page.window.studioTab('compare');
	for (const junk of [null, 'x', 3]) page.window.studioNav(junk);
	assert.deepEqual(shown(page), COMPARE);
	assert.deepEqual(page.calls('editor.showNav'), []);
	page.window.studioNav({ text: 't', hold: 'KeyA' });
	assert.deepEqual(shown(page), EDIT);
	assert.deepEqual(page.calls('editor.showNav'), [[{ text: 't', hold: 'KeyA' }]]);
});

// ===================================
// ===================================
// ======= 3/ Tabs ===================
// ===================================
// ===================================

test('the host shows each tab by name and ignores any other', () => {
	const page = ready();
	for (const tab of ['other', '', undefined]) page.window.studioTab(tab);
	assert.equal(page.elements['studio-comparer'].hidden, undefined);
	page.window.studioTab('compare');
	assert.deepEqual(shown(page), COMPARE);
	page.window.studioTab('optimize');
	assert.deepEqual(shown(page), OPTIMIZE);
	page.window.studioTab('edit');
	assert.deepEqual(shown(page), EDIT);
});

test('the editor tab mounts neither analyser page', () => {
	const { page } = mounted();
	page.window.studioTab('edit');
	assert.deepEqual(page.record.calls, []);
	assert.deepEqual(page.record.windowEvents, []);
});

test('the Comparer mounts once, then lays out again', () => {
	const page = ready();
	page.window.studioTab('compare');
	assert.deepEqual(names(page), ['comparer.mount']);
	const [, target, options] = page.record.calls[0];
	assert.equal(target, page.elements['studio-comparer']);
	assert.equal(options.host, page.window.LAYOUT_ANALYSIS_HOST);
	assert.equal(typeof options.host.openOptimizer, 'function');
	assert.deepEqual(page.record.windowEvents, []);
	page.window.studioTab('compare');
	assert.deepEqual(names(page), ['comparer.mount']);
	assert.deepEqual(page.record.windowEvents, ['resize']);
});

test('the Comparer takes the editor keyboard format', () => {
	const { page } = mounted();
	page.window.studioTab('compare');
	page.window.studioTab('compare');
	assert.deepEqual(names(page), ['comparer.mount', 'comparer.setFormat', 'comparer.setFormat']);
	assert.deepEqual(page.calls('comparer.setFormat'), [['iso-format'], ['iso-format']]);
});

test('the Optimiser mounts once on the shared keyboard format', () => {
	const { page } = mounted();
	page.window.studioTab('optimize');
	assert.deepEqual(names(page), ['files.saveFormat', 'optimizer.mount']);
	assert.deepEqual(page.calls('files.saveFormat'), [['iso-format']]);
	assert.equal(page.record.calls[1][1], page.elements['studio-optimizer']);
	page.window.studioTab('optimize');
	assert.deepEqual(names(page), ['files.saveFormat', 'optimizer.mount', 'files.saveFormat']);
	assert.deepEqual(page.record.windowEvents, []);
});

test('the Optimiser opens before the editor is mounted', () => {
	const page = ready();
	page.window.studioTab('optimize');
	assert.deepEqual(names(page), ['optimizer.mount']);
});

/** Opens the Optimiser and returns the host object it was mounted with. */
function optimizerHost(page) {
	page.window.studioTab('optimize');
	return page.record.calls.find((call) => call[0] === 'optimizer.mount')[2].host;
}

test('the Optimiser learns of emulation when it draws', () => {
	const page = ready();
	const host = optimizerHost(page);
	assert.equal(host.emulates(), false);
	page.window.initData({ emulate: true });
	assert.equal(host.emulates(), true);
});

test('the Optimiser hands layouts to the editor, with the intent', () => {
	const { page } = mounted();
	const host = optimizerHost(page);
	for (const open of [host.openEditor, host.exportLayout]) {
		page.window.studioTab('optimize');
		page.record.calls.length = 0;
		open({ id: 'l' }, { action: 'install' });
		assert.deepEqual(shown(page), EDIT);
		assert.deepEqual(page.calls('editor.openLayout'), [[{ id: 'l' }, { action: 'install' }]]);
	}
});

test('a ranking row opens in the editor', () => {
	const { page } = mounted();
	page.window.studioTab('compare');
	page.window.LAYOUT_ANALYSIS_HOST.openEditor({ id: 'r' });
	assert.deepEqual(shown(page), EDIT);
	assert.deepEqual(page.calls('editor.openLayout'), [[{ id: 'r' }, undefined]]);
});

test('a layout cannot open before the editor is mounted', () => {
	const page = ready();
	page.window.studioTab('compare');
	assert.throws(() => page.window.LAYOUT_ANALYSIS_HOST.openEditor({ id: 'r' }), {
		message: 'layout_editor_window: the editor is not mounted'
	});
	assert.deepEqual(shown(page), EDIT);
});

test('the Optimiser shares its text and score settings with the Comparer', () => {
	const page = ready();
	const host = optimizerHost(page);
	host.openComparer({ id: 'a' });
	assert.deepEqual(shown(page), COMPARE);
	assert.deepEqual(page.calls('comparer.compare'), [[[{ id: 'a' }]]]);
	page.window.studioTab('optimize');
	host.openAnalyser({ view: 'v' });
	assert.deepEqual(shown(page), COMPARE);
	assert.deepEqual(page.calls('comparer.useShared'), [[{ view: 'v' }]]);
	page.window.studioTab('optimize');
	host.openScoreSettings();
	assert.deepEqual(shown(page), COMPARE);
	assert.deepEqual(page.calls('comparer.openSheet'), [['score']]);
});

test('the editor compares and optimizes its own layout', () => {
	const { page, options } = mounted();
	options.compare({ id: 'editor_1' });
	assert.deepEqual(shown(page), COMPARE);
	assert.deepEqual(page.calls('comparer.compare'), [[[{ id: 'editor_1' }]]]);
	options.optimize({ id: 'editor_2' });
	assert.deepEqual(shown(page), OPTIMIZE);
	assert.deepEqual(page.calls('optimizer.setStart'), [['editor_2']]);
});

test('the Comparer opens the Optimiser tab on its own text', () => {
	const page = ready();
	page.window.studioTab('compare');
	page.window.LAYOUT_ANALYSIS_HOST.openOptimizer({ corpus: 'c' });
	assert.deepEqual(shown(page), OPTIMIZE);
	assert.deepEqual(page.calls('optimizer.useShared'), [[{ corpus: 'c' }]]);
});

test('clicking the tabs comes back to the analyser page last shown', () => {
	const page = ready();
	const click = (id) => page.elements['studio-tab-' + id].dispatch('click');
	click('compare');
	assert.deepEqual(shown(page), COMPARE);
	click('edit');
	assert.deepEqual(shown(page), EDIT);
	page.window.studioTab('optimize');
	click('edit');
	assert.deepEqual(shown(page), EDIT);
	click('compare');
	assert.deepEqual(shown(page), OPTIMIZE);
	page.window.studioTab('compare');
	click('edit');
	click('compare');
	assert.deepEqual(shown(page), COMPARE);
});

/** Presses a key on one tab and reports what it did. */
function press(page, id, key) {
	let prevented = 0;
	page.elements['studio-tab-' + id].dispatch('keydown', {
		key,
		preventDefault: () => (prevented += 1)
	});
	return prevented;
}

test('arrows, Home and End move between the tabs and focus the new one', () => {
	for (const [from, key, to] of [
		['edit', 'ArrowRight', 'compare'],
		['compare', 'ArrowRight', 'edit'],
		['edit', 'ArrowLeft', 'compare'],
		['compare', 'ArrowLeft', 'edit'],
		['edit', 'Home', 'edit'],
		['compare', 'Home', 'edit'],
		['edit', 'End', 'compare'],
		['compare', 'End', 'compare']
	]) {
		const page = ready();
		page.window.studioTab(from);
		assert.equal(press(page, from, key), 1, from + ' ' + key);
		assert.deepEqual(shown(page), to === 'edit' ? EDIT : COMPARE, from + ' ' + key);
		assert.equal(page.elements['studio-tab-' + to].focused, 1, from + ' ' + key);
		const left = to === 'edit' ? 'compare' : 'edit';
		assert.equal(page.elements['studio-tab-' + left].focused, 0);
	}
});

test('any other key is left to the browser', () => {
	const page = ready();
	for (const key of ['Tab', 'Enter', 'a', 'ArrowDown', '']) {
		assert.equal(press(page, 'edit', key), 0);
		assert.equal(press(page, 'compare', key), 0);
	}
	assert.equal(page.elements['studio-comparer'].hidden, undefined);
	assert.equal(page.elements['studio-tab-edit'].focused, 0);
});
