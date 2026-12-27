// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-save-nav.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Saving, Navigation and Conversion
 * DESCRIPTION:
 * What « Save » hands the host and leaves marked, which navigation layer is
 * shown or imported when the host asks for it, and what a conversion of an
 * imported file leaves behind.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { blankPage, typeOnKey, exported } = require('../lib/mutation-layout-editor-open-save.cjs');
const { shared } = require('../../lib/paths.cjs');

const NAV = fs.readFileSync(shared('layouts', 'data', 'layers.recommended.toml'), 'utf8');

const saved = (page) => page.hostCalls.filter((call) => call.name === 'saveFile');
const unsaved = (page) => page.get('#le-doc-state').textContent.endsWith(' •');
const navShown = (page) => page.get('[data-layer="nav"]').getAttribute('aria-selected');

async function save(page) {
	page.click('#le-save');
	await page.settle();
}

/** A page whose layout already holds the navigation layer, on another one. */
async function withNav() {
	const page = await boot({ host: { startNav: { text: NAV, hold: 'CapsLock' } } });
	page.click('[data-layer="base"]');
	assert.equal(navShown(page), 'false');
	return page;
}

async function showNav(page, nav) {
	page.editor.showNav(nav);
	await page.settle();
}

// ============================
// ======= 1/ Saving ==========
// ============================

test('a saved source is named, typed as TOML and no longer marked unsaved', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	await save(page);
	const [call] = saved(page);
	assert.equal(call.args[0], 'ergopti_custom.toml');
	assert.equal(call.args[2], 'application/toml');
	assert.equal(call.args[3], undefined);
	assert.deepEqual(page.message(), { kind: 'ok', text: 'ergopti_custom.toml saved.' });
	assert.equal(unsaved(page), false);
});

test('saving the navigation layer file leaves the layout unsaved', async () => {
	const page = await withNav();
	await typeOnKey(page, 'KeyA', 'é');
	await page.openTool('export');
	page.choose('#le-export-format', 'nav');
	page.click('#le-export-download');
	await page.settle();
	assert.equal(saved(page)[0].args[0], 'layers.toml');
	assert.equal(unsaved(page), true);
});

test('a save the host refuses is an error', async () => {
	const page = await boot({
		host: { saveFile: () => Promise.reject({ code: 'file_unreadable', path: 'disk' }) }
	});
	await save(page);
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(disk\)$/);
});

test('a source that cannot be written says why and hands the host nothing', async () => {
	const page = await boot();
	page.run(`LayoutSourceIO.serialize = () => { throw { code: 'file_unreadable', path: 'x' }; };`);
	await save(page);
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(x\)$/);
	assert.equal(saved(page).length, 0);
});

test('a host that emulates gets the compiled layout, or that its driver refuses it', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const cases = [
		['macos', null, ['keylayout', 'emulation']],
		['macos', file.bytes, ['refused']],
		[undefined, null, ['refused']]
	];
	for (const [platform, imported, keys] of cases) {
		const page = await boot({ host: { emulate: async () => ({}), platform } });
		if (imported) await page.openFile('k.keylayout', imported);
		await save(page);
		const compiled = plain(saved(page)[0].args[3]);
		assert.deepEqual(Object.keys(compiled), keys, String(platform));
		if (compiled.refused !== undefined) assert.equal(compiled.refused, true);
		else assert.match(compiled.keylayout, /^<\?xml/);
	}
});

test('a layout the emulating driver is unavailable for is refused', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const page = await boot({ host: { emulate: async () => ({}), platform: 'linux' } });
	await page.openFile('k.keylayout', file.bytes);
	await save(page);
	assert.deepEqual(plain(saved(page)[0].args[3]), { refused: true });
});

// ====================================
// ======= 2/ The navigation layer ====
// ====================================

test('a layout with a navigation layer shows it, whatever the host holds', async () => {
	const page = await withNav();
	const before = page.source();
	await showNav(page, {});
	assert.equal(navShown(page), 'true');
	assert.equal(page.$('#le-navigation'), null);
	assert.equal(page.source(), before);
});

test('the imported navigation layer is shown, unsaved and announced', async () => {
	const page = await blankPage();
	await showNav(page, { text: NAV, hold: 'CapsLock' });
	assert.deepEqual(page.message(), {
		kind: 'ok',
		text: 'Navigation layer of layers.toml imported.'
	});
	assert.equal(navShown(page), 'true');
	assert.equal(unsaved(page), true);
});

test('without a held key, or without a file, the tool opens and says so', async () => {
	for (const nav of [undefined, { text: NAV, hold: 3 }, { hold: 'CapsLock' }]) {
		const page = await blankPage();
		await showNav(page, nav);
		assert.ok(page.$('#le-navigation'), JSON.stringify(nav && Object.keys(nav)));
		assert.equal(page.message().kind, 'error');
		assert.match(page.message().text, /^This layout has no navigation layer yet/);
		assert.equal(page.$('[data-layer="nav"]'), null);
	}
});

test('a navigation file that cannot be read is an error', async () => {
	const page = await blankPage();
	await showNav(page, { text: '{oops', hold: 'CapsLock' });
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /^The layer file cannot be read\./);
	assert.equal(page.$('[data-layer="nav"]'), null);
});

test('a name being typed when the navigation layer arrives is kept', async () => {
	const page = await blankPage();
	await page.openTool('details');
	page.type('#le-name', 'Half typed', { change: false });
	// As a browser does: a changed field that loses the focus commits its value.
	const field = page.get('#le-name');
	field.addEventListener('blur', () => page.fire(field, 'change'));
	await showNav(page, { text: NAV, hold: 'CapsLock' });
	assert.equal(page.doc().layout.name, 'Half typed');
	// The name was typed first: Undo takes back the navigation layer before it.
	page.click('#le-undo');
	assert.equal(page.doc().layout.name, 'Half typed');
	assert.equal(page.$('[data-layer="nav"]'), null);
});

// ====================================
// ======= 3/ Conversion ==============
// ====================================

/** A page showing a .keylayout kept as imported. */
async function preserved(edit = (text) => text) {
	const file = await exported(await boot(), 'macos_iso');
	const page = await boot();
	await page.openFile('k.keylayout', edit(file.bytes.toString()));
	return page;
}

function answer(page, button) {
	page.click(button);
	page.answer(true);
}

test('a converted layout shows its base layer, and undoing offers no approximation', async () => {
	const page = await preserved();
	answer(page, '#le-convert');
	assert.equal(page.get('[data-layer="base"]').getAttribute('aria-selected'), 'true');
	assert.equal(unsaved(page), true);
	page.click('#le-undo');
	assert.ok(page.$('#le-preserved'));
	assert.equal(page.$('#le-convert-approximate'), null);
});

test('an approximate conversion that fails says why and keeps the file', async () => {
	const page = await preserved((text) => text.replace('defaultIndex="0"', 'defaultIndex="1"'));
	answer(page, '#le-convert');
	assert.equal(page.message().kind, 'error');
	page.run(
		`LayoutSourceIO.approximateImport = () => { throw { code: 'file_unreadable', path: 'y' }; };`
	);
	answer(page, '#le-convert-approximate');
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(y\)$/);
	assert.ok(page.$('#le-preserved'));
});
