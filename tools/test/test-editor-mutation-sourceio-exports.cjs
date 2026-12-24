// tools/test/test-editor-mutation-sourceio-exports.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Exports and Installs
 * DESCRIPTION:
 * Checks what packages/layout/editor (src/common/layout_editor/source_io.js)
 * hands over for each system: the target report, the .keylayout files and the
 * macOS bundle, the XKB archive, the KLC, the Windows DLLs and package, and
 * the message an app host installs from.
 *
 * FEATURES & RATIONALE:
 * 1. An archive is read back through its central directory, as an unzip tool
 *    does, and every entry is checked for its bytes.
 * 2. The Lua converter is a boundary: a recorded answer stands for it, so what
 *    the module sends it and makes of its answer is what is checked.
 *    tools/test/test-layout-editor-target-exports.cjs runs the real one.
 * 3. A collaborator is replaced only to give an answer its interface allows
 *    and no small source produces (an unexpected failure, an icon file).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const vm = require('node:vm');
const zlib = require('node:zlib');
const { loadEditorPackage, runScript, scriptPath } = require('./lib/layout-editor-package.cjs');

const { IO, LayoutComposer, COMPOSER } = loadEditorPackage();
runScript(scriptPath('src/web/layout_composer/target_export.js'));
runScript(scriptPath('_generated/layout_editor/klc_generator.js'));
const { Compiler, TargetCompiler, KbdDll, TABLES, generator } = vm.runInThisContext(
	'({ Compiler: LayoutSourceCompiler, TargetCompiler: LayoutTargetCompiler, KbdDll: LayoutKbdDll, ' +
		'TABLES: LAYOUT_SOURCE_TABLES, generator: LayoutKlcGenerator })'
);

const WINDOWS = { locale: 'fr-FR', layout_id: '0000040c', dll_name: 'kbdemo' };
const DLL_ARCHES = ['x86', 'wow64', 'x64', 'arm64'];

let checks = 0;

/** Runs one named check, which may answer a promise. */
async function test(name, run) {
	try {
		await run();
	} catch (error) {
		console.error(`[FAIL] ${name}`);
		throw error;
	}
	checks++;
}

const clone = (value) => JSON.parse(JSON.stringify(value));

/** What a refusal of the module must be: its class, code, path and message. */
const refusal = (code, path) => (error) => {
	assert.ok(error instanceof IO.SourceIOError, String(error && error.stack));
	assert.equal(error.code, code);
	assert.equal(error.path, path);
	assert.equal(error.message, `${code}: ${path}`);
	return true;
};
const refuses = (run, code, path) => assert.throws(run, refusal(code, path));

/** What a step throws, whatever its type; the step may answer a promise. */
async function thrownBy(run) {
	try {
		await run();
	} catch (error) {
		return error;
	}
	return assert.fail('the step must throw');
}

/** Runs a step with some fields of an object replaced, then restores them. */
async function withFields(owner, replaced, run) {
	const before = {};
	for (const name of Object.keys(replaced)) before[name] = owner[name];
	try {
		Object.assign(owner, replaced);
		return await run();
	} finally {
		Object.assign(owner, before);
	}
}

const throwing = (error) => () => {
	throw error;
};

/** An editable source typing « a » and « A » on one key, with Windows metadata. */
function structured() {
	const doc = IO.create('demo', 'Demo');
	// Caps Lock changes nothing: a KLC refuses a key it leaves without a character.
	doc.layers[0].optional = ['caps_lock'];
	doc.layers[0].keys = { KeyA: { text: 'a' }, IntlBackslash: { text: '<' } };
	doc.layers.push({
		id: 'shift',
		required: ['shift'],
		optional: ['caps_lock'],
		keys: { KeyA: { text: 'A' }, IntlBackslash: { text: '>' } }
	});
	doc.exports = { windows: { ...WINDOWS } };
	return doc;
}

const XML = [
	'<?xml version="1.1" encoding="UTF-8"?>',
	'<!-- kept -->',
	'<keyboard group="126" id="-5" name="Kept">',
	'<layouts><layout first="0" last="0" mapSet="m" modifiers="mods"/></layouts>',
	'<modifierMap id="mods" defaultIndex="0">',
	'<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>',
	'</modifierMap>',
	'<keyMapSet id="m"><keyMap index="0"><key code="0" output="a"/></keyMap></keyMapSet>',
	'</keyboard>',
	''
].join('\n');

