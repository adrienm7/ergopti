// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-host-files.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Files of the Host and Lossy Files
 * DESCRIPTION:
 * A file picked in the application's own panel or among its saved layouts, the
 * name given to a layout whose file has none, a damaged KbdEdit file and what
 * the KLA export says it cannot hold.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const {
	SAMPLES,
	utf16,
	blankPage,
	typeOnKey,
	exported
} = require('../lib/mutation-layout-editor-open-save.cjs');
const { layer } = require('../lib/mutation-layout-editor-tools.cjs');
const { abs } = require('../../lib/repo-paths.cjs');

const DAMAGED = /^This layout file is damaged or incomplete, .*\(kbe (header|length)\)\.$/;
const KBE = fs
	.readFileSync(abs('layouts.registry', 'bepo', 'kbdedit', 'French_Standard_BEPO.kbe'))
	.subarray(0, 40);

const head = (name) =>
	`format = "ergopti-layout"\nversion = 1\n[layout]\nid = "${name}"\nname = "${name}"\n` +
	'[physical]\nbase = "iso"\n';

/** A page whose host picks files itself, answering `picked`. */
async function picking(picked) {
	const page = await blankPage({ host: { pickFile: () => Promise.resolve(picked) } });
	page.pick = async () => {
		page.click('#le-open');
		await page.settle();
	};
	return page;
}

// ====================================
// ======= 1/ The host's panel ========
// ====================================

test('a text the host picked opens under its file name', async () => {
	const page = await picking({ filename: 'picked.kb', text: SAMPLES.rows });
	await page.pick();
	assert.deepEqual(page.message(), {
		kind: 'ok',
		text: 'picked.kb imported (rows of characters).'
	});
	assert.equal(page.doc().layout.name, 'picked');
});

test('the bytes the host picked are decoded as the file they are', async () => {
	const data = utf16(SAMPLES.klc).toString('base64');
	const page = await picking({ filename: 'wide.klc', data });
	await page.pick();
	assert.deepEqual(page.message(), { kind: 'ok', text: 'wide.klc imported (KLC (Windows)).' });
	assert.equal(page.doc().layout.name, 'My KLC');
});

test('a panel closed with nothing picked changes nothing and says nothing', async () => {
	for (const picked of [null, {}, { filename: 'x.kb', text: 3 }, { filename: 'x.kb', data: 3 }]) {
		const page = await picking(picked);
		const before = page.source();
		await page.pick();
		assert.equal(page.message(), null, JSON.stringify(picked));
		assert.equal(page.source(), before);
	}
});

test('a panel the host cannot open says why', async () => {
	const page = await blankPage({
		host: { pickFile: () => Promise.reject({ code: 'source_platform', path: 'panel' }) }
	});
	page.click('#le-open');
	await page.settle();
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /\(panel\)$/);
});

test('a truncated KbdEdit file is called damaged, picked or opened', async () => {
	const hosted = await picking({ filename: 'cut.kbe', data: KBE.toString('base64') });
	await hosted.pick();
	assert.equal(hosted.message().kind, 'error');
	assert.match(hosted.message().text, DAMAGED);
	const page = await blankPage();
	await page.openFile('cut.kbe', KBE);
	assert.match(page.message().text, DAMAGED);
});

// ====================================
// ======= 2/ The saved layouts =======
// ====================================

test('a saved layout replaces unsaved edits only once given up', async () => {
	const host = {
		savedSources: () => Promise.resolve([{ file: 'mine.toml', name: 'Mine' }]),
		openSaved: (file) =>
			Promise.resolve({
				filename: file,
				text: head('mine') + layer('base', [], 'KeyA = { text = "a" }')
			})
	};
	const page = await blankPage({ host });
	await typeOnKey(page, 'KeyA', 'é');
	await page.startFrom('saved:mine.toml');
	assert.equal(page.question(), 'Discard the unsaved changes?');
	assert.equal(page.doc().layout.id === 'mine', false);
	page.answer(true);
	await page.settle();
	assert.equal(page.doc().layout.id, 'mine');
	assert.deepEqual(page.message(), { kind: 'ok', text: 'mine.toml opened.' });
	assert.equal(page.$('#le-start'), null);
});

// ====================================
// ======= 3/ A file with no name =====
// ====================================

test('a layout file that names no layout is named and numbered after the file', async () => {
	const page = await blankPage();
	await page.openFile('2nd.kb', SAMPLES.rows);
	assert.deepEqual(page.doc().layout, { id: 'layout_2nd', name: '2nd' });
	await page.openFile('v1.2.kb', SAMPLES.rows);
	assert.deepEqual(page.doc().layout, { id: 'v1_2', name: 'v1.2' });
	// An XKB file with an empty group name: only the extension is taken off the file's.
	await page.openFile('2.xkb', 'xkb_symbols "x" {\n name[Group1]="";\n key <AC01> { [ q ] };\n};');
	assert.equal(page.doc().layout.name, '2');
});

test('a .keylayout whose name starts with a digit still gets a usable id', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const page = await blankPage();
	await page.openFile('2nd.keylayout', file.bytes);
	assert.equal(page.doc().layout.id, 'layout_2nd');
});

// ====================================
// ======= 4/ What KLA cannot hold ====
// ====================================

test('the KLA export names each thing it could not hold', async () => {
	const page = await blankPage();
	await page.openFile(
		'lossy.toml',
		head('lossy') +
			'[[modifiers]]\nid = "mod3"\nmode = "held"\nkeys = ["CapsLock"]\n' +
			layer(
				'base',
				[],
				'KeyA = { text = "ab" }, KeyS = { text = "𝔸" }, KeyD = { dead_key = "acute" }'
			) +
			layer('shift', ['shift'], '') +
			layer('altgr', ['alt_right'], '') +
			layer('shift_altgr', ['alt_right', 'shift'], '') +
			layer('mod3', ['mod3'], 'KeyA = { text = "x" }') +
			'[[dead_keys]]\nid = "acute"\nterminator = "´"\nrules = [{ input = "a", text = "á" }]\n'
	);
	await page.openTool('export');
	page.choose('#le-export-format', 'kla');
	page.click('#le-export-download');
	await page.until(() => page.downloads.length > 0);
	await page.settle();
	assert.equal(
		page.message().text,
		'lossy.kla.json saved; 3\u00a0item(s) cannot go in this format: ' +
			'several characters on one key (ab), dead key acute, layer Mod3 left out'
	);
	const text = String(await page.downloads[0].text());
	assert.ok(text.startsWith('{\n  "label": "lossy",\n'), 'indented by two spaces');
	assert.ok(text.endsWith('}\n'));
});
