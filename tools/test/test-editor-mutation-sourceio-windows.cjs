// tools/test/test-editor-mutation-sourceio-windows.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Windows Package and Host Installs
 * DESCRIPTION:
 * Checks the Windows DLLs and package that
 * {editor}/src/common/layout_editor/source_io.js hands over, and the message an
 * app host installs from. A collaborator is replaced only to give an answer its
 * interface allows and no small source produces (an unexpected failure).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const vm = require('node:vm');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');
const {
	test,
	runChecks,
	refusal,
	refuses,
	thrownBy,
	withFields,
	clone
} = require('./lib/editor-mutation-sourceio.cjs');
const {
	KbdDll,
	DLL_ARCHES,
	XML,
	throwing,
	structured,
	preserved,
	typed,
	unzip
} = require('./lib/editor-mutation-sourceio-exports.cjs');

const { IO } = loadEditorPackage();

// ======================================
// ======= 1/ Windows DLL package =======
// ======================================

const SETUP = Uint8Array.from({ length: 200 }, (_, i) => (i * 13) & 0xff);
const RECORD = {
	file: 'setup.exe',
	path: 'ui/setup.exe',
	size: SETUP.length,
	sha256: crypto.createHash('sha256').update(SETUP).digest('hex')
};
const withRecord = (record, run) => withFields(globalThis, { LayoutKbdSetupStub: record }, run);

test('a source becomes four PE images and the list of what they leave out', () => {
	const doc = structured();
	doc.modifiers = [{ id: 'roya', mode: 'held', keys: ['CapsLock'] }];
	doc.layers.push({ id: 'roya', required: ['roya'], optional: [], keys: {} });
	const built = IO.windowsDlls(doc);
	assert.equal(built.dllName, 'kbdemo');
	assert.equal(built.model.layout_text, 'Demo');
	assert.deepEqual(Object.keys(built.dlls), DLL_ARCHES);
	for (const [arch, bytes] of Object.entries(built.dlls))
		assert.equal(Buffer.from(bytes).toString('latin1', 0, 2), 'MZ', arch);
	assert.deepEqual(built.omitted, [{ path: 'layers.roya', reason: 'no_windows_column' }]);
});

test('a source the Windows tables cannot hold is refused with its code', async () => {
	refuses(() => IO.windowsDlls(preserved()), 'source_preserved', 'imported_keylayout');
	const unnamed = structured();
	delete unnamed.exports;
	refuses(() => IO.windowsDlls(unnamed), 'source_windows_metadata', 'exports.windows');
	const separate = structured();
	separate.keys = {
		KeyA: { caps_lock: 'separate', caps_layer: 'base', caps_shift_layer: 'shift' }
	};
	refuses(() => IO.windowsDlls(separate), 'source_sgcaps_unsupported', 'keys.KeyA');
	const failing = (error) =>
		withFields(KbdDll, { fromSource: throwing(error) }, () =>
			thrownBy(() => IO.windowsDlls(structured()))
		);
	refusal(
		'kbd_model',
		'exports.windows'
	)(await failing(Object.assign(new Error('no place'), { code: 'kbd_model' })));
	for (const error of [null, undefined, new RangeError('internal')])
		assert.equal(await failing(error), error, 'an unexpected failure passes through');
});

test('a page without the DLL writer refuses by name', () =>
	withFields(globalThis, { LayoutKbdDll: undefined }, () =>
		refuses(
			() => IO.windowsDlls(structured()),
			'kbd_dll_writer_missing',
			'_generated/kbd_dll_writer.js'
		)
	));

test('the generic installer is taken only as the recorded file', async () => {
	await withRecord(undefined, () =>
		refuses(
			() => IO.checkSetupStub(SETUP),
			'kbd_setup_stub_missing',
			'_generated/kbd_setup_stub.js'
		)
	);
	await withRecord(RECORD, () => {
		const checked = IO.checkSetupStub(SETUP);
		assert.deepEqual(checked, SETUP);
		assert.notEqual(checked, SETUP, 'a copy');
		// Bytes of another frame are bytes, and come back as this page's.
		const foreign = vm.runInNewContext('(bytes) => new Uint8Array(bytes)')([...SETUP]);
		assert.ok(!(foreign instanceof Uint8Array));
		assert.ok(IO.checkSetupStub(foreign) instanceof Uint8Array);
		for (const none of [undefined, null, [...SETUP], SETUP.buffer])
			refuses(() => IO.checkSetupStub(none), 'kbd_setup_stub_missing', RECORD.path);
		const altered = SETUP.slice();
		altered[0] ^= 1;
		for (const other of [altered, SETUP.slice(1)])
			refuses(() => IO.checkSetupStub(other), 'kbd_setup_stub_mismatch', RECORD.path);
	});
	await withRecord({ ...RECORD, size: SETUP.length + 1 }, () =>
		refuses(() => IO.checkSetupStub(SETUP), 'kbd_setup_stub_mismatch', RECORD.path)
	);
});