/** A preserved import. */
const preserved = (convention = 'iso') => IO.importKeylayout(XML, 'kept', convention);

/** What a key of a .keylayout types on one level, read by the composer reader. */
function typed(xml, code, level = 'base') {
	const cell = LayoutComposer.parseSource('read', xml, 'iso', COMPOSER).cells[code][level];
	return cell && cell.text;
}

/**
 * The entries of a stored ZIP archive by name, read from its central directory
 * (PKWARE APPNOTE 4.3), each checked against its CRC-32.
 */
function unzip(bytes) {
	const buffer = Buffer.from(bytes);
	const end = buffer.length - 22;
	assert.equal(buffer.readUInt32LE(end), 0x06054b50, 'end of central directory');
	const entries = new Map();
	let at = buffer.readUInt32LE(end + 16);
	for (let index = 0; index < buffer.readUInt16LE(end + 10); index++) {
		assert.equal(buffer.readUInt32LE(at), 0x02014b50, 'central entry');
		const crc = buffer.readUInt32LE(at + 16);
		const size = buffer.readUInt32LE(at + 20);
		const nameSize = buffer.readUInt16LE(at + 28);
		const local = buffer.readUInt32LE(at + 42);
		const name = buffer.toString('utf8', at + 46, at + 46 + nameSize);
		const start = local + 30 + buffer.readUInt16LE(local + 26) + buffer.readUInt16LE(local + 28);
		const data = buffer.subarray(start, start + size);
		assert.equal(zlib.crc32(data), crc, name);
		assert.ok(!entries.has(name), `${name} once`);
		entries.set(name, data);
		at += 46 + nameSize;
	}
	return entries;
}

// ================================
// ======= 1/ Target report =======
// ================================

async function targetReport() {
	const row = (rows, target) => clone(rows.find((entry) => entry.target === target));
	const TARGETS = [
		'macos',
		'linux',
		'windows',
		'driver_macos',
		'driver_linux',
		'driver_windows',
		'web'
	];

	await test('a structured source reports its macOS bundle and its emulations', () => {
		const rows = IO.capabilities(structured());
		assert.deepEqual(
			rows.map((entry) => entry.target),
			TARGETS
		);
		const macos = row(rows, 'macos');
		assert.equal(macos.status, 'native');
		assert.equal(macos.artifact, 'bundle');
		assert.deepEqual(macos.omitted, []);
		assert.deepEqual(
			macos.variants.map((variant) => variant.variant),
			['iso', 'ansi']
		);
		for (const target of ['driver_macos', 'driver_linux'])
			assert.deepEqual(row(rows, target), {
				target,
				status: 'emulated',
				artifact: 'emulation',
				reason: 'compiled_keylayout_installed_by_composer_host',
				blockers: [],
				omitted: []
			});
		for (const target of ['linux', 'windows'])
			assert.equal(row(rows, target).reason, 'tooling_export_required', target);
	});

	await test('what no target of the source holds makes its rows partial', () => {
		const doc = structured();
		doc.windows = { flags: ['altgr'] };
		const omitted = [{ path: 'windows', reason: 'windows_only_flags' }];
		const rows = IO.capabilities(doc);
		for (const target of ['macos', 'driver_macos', 'driver_linux']) {
			assert.equal(row(rows, target).status, 'partial', target);
			assert.deepEqual(row(rows, target).omitted, omitted, target);
		}
	});

	await test('each driver’s row compiles for that driver’s system', () => {
		const asked = [];
		const real = Compiler.targetKeylayout;
		return withFields(
			Compiler,
			{
				targetKeylayout: (doc, tables, platform) => {
					asked.push(platform);
					return real(doc, tables, platform);
				}
			},
			() => {
				IO.capabilities(structured());
				assert.deepEqual(asked, ['macos', 'linux']);
			}
		);
	});

	await test('a preserved import keeps the format owner’s report', () => {
		const rows = IO.capabilities(preserved());
		assert.deepEqual(row(rows, 'macos'), {
			target: 'macos',
			status: 'native',
			artifact: 'keylayout',
			reason: 'original_keylayout_preserved',
			blockers: []
		});
		assert.equal(row(rows, 'driver_macos').status, 'unavailable');
	});

	await test('a target the compiler refuses is unavailable, with the refusal', async () => {
		const missingIcon = structured();
		missingIcon.exports.macos = { format: 'bundle', icon: 'demo.png' };
		const rows = IO.capabilities(missingIcon);
		assert.deepEqual(row(rows, 'macos'), {
			target: 'macos',
			status: 'unavailable',
			artifact: 'bundle',
			reason: 'source_icon_missing',
			blockers: ['exports.macos.icon']
		});
		assert.equal(row(rows, 'driver_macos').status, 'emulated', 'the other rows stand');

		const reported = (error) =>
			withFields(Compiler, { exportMacos: throwing(error), targetKeylayout: throwing(error) }, () =>
				IO.capabilities(structured())
			);
		const coded = await reported(
			Object.assign(new Error('refused'), { code: 'source_import_modifier', path: 'layers[2]' })
		);
		const unavailable = (target, artifact, reason, blocker) => ({
			target,
			status: 'unavailable',
			artifact,
			reason,
			blockers: [blocker]
		});
		assert.deepEqual(
			coded.map((entry) => entry.target),
			TARGETS
		);
		for (const [target, artifact] of [
			['macos', 'bundle'],
			['driver_macos', 'emulation'],
			['driver_linux', 'emulation']
		])
			assert.deepEqual(
				row(coded, target),
				unavailable(target, artifact, 'source_import_modifier', 'layers[2]')
			);
		// A failure with no code is still said, by its message.
		for (const [error, blocker] of [
			[new RangeError('too deep'), 'too deep'],
			[null, 'null'],
			[Object.assign(new Error('odd'), { code: 7, path: 7 }), 'odd']
		])
			assert.deepEqual(
				row(await reported(error), 'macos'),
				unavailable('macos', 'bundle', 'compile_refused', blocker)
			);
	});
}

