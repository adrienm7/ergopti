// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-open-save-formats.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Opening Each Format
 * DESCRIPTION:
 * « Open… » reads every file type the editor names, says what it read, and a
 * file it refuses says why and changes nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');
const path = require('node:path');
const { abs } = require('../../lib/repo-paths.cjs');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const {
	SAMPLES,
	utf16,
	blankPage,
	typeOnKey,
	snapshot,
	exported
} = require('../lib/mutation-layout-editor-open-save.cjs');

const NAME = 'My layout (based on Ergopti)';

// ===================================
// ======= 1/ Each file format =======
// ===================================

test('« Open… » reads back the Ergopti source and each export of another tool', async () => {
	const source = await boot();
	const cases = [
		['toml', (file) => `${file} opened.`],
		['kla', (file) => `${file} imported (KLA / KLAnext JSON).`],
		['kalamine', (file) => `${file} imported (Kalamine TOML).`],
		['dof', (file) => `${file} imported (Oxeylyzer DOF).`],
		['genkey', (file) => `${file} imported (genkey).`],
		['cmini', (file) => `${file} imported (cmini JSON).`]
	];
	for (const [format, notice] of cases) {
		const file = await exported(source, format);
		const page = await blankPage();
		await page.openFile(file.name, file.bytes);
		assert.deepEqual(page.message(), { kind: 'ok', text: notice(file.name) }, format);
		assert.deepEqual(page.tabs(), [{ name: NAME, current: true }], format);
	}
});

test('the opened source is the file, unsaved marker off, and Undo takes it back', async () => {
	const source = await boot();
	await typeOnKey(source, 'KeyA', 'é');
	const file = await exported(source, 'toml');
	const page = await blankPage();
	await page.openFile(file.name, file.bytes);
	assert.equal(page.source(), file.bytes.toString());
	assert.equal(page.text('#le-doc-state'), NAME);
	assert.equal(page.get('#le-undo').getAttribute('title'), 'Undo: open ' + NAME + ' (Ctrl+Z, ⌘Z)');
	page.click('#le-undo');
	assert.equal(page.doc().layout.id, 'my_layout');
});

test('a KLC, XKB symbols and rows of characters each open as their format', async () => {
	const cases = [
		['a.klc', utf16(SAMPLES.klc), 'a.klc imported (KLC (Windows)).', 'My KLC', 'my_klc'],
		['a.xkb', SAMPLES.xkb, 'a.xkb imported (XKB (Linux)).', 'My XKB', 'x'],
		['a.xkb_symbols', SAMPLES.xkb, 'a.xkb_symbols imported (XKB (Linux)).', 'My XKB', 'x'],
		['x.kb', SAMPLES.rows, 'x.kb imported (rows of characters).', 'x', 'x']
	];
	for (const [file, content, notice, name, id] of cases) {
		const page = await blankPage();
		await page.openFile(file, content);
		assert.deepEqual(page.message(), { kind: 'ok', text: notice }, file);
		assert.deepEqual(page.doc().layout, { ...page.doc().layout, id, name }, file);
		assert.equal(page.get('#le-undo').disabled, false, file);
	}
});

test('a .keylayout is kept as imported and named after its file', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const page = await blankPage();
	await page.openFile('My Keys.keylayout', file.bytes);
	assert.deepEqual(page.message(), {
		kind: 'ok',
		text: 'My Keys.keylayout imported without changes.'
	});
	assert.equal(page.doc().layout.id, 'my_keys');
	assert.equal(page.doc().imported_keylayout.convention, 'iso');
	assert.ok(page.$('#le-preserved'));
});

test('the extension of a .keylayout may be written in capitals', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const page = await blankPage();
	await page.openFile('UP.KEYLAYOUT', file.bytes);
	assert.equal(page.doc().layout.id, 'up');
	assert.ok(page.$('#le-preserved'));
});

