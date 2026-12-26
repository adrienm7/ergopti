// tools/test/test-hotstring-import-hostile-files.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Hostile Files Test
 * DESCRIPTION:
 * Hands the import library files made to harm it, through the YAML and ZIP
 * readers the editor page loads.
 *
 * ROOT CAUSE ENCODED:
 * Those readers are vendored files no lock file names, and stayed at versions
 * with known flaws. A YAML merge gave an entry fields through its prototype, and
 * a malformed ZIP held the page forever.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { same } = require('./lib/hotstring-import-check.cjs');
const { Import } = require('../lib/hotstrings/hotstring-import.cjs').loadAll();
const fflate = loadCjsModule(shared('ui', 'vendor', 'fflate.umd.js'));

/** A source of one text file. */
const textSource = (name, lines) =>
	Import.makeSource(name, [
		{ path: name, bytes: new TextEncoder().encode(`${lines.join('\n')}\n`) }
	]);

// js-yaml before 4.1.1 let a merged mapping set the prototype of an entry, so an
// Espanso file could give it a trigger that no field of the entry shows.
const merged = textSource('hostile.yml', [
	'matches:',
	'  - trigger: ":ok"',
	'    replace: "shown"',
	'  - <<: { __proto__: { trigger: ":bad", replace: "hidden" } }'
]);
same(
	Import.parse(merged, 'espanso').items.map((item) => item.trigger),
	[':ok'],
	'a merge sets the prototype of an entry'
);

// fflate before 0.8.3 looped forever on an archive that announces ZIP64 sizes and
// omits the field that holds them. The time limit makes that loop a failure.
const ZIP64 = { size: 0xffffffff, count: 0xffff, end: 0x06064b50, locator: 0x07064b50 };
const END_BYTES = 22;
const ZIP64_END_BYTES = 56;
const LOCATOR_BYTES = 20;

/** An archive of one file whose directory promises a ZIP64 field it lacks. */
function brokenZip64() {
	const zip = fflate.zipSync({ 'a.txt': fflate.strToU8('x') });
	const end = zip.length - END_BYTES;
	const directory = new DataView(zip.buffer).getUint32(end + 16, true);
	const bytes = new Uint8Array(zip.length + ZIP64_END_BYTES + LOCATOR_BYTES);
	const locator = end + ZIP64_END_BYTES;
	const last = locator + LOCATOR_BYTES;
	bytes.set(zip.subarray(0, end));
	bytes.set(zip.subarray(end), last);
	const view = new DataView(bytes.buffer);
	view.setUint32(directory + 20, ZIP64.size, true);
	view.setUint32(end, ZIP64.end, true);
	view.setUint32(end + 32, 1, true);
	view.setUint32(end + 48, directory, true);
	view.setUint32(locator, ZIP64.locator, true);
	view.setUint32(locator + 8, end, true);
	view.setUint16(last + 10, ZIP64.count, true);
	view.setUint32(last + 16, ZIP64.size, true);
	return bytes;
}

const read = () => Import.makeSource('broken.zip', [{ path: 'broken.zip', bytes: brokenZip64() }]);
assert.throws(
	() => vm.runInNewContext('read()', { read }, { timeout: HANG_BOUND_MS }),
	/invalid zip data/,
	'a malformed archive is refused'
);

console.log('[OK] hotstring import: a hostile file is refused or adds only what its text shows.');