// ==============================
// ======= 2/ macOS files =======
// ==============================

async function macosFiles() {
	/** The files of a two-variant bundle, by their path in the archive. */
	const BUNDLE = [
		'demo.bundle/Contents/Info.plist',
		'demo.bundle/Contents/version.plist',
		'demo.bundle/Contents/Resources/demo.keylayout',
		'demo.bundle/Contents/Resources/demo_ansi.keylayout',
		'demo.bundle/Contents/Resources/en.lproj/InfoPlist.strings',
		'demo.bundle/Contents/Resources/fr.lproj/InfoPlist.strings'
	];

	/** Checks an archive holds the whole bundle, its layouts typing. */
	function isBundle(bytes) {
		const files = unzip(bytes);
		assert.deepEqual([...files.keys()], BUNDLE);
		assert.equal(typed(files.get(BUNDLE[2]).toString('utf8'), 'IntlBackslash'), '<');
		// ANSI has no key left of Z: its mapping moves to the key left of 1.
		assert.equal(typed(files.get(BUNDLE[3]).toString('utf8'), 'Backquote'), '<');
		assert.deepEqual([...files.get(BUNDLE[4]).subarray(0, 2)], [0xff, 0xfe], 'UTF-16LE strings');
	}

	await test('a variant of a structured source is its compiled .keylayout', () => {
		const iso = IO.keylayoutFile(structured(), 'iso');
		assert.equal(iso.filename, 'demo.keylayout');
		assert.equal(typed(iso.text, 'IntlBackslash'), '<');
		const ansi = IO.keylayoutFile(structured(), 'ansi');
		assert.equal(ansi.filename, 'demo_ansi.keylayout');
		assert.equal(typed(ansi.text, 'Backquote', 'shift'), '>');
	});

	await test('a preserved import is its own XML, as its own variant only', () => {
		for (const convention of ['iso', 'ansi']) {
			const doc = preserved(convention);
			assert.equal(IO.exportKeylayout(doc), XML);
			assert.deepEqual(IO.keylayoutFile(doc, convention), {
				filename: 'kept.keylayout',
				text: XML
			});
			const other = convention === 'iso' ? 'ansi' : 'iso';
			refuses(() => IO.keylayoutFile(doc, other), 'source_export_unavailable', 'physical.base');
		}
	});

	await test('the macOS bundle is one archive of both variants', () => {
		const archive = IO.macosBundleArchive(structured());
		assert.equal(archive.filename, 'demo.bundle.zip');
		isBundle(archive.bytes);
		const single = structured();
		single.exports.macos = { format: 'iso' };
		isBundle(IO.macosBundleArchive(single).bytes);
		refuses(
			() => IO.macosBundleArchive(preserved()),
			'source_export_unavailable',
			'imported_keylayout'
		);
	});

	await test('the macOS download follows the chosen format, else the source’s', () => {
		const doc = structured();
		const bundle = IO.macosDownload(doc);
		assert.deepEqual(Object.keys(bundle), ['filename', 'mime', 'bytes']);
		assert.equal(bundle.filename, 'demo.bundle.zip');
		assert.equal(bundle.mime, 'application/zip');
		isBundle(bundle.bytes);
		const iso = IO.macosDownload(doc, 'iso');
		assert.deepEqual(iso, {
			filename: 'demo.keylayout',
			mime: 'application/xml',
			text: IO.keylayoutFile(doc, 'iso').text
		});
		doc.exports.macos = { format: 'ansi' };
		assert.equal(IO.macosDownload(doc).filename, 'demo_ansi.keylayout');
		assert.equal(IO.macosDownload(doc, 'bundle').filename, 'demo.bundle.zip');
		doc.exports.macos = { format: 'bundle', internal_name: 'my.keylayout.v2' };
		assert.equal(
			IO.macosDownload(doc).filename,
			'my.keylayout.v2.bundle.zip',
			'the bundle keeps its whole name'
		);
	});

	await test('a preserved import downloads unchanged, never as a bundle', () => {
		const file = { filename: 'kept.keylayout', mime: 'application/xml', text: XML };
		assert.deepEqual(IO.macosDownload(preserved('ansi')), file);
		assert.deepEqual(IO.macosDownload(preserved('ansi'), 'ansi'), file);
		refuses(
			() => IO.macosDownload(preserved(), 'bundle'),
			'source_export_unavailable',
			'imported_keylayout'
		);
		refuses(
			() => IO.macosDownload(preserved(), 'ansi'),
			'source_export_unavailable',
			'physical.base'
		);
	});

	await test('a single .keylayout is zipped with its icon when it has one', async () => {
		// The page passes no icon bytes yet: the exporter gets them here, as its
		// interface takes them (a 16 × 16 PNG header is all it reads).
		const png = new Uint8Array(24);
		png.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]);
		png[19] = 16;
		png[23] = 16;
		const doc = structured();
		doc.exports.macos = { format: 'iso', icon: 'demo.png' };
		const real = Compiler.exportMacos;
		const download = await withFields(
			Compiler,
			{
				exportMacos: (source, tables, format) => real(source, tables, format, { 'demo.png': png })
			},
			() => IO.macosDownload(doc)
		);
		assert.equal(download.filename, 'demo.zip');
		assert.equal(download.mime, 'application/zip');
		const files = unzip(download.bytes);
		assert.deepEqual([...files.keys()], ['demo.keylayout', 'demo.icns']);
		assert.equal(files.get('demo.icns').toString('latin1', 0, 4), 'icns');
	});

	await test('a lone file that is no text is not handed over as text', async () => {
		const bytes = Uint8Array.of(1, 2, 3);
		const files = [{ path: 'demo.icns', bytes, encoding: 'binary' }];
		const download = await withFields(Compiler, { exportMacos: () => ({ files }) }, () =>
			IO.macosDownload(structured())
		);
		assert.equal(download.mime, 'application/zip');
		assert.deepEqual([...unzip(download.bytes).get('demo.icns')], [1, 2, 3]);
	});
}

