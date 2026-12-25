// tools/test/editor-package/sourceio-start-identity.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Source I/O Tests, Identity of a Started Copy
 * DESCRIPTION:
 * Checks that a layout {editor}/src/common/layout_editor/source_io.js starts
 * from a .keylayout installs beside the original: macOS tells two layouts apart
 * by their file name and keyboard id (start-copy-identity).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');
const { test, runChecks, clone } = require('../lib/editor-mutation-sourceio.cjs');
const {
	PLAIN,
	keylayout,
	preserved,
	fillSource
} = require('../lib/editor-mutation-sourceio-keylayouts.cjs');

const { IO } = loadEditorPackage();

/** What macOS knows a .keylayout by. */
const identity = (xml) => ({
	id: /<keyboard [^>]*\bid="([^"]*)"/.exec(xml)[1],
	name: /<keyboard [^>]*\bname="([^"]*)"/.exec(xml)[1]
});

test('a copy has its own macOS name and keyboard id', () => {
	const original = identity(keylayout(PLAIN));
	const copies = ['mine', 'other'].map(
		(id) => IO.startFrom(fillSource('plain', PLAIN), id, 'Mine').doc
	);
	const seen = [original];
	for (const doc of copies)
		for (const variant of ['iso', 'ansi']) {
			const file = IO.keylayoutFile(doc, variant);
			const found = identity(file.text);
			for (const other of seen) {
				assert.notEqual(found.name, other.name, 'the name is its own');
				assert.notEqual(found.id, other.id, 'the keyboard id is its own');
			}
			seen.push(found);
		}
	assert.equal(identity(IO.keylayoutFile(copies[0], 'iso').text).name, 'mine');
	assert.deepEqual(clone(copies[0].exports), { macos: { format: 'bundle' } });
});

test('converting an import, which stays the same layout, keeps its identity', () => {
	const { doc } = IO.convertImport(preserved(PLAIN));
	assert.deepEqual(
		identity(IO.keylayoutFile(doc, 'iso').text),
		identity(keylayout(PLAIN)),
		'the edited layout replaces the installed one'
	);
});

runChecks('identity of a started copy');
