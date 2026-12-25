// tools/test/editor-package/sourceio-macos.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, macOS Files
 * DESCRIPTION:
 * Checks the .keylayout files and the macOS bundle that
 * {editor}/src/common/layout_editor/source_io.js hands over. An archive is read
 * back through its central directory, as an unzip tool does, and every entry is
 * checked for its bytes. A collaborator is replaced only to give an answer its
 * interface allows and no small source produces (an icon file).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');
const { test, runChecks, refuses, withFields } = require('../lib/editor-mutation-sourceio.cjs');
const {
	Compiler,
	XML,
	structured,
	preserved,
	typed,
	unzip
} = require('../lib/editor-mutation-sourceio-exports.cjs');

const { IO } = loadEditorPackage();

// ==============================
// ======= 1/ macOS files =======
// ==============================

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

test('a variant of a structured source is its compiled .keylayout', () => {
	const iso = IO.keylayoutFile(structured(), 'iso');
	assert.equal(iso.filename, 'demo.keylayout');
	assert.equal(typed(iso.text, 'IntlBackslash'), '<');
	const ansi = IO.keylayoutFile(structured(), 'ansi');
	assert.equal(ansi.filename, 'demo_ansi.keylayout');
	assert.equal(typed(ansi.text, 'Backquote', 'shift'), '>');
});

test('a preserved import is its own XML, as its own variant only', () => {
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

test('the macOS bundle is one archive of both variants', () => {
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

test('the macOS download follows the chosen format, else the source’s', () => {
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

test('a preserved import downloads unchanged, never as a bundle', () => {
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

test('a lone file that is no text is not handed over as text', async () => {
	const bytes = Uint8Array.of(1, 2, 3);
	const files = [{ path: 'demo.icns', bytes, encoding: 'binary' }];
	const download = await withFields(Compiler, { exportMacos: () => ({ files }) }, () =>
		IO.macosDownload(structured())
	);
	assert.equal(download.mime, 'application/zip');
	assert.deepEqual([...unzip(download.bytes).get('demo.icns')], [1, 2, 3]);
});

runChecks('macOS files');