test('the Windows package holds the installer, its layout.ini and the DLLs', () =>
	withRecord(RECORD, () => {
		const doc = structured();
		doc.remap = { KeyB: 'KeyC' };
		doc.layers.push({ id: 'cmd', required: ['meta'], optional: [], keys: {} });
		const archive = IO.windowsPackage(doc, SETUP);
		assert.equal(archive.filename, 'kbdemo-windows.zip');
		const files = unzip(archive.bytes);
		assert.deepEqual(
			[...files.keys()],
			[
				...DLL_ARCHES.map((arch) => `kbdemo/${arch}/kbdemo.dll`),
				'kbdemo/kbdemo-setup.exe',
				'kbdemo/layout.ini',
				'kbdemo/omitted.json'
			]
		);
		const { dlls } = IO.windowsDlls(doc);
		for (const arch of DLL_ARCHES)
			assert.ok(files.get(`kbdemo/${arch}/kbdemo.dll`).equals(Buffer.from(dlls[arch])), arch);
		assert.ok(files.get('kbdemo/kbdemo-setup.exe').equals(Buffer.from(SETUP)));
		assert.equal(
			files.get('kbdemo/layout.ini').toString('utf16le', 2),
			'[layout]\r\ndll_name=kbdemo\r\nlcid=040c\r\nlayout_text=Demo\r\ncompany=Ergopti\r\n'
		);
		assert.equal(
			files.get('kbdemo/omitted.json').toString('utf8'),
			'[\n  {\n    "path": "layers.cmd",\n    "reason": "no_windows_column"\n  }\n]\n'
		);
	}));

test('a package is refused without its installer or with a name it refuses', () =>
	withRecord(RECORD, async () => {
		refuses(() => IO.windowsPackage(structured(), null), 'kbd_setup_stub_missing', RECORD.path);
		const bracketed = structured();
		bracketed.layout.name = 'My [demo]';
		refuses(() => IO.windowsPackage(bracketed, SETUP), 'kbd_installer_text', 'layout_text');
		const failing = (error) =>
			withFields(KbdDll, { layoutIni: throwing(error) }, () =>
				thrownBy(() => IO.windowsPackage(structured(), SETUP))
			);
		for (const error of [
			null,
			undefined,
			{},
			new Error('internal'),
			new Error('see kbd_installer_text: company'),
			new Error('kbd_installer_text: company\nand more')
		])
			assert.equal(await failing(error), error, 'only a coded refusal is one');
	}));

// ================================
// ======= 2/ Host installs =======
// ================================

test('the DLL images travel in base64', async () => {
	const samples = Array.from({ length: 7 }, (_, size) =>
		Uint8Array.from({ length: size }, (__, i) => 0xff - i * 41)
	);
	samples.push(Uint8Array.from({ length: 256 }, (_, i) => i));
	const dlls = Object.fromEntries(samples.map((bytes, index) => [`arch${index}`, bytes]));
	const images = await withFields(KbdDll, { writeDlls: () => dlls }, () =>
		IO.windowsImages(structured())
	);
	assert.deepEqual(images, {
		dll_name: 'kbdemo',
		dlls: Object.fromEntries(
			Object.entries(dlls).map(([arch, bytes]) => [arch, Buffer.from(bytes).toString('base64')])
		)
	});
});

/** A source each OS types differently, with a chord only an emulation holds. */
function perPlatform() {
	const doc = structured();
	doc.layers[0].platform_keys = {
		macos: { KeyA: { text: 'm' } },
		linux: { KeyA: { text: 'l' } },
		windows: { KeyA: { text: 'w' } }
	};
	doc.modifiers = [{ id: 'nav', mode: 'held', keys: ['F13'] }];
	doc.layers.push({
		id: 'nav',
		required: ['nav'],
		optional: [],
		keys: {},
		platform_keys: {
			macos: { KeyA: { key: 'Home' } },
			linux: { KeyA: { key: 'End' } },
			windows: { KeyA: { key: 'F5' } }
		}
	});
	return doc;
}

test('each host gets the source, its layout and its emulation', () => {
	const doc = perPlatform();
	for (const [platform, types, sends, extra] of [
		['macos', 'm', 'Home', []],
		['linux', 'l', 'End', ['target']],
		['windows', 'w', 'F5', ['dll_name', 'dlls']]
	]) {
		const payload = IO.installPayload(doc, platform);
		assert.deepEqual(
			Object.keys(payload),
			['source', 'keylayout', 'emulation', ...extra],
			platform
		);
		assert.deepEqual(clone(IO.parse(payload.source).doc), clone(doc));
		assert.equal(typed(payload.keylayout, 'KeyA'), types);
		const emulation = JSON.parse(payload.emulation);
		assert.equal(emulation.platform, platform);
		const nav = emulation.layers.find((layer) => layer.id === 'nav');
		assert.deepEqual(nav.keys, { KeyA: { key: sends, modifiers: [] } });
		assert.deepEqual(clone(IO.emulationTable(doc, platform)), emulation);
	}
	const linux = JSON.parse(IO.installPayload(doc, 'linux').target);
	assert.equal(linux.format, 'ergopti-layout-target');
	assert.equal(linux.layout, 'demo');
	assert.equal(linux.platform, 'linux');
	const windows = IO.installPayload(doc, 'windows');
	assert.equal(windows.dll_name, 'kbdemo');
	assert.deepEqual(Object.keys(windows.dlls), DLL_ARCHES);
});

test('a preserved import installs its own XML, and nothing compiled', () => {
	for (const platform of ['macos', 'linux']) {
		const payload = IO.installPayload(preserved(), platform);
		assert.deepEqual(Object.keys(payload), ['source', 'keylayout'], platform);
		assert.equal(payload.keylayout, XML);
		assert.equal(IO.parse(payload.source).doc.imported_keylayout.text, XML);
	}
	refuses(
		() => IO.installPayload(preserved(), 'windows'),
		'source_preserved',
		'imported_keylayout'
	);
});

runChecks('Windows package and host installs');
