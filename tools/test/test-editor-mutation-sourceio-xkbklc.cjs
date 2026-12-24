// tools/test/test-editor-mutation-sourceio-xkbklc.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Linux XKB and Windows KLC
 * DESCRIPTION:
 * Checks the XKB archive and the KLC that
 * {editor}/src/common/layout_editor/source_io.js hands over. The Lua converter
 * is a boundary: a recorded answer stands for it, so what the module sends it and
 * makes of its answer is what is checked.
 * {tools.test}/test-layout-editor-target-exports.cjs runs the real one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('./lib/layout-editor-package.cjs');
const { test, runChecks, refusal, rejectionOf } = require('./lib/editor-mutation-sourceio.cjs');
const {
	TargetCompiler,
	TABLES,
	generator,
	WINDOWS,
	XML,
	throwing,
	structured,
	preserved,
	unzip
} = require('./lib/editor-mutation-sourceio-exports.cjs');

const { IO } = loadEditorPackage();

// ============================================
// ======= 1/ Linux XKB and Windows KLC =======
// ============================================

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

test('the XKB archive holds the converter’s files in one folder', async () => {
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

test('a preserved import converts from its own XML', async () => {
	const assets = xkbAssets(CONVERTED);
	await IO.xkbArchive(preserved(), assets);
	assert.equal(assets.calls[0].input.xml, XML);
});

test('an XKB refusal carries the converter’s or the export’s reason', async () => {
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

test('a failure of an export step that is no refusal is not disguised', async () => {
	for (const error of [null, undefined, new RangeError('internal')]) {
		const assets = xkbAssets(CONVERTED);
		Object.defineProperty(assets, 'keysyms', { get: throwing(error) });
		assert.equal(await rejectionOf(() => IO.xkbArchive(structured(), assets)), error);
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

test('a structured source becomes a KLC without the Lua reader', async () => {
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

test('a preserved import’s KLC is read by the Lua reader', async () => {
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

test('a KLC refusal carries its reason', async () => {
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

runChecks('Linux XKB and Windows KLC');