// ============================================
// ======= 3/ Linux XKB and Windows KLC =======
// ============================================

async function converted() {
	const KEYSYMS = { keysyms: { é: 'eacute' }, locale_extended_prefixes: ['dead'] };

	/** XKB assets whose converter records what it is asked and gives one answer. */
	function xkbAssets(answer) {
		const calls = [];
		return {
			calls,
			keysyms: KEYSYMS,
			template: 'TEMPLATE',
			types: 'TYPES',
			lua: {
				call: (step, input) => {
					calls.push({ step, input });
					return answer;
				}
			}
		};
	}
	const CONVERTED = {
		ok: true,
		symbols: 'symbols é\n',
		compose: 'compose\n',
		types: 'types used\n',
		projection: { changed: [] },
		system_key_codes: [36]
	};

	await test('the XKB archive holds the converter’s files in one folder', async () => {
		const doc = structured();
		doc.exports.linux = { name: 'demo_linux', description: 'Demo Linux' };
		// The site’s runner answers at once, an app host with a promise.
		for (const answer of [CONVERTED, Promise.resolve(CONVERTED)]) {
			const assets = xkbAssets(answer);
			const archive = await IO.xkbArchive(doc, assets);
			assert.equal(assets.calls.length, 1);
			const [{ step, input }] = assets.calls;
			assert.equal(step, 'xkb');
			assert.equal(input.layout_id, 'demo_linux');
			assert.equal(input.display_name, 'Demo Linux');
			assert.equal(input.convention, 'iso');
			assert.equal(input.template, 'TEMPLATE');
			assert.equal(input.types, 'TYPES');
			assert.deepEqual(input.keysyms, KEYSYMS.keysyms);
			assert.deepEqual(input.locale_extended_prefixes, ['dead']);
			assert.equal(
				input.keycodes.keys.find((key) => key.code === 'KeyA').xkb,
				'AC01',
				'the key table'
			);
			assert.ok(input.canonical, 'a structured source converts from its canonical form');

			assert.equal(archive.filename, 'demo_linux_xkb.zip');
			const texts = {
				'demo_linux.xkb': 'symbols é\n',
				'demo_linux.XCompose': 'compose\n',
				'xkb_types.txt': 'types used\n',
				'export.json': `${JSON.stringify(archive.report, null, 2)}\n`
			};
			assert.deepEqual(
				archive.files,
				Object.entries(texts).map(([path, text]) => ({ path, text }))
			);
			const files = unzip(archive.bytes);
			assert.deepEqual(
				Object.fromEntries([...files].map(([path, data]) => [path, data.toString('utf8')])),
				Object.fromEntries(
					Object.entries(texts).map(([path, text]) => [`demo_linux_xkb/${path}`, text])
				)
			);
			assert.equal(archive.report.target, 'linux');
			assert.equal(archive.report.name, 'demo_linux');
			assert.deepEqual(archive.report.system_key_codes, [36]);
		}
	});

	await test('a preserved import converts from its own XML', async () => {
		const assets = xkbAssets(CONVERTED);
		await IO.xkbArchive(preserved(), assets);
		assert.equal(assets.calls[0].input.xml, XML);
	});

	await test('an XKB refusal carries the converter’s or the export’s reason', async () => {
		await assert.rejects(
			IO.xkbArchive(structured(), xkbAssets({ ok: false, reason: 'ambiguous transition' })),
			refusal('target_export_refused', 'ambiguous transition')
		);
		const named = structured();
		named.exports.linux = { name: 'Not an id' };
		await assert.rejects(
			IO.xkbArchive(named, xkbAssets(CONVERTED)),
			refusal('target_export_refused', 'exports.linux.name must be a source identifier')
		);
		// The format's own refusal passes through with its code.
		const edited = preserved();
		edited.remap = { KeyA: 'KeyB' };
		await assert.rejects(IO.xkbArchive(edited, xkbAssets(CONVERTED)), {
			name: 'SourceError',
			code: 'source_export_unavailable',
			path: 'remap'
		});
	});

	await test('a failure of an export step that is no refusal is not disguised', async () => {
		for (const error of [null, undefined, new RangeError('internal')]) {
			const assets = xkbAssets(CONVERTED);
			Object.defineProperty(assets, 'keysyms', { get: throwing(error) });
			assert.equal(await thrownBy(() => IO.xkbArchive(structured(), assets)), error);
		}
	});

	/** Text of a .klc: UTF-16LE with a byte order mark and CRLF line ends. */
	function klcText(bytes) {
		const buffer = Buffer.from(bytes);
		assert.deepEqual([...buffer.subarray(0, 2)], [0xff, 0xfe]);
		const text = buffer.toString('utf16le', 2);
		assert.doesNotMatch(text, /[^\r]\n/);
		return text;
	}
	/** The scan code, characters and extra fields of one LAYOUT row. */
	const layoutRow = (text, scanCode) =>
		text
			.split('\r\n')
			.find((line) => line.startsWith(`${scanCode}\t`))
			.split('//')[0]
			.trim()
			.split(/\t+/);

	await test('a structured source becomes a KLC without the Lua reader', async () => {
		const lua = { call: () => assert.fail('no conversion to read') };
		const file = await IO.klcFile(structured(), { lua, generator });
		assert.equal(file.filename, 'kbdemo.klc');
		const text = klcText(file.bytes);
		assert.match(text, /^KBD\s+kbdemo\s+"Demo"/m);
		// KeyA is scan code 1e; its base and Shift columns follow the Caps Lock flag.
		assert.deepEqual(layoutRow(text, '1e').slice(0, 2), ['1e', 'A']);
		assert.deepEqual(layoutRow(text, '1e').slice(3, 5), ['0061', '0041']);
		assert.deepEqual(layoutRow(text, '56').slice(3, 5), ['003c', '003e']);
		assert.equal(file.report.target, 'windows');
		assert.equal(file.report.name, 'kbdemo');
		assert.deepEqual(
			file.report.virtual_keys.find((key) => key.key === 'KeyA'),
			{ key: 'KeyA', scan_code: 0x1e, virtual_key: 'A' }
		);
	});

	await test('a preserved import’s KLC is read by the Lua reader', async () => {
		const doc = preserved();
		doc.exports = { windows: { ...WINDOWS, dll_name: 'kbdkept' } };
		const same = IO.create('kept', 'Kept');
		same.layers[0].optional = ['caps_lock'];
		same.layers[0].keys = { KeyA: { text: 'q' } };
		const { canonical } = TargetCompiler.target(same, TABLES, 'windows');
		const calls = [];
		const reader = (answer) => ({
			call: (step, input) => {
				calls.push([step, input]);
				return answer;
			}
		});
		const file = await IO.klcFile(doc, {
			lua: reader(Promise.resolve({ ok: true, canonical })),
			generator
		});
		assert.deepEqual(calls, [['read', { xml: XML }]]);
		assert.equal(file.filename, 'kbdkept.klc');
		assert.equal(layoutRow(klcText(file.bytes), '1e')[3], '0071', 'the reading is what is written');
		await assert.rejects(
			IO.klcFile(doc, { lua: reader({ ok: false, reason: 'unreadable' }), generator }),
			refusal('target_export_refused', 'unreadable')
		);
	});

	await test('a KLC refusal carries its reason', async () => {
		const unnamed = structured();
		delete unnamed.exports;
		await assert.rejects(
			IO.klcFile(unnamed, { generator }),
			refusal('target_export_refused', 'exports.windows requires locale, layout_id and dll_name')
		);
		const refusing = { ...generator, generate: throwing(new Error('too many columns')) };
		await assert.rejects(
			IO.klcFile(structured(), { generator: refusing }),
			refusal('target_export_refused', 'too many columns')
		);
	});
}

