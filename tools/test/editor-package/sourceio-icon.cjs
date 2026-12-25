// tools/test/editor-package/sourceio-icon.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Declared Icon Tests
 * DESCRIPTION:
 * A source may name a PNG icon beside its file. The page holds the source
 * alone: it still exports for macOS, without the icon, and says which it left
 * out.
 *
 * ROOT CAUSE ENCODED: the page asked the compiler for icons it can never pass,
 * so a declared icon refused every macOS download and reported macOS
 * unavailable.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { IO } = loadEditorPackage();

// =====================================
// ======= 1/ A declared icon ==========
// =====================================

const plain = IO.create('demo', 'Demo');
plain.layers[0].keys = { KeyA: { text: 'a' } };
const iconic = JSON.parse(JSON.stringify(plain));
iconic.exports = { macos: { format: 'bundle', icon: 'demo.png', ansi_icon: 'demo_ansi.png' } };

const macos = (doc) => IO.capabilities(doc).find((row) => row.target === 'macos');
assert.equal(macos(plain).status, 'native');
assert.equal(macos(iconic).status, 'partial');
assert.deepEqual(JSON.parse(JSON.stringify(macos(iconic).omitted)), [
	{ path: 'exports.macos.icon', reason: 'source_icon_missing' },
	{ path: 'exports.macos.ansi_icon', reason: 'source_icon_missing' }
]);

assert.equal(IO.keylayoutFile(iconic, 'iso').text, IO.keylayoutFile(plain, 'iso').text);
assert.deepEqual(IO.macosBundleArchive(iconic).bytes, IO.macosBundleArchive(plain).bytes);
for (const format of ['bundle', 'iso', 'ansi'])
	assert.deepEqual(IO.macosDownload(iconic, format), IO.macosDownload(plain, format), format);
assert.equal(iconic.exports.macos.icon, 'demo.png', 'the document keeps what it declares');

console.log('editor-package sourceio-icon: OK');
