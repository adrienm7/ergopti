// packages/layout/generator/tests/common/unit/foreign_dll.test.cjs

/**
 * ==============================================================================
 * MODULE: Foreign Keyboard DLL Tests
 * DESCRIPTION:
 * The entry npm users load reads the DLL of any keyboard layout, those another
 * tool built included: theirs may have an entry point, which ours never has.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { klcLines, text } = require('./lib/klc-fixtures.cjs');

const ENTRY = '../../../src/node/index.js';
/** The place of the new header in an image, then that of the entry point in it. */
const NEW_HEADER = 0x3c;
const ENTRY_POINT = 0x28;

/** The entry, with a registry in the place the packer copies the real one to. */
function load(t) {
	const read = fs.readFileSync;
	const mock = t.mock.method(fs, 'readFileSync', (file, ...rest) =>
		String(file).endsWith(path.join('data', 'physical_keys.json'))
			? '{"keys":{}}'
			: read(file, ...rest)
	);
	const entry = require(ENTRY);
	mock.mock.restore();
	return entry;
}

test('a DLL with an entry point is read as the same layout', (t) => {
	const { buildDlls, readDll, readKlc } = load(t);
	const { x64 } = buildDlls(readKlc(text(klcLines({ layout: ['10\tQ\t1\ta\tA'] }))));
	const own = readDll(x64);
	const foreign = Uint8Array.from(x64);
	const view = new DataView(foreign.buffer);
	const place = view.getUint32(NEW_HEADER, true) + ENTRY_POINT;
	assert.equal(view.getUint32(place, true), 0, 'ours has none');
	view.setUint32(place, 0x1000, true);
	assert.deepEqual(readDll(foreign), own);
});