/** XKB symbols whose keys name dead keys with no composition, each one a loss. */
function lossyXkb(deads) {
	const keys = deads.map((dead, i) => ` key <AC0${i + 1}> { [ dead_${dead} ] };`);
	return `xkb_symbols "x" {\n key <AD01> { [ q, Q ] };\n${keys.join('\n')}\n};`;
}

const DEADS = 'hook horn x1 x2 x3 x4 x5 x6 x7'.split(' ');

test('what a reader cannot carry is counted and named, eight items at most', async () => {
	for (const [count, cut] of [
		[1, false],
		[8, false],
		[9, true]
	]) {
		const page = await blankPage();
		await page.openFile('lossy.xkb', lossyXkb(DEADS.slice(0, count)));
		const found =
			/^lossy\.xkb imported \(XKB \(Linux\)\); (\d+)\sitem\(s\) could not be carried: (.*)$/.exec(
				page.message().text
			);
		assert.equal(Number(found[1]), count);
		assert.equal(found[2].endsWith('…'), cut);
		assert.equal(found[2].split(', ').length, Math.min(count, 8));
		assert.equal(found[2].split(', ')[0], 'dead key hook without its compositions');
	}
});

// ================================
// ======= 2/ Refused files =======
// ================================

test('a refused file says why and leaves the tabs, the document and Undo untouched', async () => {
	const kbe = fs.readFileSync(
		abs('layouts.registry', 'bepo', 'kbdedit', 'French_Standard_BEPO.kbe')
	);
	const cases = [
		['bad.json', '{oops', /^Line 1, column 2: this is not valid JSON \(json /],
		['bad.toml', 'hello', /^Line 1, column 1: this is not valid TOML \(toml /],
		[
			'v9.toml',
			'format = "ergopti-layout"\nversion = 9\n',
			/^A value is missing or not valid\. \(source\.layout\)$/
		],
		[
			'bad.keylayout',
			'<keyboard',
			/^The \.keylayout file cannot be read\. .*\(keylayout_no_layout\)$/
		],
		['a.kbe', kbe, /^KbdEdit encrypts its \.kbe files, so the Lab cannot read them\./],
		['x.kbe', 'zz', /^This layout file is damaged or incomplete, .*\(kbe signature\)\.$/]
	];
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	const before = snapshot(page);
	for (const [file, content, why] of cases) {
		await page.openFile(file, content);
		assert.equal(page.message().kind, 'error', file);
		assert.match(page.message().text, why, file);
		assert.equal(page.question(), null, file);
		assert.deepEqual(snapshot(page), before, file);
	}
});

test('the picker takes every format and forgets the chosen file, so it can be picked again', async () => {
	const page = await blankPage();
	page.click('#le-open');
	const input = page.get('#le-open-file');
	assert.equal(page.pickers[page.pickers.length - 1], input);
	assert.equal(
		input.getAttribute('accept'),
		'.toml,.keylayout,.json,.klc,.kbe,.xkb,.xkb_symbols,.yaml,.dof,.txt,.kb,.kmn,.kcm,.ini,.xml,.c,.keymap,.kbd'
	);
	assert.equal(input.getAttribute('aria-label'), 'Open…');
	assert.equal(input.hidden, true);
	await page.chooseFiles(input, [{ name: 'a.kb', content: SAMPLES.rows }]);
	assert.equal(input.value, '');
});

test('a picker closed with no file does nothing', async () => {
	const page = await blankPage();
	page.click('#le-open');
	await page.chooseFiles('#le-open-file', []);
	assert.equal(page.message(), null);
});

test('a file the browser cannot read is said, and nothing changes', async () => {
	const page = await blankPage();
	const input = page.get('#le-open-file');
	input.files = [{ name: 'gone.toml', arrayBuffer: () => Promise.reject('gone') }];
	page.fire(input, 'change');
	await page.settle();
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'The file cannot be read. Check that it still exists and that no other program holds it, then try again. (gone)'
	});
	assert.deepEqual(page.tabs(), [{ name: 'My layout', current: true }]);
});
