// tools/test/test-bundle-trusted-types.cjs

/**
 * ==============================================================================
 * MODULE: Trusted Types Of The Windows Bundle Test
 * DESCRIPTION:
 * A compiled boot trusts the bundled files of the types bundle_receipt.ahk declares on
 * their size and write time, and hashes every other file before its first use.
 * This judges the whole inventory of the bundle against that declaration.
 *
 * ROOT CAUSE ENCODED:
 * A type of code declared trusted, or a program shipped under a trusted name, would run
 * without its bytes having been read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');

const PYTHON = process.env.PYTHON || (process.platform === 'win32' ? 'python' : 'python3');
const RECEIPT = repoPaths.abs(
	'ergoptia.windows',
	'core',
	'lifecycle',
	'engine',
	'bundle_receipt.ahk'
);
// Every type the bundle ships, by what becomes of it. A new one fails here until
// someone says which it is; the driver hashes it meanwhile.
const DATA = 'json toml txt md css keylayout woff2 otf ttf bmp ico png'.split(' ');
// By choice: they run inside our own windows, and hashing them doubled the work.
const PAGES = ['js', 'html'];
const RUN = 'exe dll ps1 ahk kbe sql lua'.split(' ');
// What a program, an archive or a script begins with.
const CODE_STARTS = ['MZ', 'PK\x03\x04', '#!'];

const pattern = /BUNDLE_TRUSTED_TYPES := "i\)(.+)"/.exec(fs.readFileSync(RECEIPT, 'utf8'))?.[1];
assert.ok(pattern, 'the driver declares its trusted types');
const trusted = new RegExp(pattern, 'i');
for (const type of [...DATA, ...PAGES]) assert.match(`folder/file.${type}`, trusted);
assert.doesNotMatch('folder/program', trusted, 'a file without a type is hashed too');
for (const type of [...RUN, 'json.exe', 'unheard'])
	assert.doesNotMatch(`folder/file.${type}`, trusted, `a .${type} file is hashed at every boot`);

const { files } = JSON.parse(
	execFileSync(PYTHON, [repoPaths.abs('tools.build', 'release/build_static_bundle.py'), '--list'], {
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	})
);
assert.ok(files.length > 500, 'the whole inventory is judged');
for (const { source, arcname } of files) {
	const type = /\.([^./]+)$/.exec(arcname)?.[1].toLowerCase();
	assert.ok(
		type === undefined || [...DATA, ...PAGES, ...RUN].includes(type),
		`${arcname}: say whether a .${type} file is run by Windows`
	);
	if (!trusted.test(arcname)) continue;
	const start = fs
		.readFileSync(`${repoPaths.REPO_ROOT}/${source}`)
		.subarray(0, 4)
		.toString('latin1');
	assert.ok(
		!CODE_STARTS.some((mark) => start.startsWith(mark)),
		`${arcname} is trusted and begins like a program`
	);
}
console.log(`[OK] ${files.length} bundled files judged: nothing Windows runs is trusted unread.`);