// ======================================
// ======= 4/ Windows DLL package =======
// ======================================

async function windowsPackage() {
	const SETUP = Uint8Array.from({ length: 200 }, (_, i) => (i * 13) & 0xff);
	const RECORD = {
		file: 'setup.exe',
		path: 'ui/setup.exe',
		size: SETUP.length,
		sha256: crypto.createHash('sha256').update(SETUP).digest('hex')
	};
	const withRecord = (record, run) => withFields(globalThis, { LayoutKbdSetupStub: record }, run);

	await test('a source becomes four PE images and the list of what they leave out', () => {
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

	await test('a source the Windows tables cannot hold is refused with its code', async () => {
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

	await test('a page without the DLL writer refuses by name', () =>
		withFields(globalThis, { LayoutKbdDll: undefined }, () =>
			refuses(
				() => IO.windowsDlls(structured()),
				'kbd_dll_writer_missing',
				'_generated/kbd_dll_writer.js'
			)
		));

	await test('the generic installer is taken only as the recorded file', async () => {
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

	await test('the Windows package holds the installer, its layout.ini and the DLLs', () =>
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

	await test('a package is refused without its installer or with a name it refuses', () =>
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
}

// ================================
// ======= 5/ Host installs =======
// ================================

async function hostInstalls() {
	await test('the DLL images travel in base64', async () => {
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

	await test('each host gets the source, its layout and its emulation', () => {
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

	await test('a preserved import installs its own XML, and nothing compiled', () => {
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
}

async function main() {
	await targetReport();
	await macosFiles();
	await converted();
	await windowsPackage();
	await hostInstalls();
	console.log(`[OK] layout editor source I/O, exports and installs: ${checks} checks`);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
