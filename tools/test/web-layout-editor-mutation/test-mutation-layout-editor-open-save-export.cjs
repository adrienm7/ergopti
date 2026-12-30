// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-open-save-export.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Save and Export
 * DESCRIPTION:
 * « Save » writes what was edited and clears the unsaved mark; each download of
 * the « Export » tool carries the current layout, and a failed one says why.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { typeOnKey, exported } = require('../lib/mutation-layout-editor-open-save.cjs');

const NAME = 'My layout (based on Ergopti)';
const WINDOWS =
	'\n[exports.windows]\nlocale = "fr-FR"\nlayout_id = "0000040c"\ndll_name = "ergotest"\n';

const calls = (page, name) => page.hostCalls.filter((call) => call.name === name);
const formats = (page) => page.get('#le-export-format').options.map((option) => option.value);

/** The unsaved marker in the toolbar, the tab and its tooltip. */
function marks(page) {
	const state = page.get('#le-doc-state');
	return {
		toolbar: state.textContent,
		title: state.getAttribute('title'),
		dirty: state.classList.contains('dirty'),
		tab: page.tabs()[0].name,
		tabTitle: page.get('.le-layout-tab').getAttribute('title')
	};
}

const CLEAN = {
	toolbar: NAME,
	title: 'No unsaved changes',
	dirty: false,
	tab: NAME,
	tabTitle: 'No unsaved changes (double-click or F2 to rename)'
};
const DIRTY = {
	toolbar: `${NAME} •`,
	title: 'Unsaved changes',
	dirty: true,
	tab: `${NAME} •`,
	tabTitle: 'Unsaved changes (double-click or F2 to rename)'
};

/** Chooses a download and presses the button, without waiting for a file. */
async function download(page, format) {
	await page.openTool('export');
	page.choose('#le-export-format', format);
	page.click('#le-export-download');
	await page.settle();
}

// ============================
// ======= 1/ Save ============
// ============================

test('Save writes the edited source and clears the unsaved mark', async () => {
	const page = await boot();
	assert.deepEqual(marks(page), CLEAN);
	await typeOnKey(page, 'KeyA', 'é');
	assert.deepEqual(marks(page), DIRTY);
	page.click('#le-save');
	await page.settle();
	assert.deepEqual(marks(page), CLEAN);
	const [filename, text, mime, compiled] = calls(page, 'saveFile')[0].args;
	assert.deepEqual(
		[filename, mime, compiled],
		['ergopti_custom.toml', 'application/toml', undefined]
	);
	assert.equal(text, page.source());
	assert.match(text, /é/);
	assert.equal(page.downloads[0].blob.type, 'application/toml;charset=utf-8');
});

test('a host names the message a save shows', async () => {
	const page = await boot({ host: { savedStatus: 'status.saved_in_app' } });
	page.click('#le-save');
	await page.settle();
	assert.match(page.message().text, /^ergopti_custom\.toml saved in the .* layouts folder\.$/);
});

test('a save the host refuses is said and the layout stays unsaved', async () => {
	const page = await boot({
		host: { saveFile: () => Promise.reject({ code: 'file_unreadable', path: 'disk' }) }
	});
	await typeOnKey(page, 'KeyA', 'é');
	page.click('#le-save');
	await page.settle();
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(disk\)$/);
	assert.deepEqual(marks(page), DIRTY);
});

test('a host that emulates receives what types the saved source', async () => {
	const page = await boot({ host: { emulate: async () => ({}), platform: 'linux' } });
	page.click('#le-save');
	await page.settle();
	const compiled = calls(page, 'saveFile')[0].args[3];
	assert.deepEqual(Object.keys(compiled), ['keylayout', 'emulation']);
	assert.match(compiled.keylayout, /^<\?xml/);
	assert.equal(typeof compiled.emulation, 'string');
});

test('an emulating host is told when its driver cannot take the source', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const page = await boot({ host: { emulate: async () => ({}), platform: 'linux' } });
	await page.openFile('k.keylayout', file.bytes);
	page.click('#le-save');
	await page.settle();
	assert.deepEqual(plain(calls(page, 'saveFile')[0].args[3]), { refused: true });
});

// ================================
// ======= 2/ Unsaved work ========
// ================================

test('starting from another layout asks first when the shown one is unsaved', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	const source = page.source();
	await page.startFrom('blank');
	assert.equal(page.question(), 'Discard the unsaved changes?');
	assert.equal(page.active.id, 'le-confirm-no');
	page.answer(false);
	assert.equal(page.question(), null);
	assert.equal(page.source(), source);
	assert.ok(page.$('#le-start'));
	page.click('[data-start="blank"]');
	page.answer(true);
	assert.equal(page.doc().layout.id, 'my_layout');
	assert.equal(page.$('#le-start'), null);
});

test('Escape in the question keeps the layout, another key does not answer', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	await page.startFrom('blank');
	assert.equal(page.press('#le-confirm', 'Enter').defaultPrevented, false);
	assert.equal(page.question(), 'Discard the unsaved changes?');
	assert.equal(page.press('#le-confirm', 'Escape').defaultPrevented, true);
	assert.equal(page.question(), null);
	assert.equal(page.doc().layout.id, 'ergopti_custom');
});

test('the question gives the focus back to the button that asked', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	await page.startFrom('blank');
	page.answer(false);
	assert.equal(page.active.getAttribute('data-start'), 'blank');
});

test('a saved layout is replaced without any question, and Undo brings it back', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	page.click('#le-save');
	await page.settle();
	await page.startFrom('blank');
	assert.equal(page.question(), null);
	assert.equal(page.doc().layout.id, 'my_layout');
	page.click('#le-undo');
	assert.equal(page.doc().layout.id, 'ergopti_custom');
});

// ================================
// ======= 3/ Downloads ===========
// ================================

test('every download carries the edited layout under its file name and type', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'ŵ');
	const cases = [
		['toml', 'ergopti_custom.toml', 'application/toml;charset=utf-8'],
		['macos_bundle', 'ergopti_custom.bundle.zip', 'application/zip'],
		['macos_iso', 'ergopti_custom.keylayout', 'application/xml;charset=utf-8'],
		['macos_ansi', 'ergopti_custom_ansi.keylayout', 'application/xml;charset=utf-8'],
		['xkb', 'ergopti_custom_xkb.zip', 'application/zip'],
		['kla', 'ergopti_custom.kla.json', 'application/json'],
		['kalamine', 'ergopti_custom.kalamine.toml', 'application/toml'],
		['dof', 'ergopti_custom.dof', 'application/json'],
		['genkey', 'ergopti_custom.genkey.txt', 'text/plain'],
		['cmini', 'ergopti_custom.cmini.json', 'application/json']
	];
	for (const [format, name, mime] of cases) {
		const file = await exported(page, format);
		assert.equal(file.name, name, format);
		assert.equal(page.downloads.at(-1).blob.type, mime, format);
		if (!/zip/.test(mime))
			if (!/zip/.test(mime)) assert.match(file.bytes.toString(), /ŵ|\b373\b|0175/i, format);
			else assert.equal(file.bytes.subarray(0, 2).toString(), 'PK', format);
	}
	assert.deepEqual(formats(page), [
		...cases.map(([id]) => id).slice(0, 5),
		'klc',
		'dll',
		...cases.map(([id]) => id).slice(5)
	]);
});

test('the Windows downloads are built from the source’s Windows settings', async () => {
	const page = await boot();
	await page.openFile('w.toml', page.source() + WINDOWS);
	const klc = await exported(page, 'klc');
	assert.equal(klc.name, 'ergotest.klc');
	assert.equal(page.message().text, 'ergotest.klc saved.');
	assert.equal(page.downloads.at(-1).blob.type, 'application/octet-stream');
	const dll = await exported(page, 'dll');
	assert.equal(dll.name, 'ergotest-windows.zip');
	assert.equal(page.message().text, 'ergotest-windows.zip saved.');
});

test('a download that cannot be built says why', async () => {
	const page = await boot();
	for (const format of ['klc', 'dll']) {
		await download(page, format);
		await page.until(() => page.message() && page.message().kind === 'error');
		assert.match(page.message().text, /exports\.windows/, format);
		assert.equal(page.downloads.length, 0, format);
	}
});

test('a format that carries less counts and names what is left out', async () => {
	const page = await boot();
	await exported(page, 'kalamine');
	assert.match(
		page.message().text,
		/^ergopti_custom\.kalamine\.toml saved; \d+\sitem\(s\) cannot go in this format: [^,]+/
	);
});

test('the chosen format is remembered by this browser', async () => {
	const page = await boot();
	await page.openTool('export');
	assert.equal(page.get('#le-export-format').value, 'toml');
	page.choose('#le-export-format', 'dof');
	const reloaded = await boot({ storage: page.env.storage, database: page.env.database });
	await reloaded.openTool('export');
	assert.equal(reloaded.get('#le-export-format').value, 'dof');
});

test('a host without binary files offers no archive and saves text with saveFile', async () => {
	const page = await boot({ host: { saveBinary: undefined } });
	await page.openTool('export');
	assert.deepEqual(formats(page), [
		'toml',
		'macos_iso',
		'macos_ansi',
		'kla',
		'kalamine',
		'dof',
		'genkey',
		'cmini'
	]);
	await download(page, 'dof');
	const [filename, , mime] = calls(page, 'saveFile').at(-1).args;
	assert.deepEqual([filename, mime], ['ergopti_custom.dof', 'application/json']);
	await download(page, 'macos_iso');
	assert.equal(page.message().text, 'ergopti_custom.keylayout saved.');
});

test('a host without the converters or the installer offers neither', async () => {
	const noAssets = await boot({ host: { exportAssets: undefined } });
	await noAssets.openTool('export');
	assert.equal(formats(noAssets).includes('xkb'), false);
	assert.equal(formats(noAssets).includes('klc'), false);
	assert.equal(formats(noAssets).includes('dll'), true);
	const noStub = await boot({ host: { setupStub: undefined } });
	await noStub.openTool('export');
	assert.equal(formats(noStub).includes('dll'), false);
	assert.equal(formats(noStub).includes('klc'), true);
});

test('an imported .keylayout offers only its own variant and no conversion', async () => {
	const file = await exported(await boot(), 'macos_ansi');
	const page = await boot();
	await page.openFile('k.keylayout', file.bytes);
	await page.openTool('export');
	assert.equal(page.doc().imported_keylayout.convention, 'iso');
	assert.deepEqual(
		formats(page).filter((id) => /^macos|dll|kla|dof|genkey|cmini|kalamine/.test(id)),
		['macos_iso']
	);
	const back = await exported(page, 'macos_iso');
	assert.equal(back.bytes.toString(), file.bytes.toString());
});

test('each host failure of a download is said', async () => {
	const fail = () => Promise.reject({ code: 'export_assets_unavailable', path: 'nowhere' });
	for (const [host, format] of [
		[{ saveBinary: fail }, 'macos_bundle'],
		[{ saveBinary: fail }, 'dof'],
		[{ exportAssets: fail }, 'xkb'],
		[{ setupStub: fail }, 'dll']
	]) {
		const page = await boot({ host });
		await download(page, format);
		await page.until(() => page.message() && page.message().kind === 'error');
		assert.match(page.message().text, /\(nowhere\)$/, format);
	}
});
