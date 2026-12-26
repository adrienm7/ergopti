// tools/test/test-lib-hotstring-catalogue.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Catalogue Paths Test
 * DESCRIPTION:
 * Maps catalogue paths to the files of the package, and refuses the names and the
 * paths that lead anywhere else.
 *
 * ROOT CAUSE ENCODED:
 * A generator writes where this points. A path sent to the driver's mount is
 * rewritten by the next build, and the change is lost.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
	COMMON_DIR,
	LANGUAGES_DIR,
	packDir,
	catalogueFile
} = require('../lib/hotstrings/hotstring-catalogue.cjs');

assert.ok(fs.statSync(path.join(COMMON_DIR, '_index.toml')).isFile());
const french = path.join(LANGUAGES_DIR, 'french');
assert.ok(fs.statSync(french).isDirectory());
assert.equal(packDir('french'), french);
for (const [relative, file] of [
	['_index.toml', path.join(COMMON_DIR, '_index.toml')],
	['french/new.toml', path.join(french, 'new.toml')],
	['french\\new.toml', path.join(french, 'new.toml')],
	['french/sub/new.toml', path.join(french, 'sub', 'new.toml')],
	['french', path.join(COMMON_DIR, 'french')],
	['shared/new.toml', path.join(COMMON_DIR, 'shared', 'new.toml')],
	['shared/french/new.toml', path.join(COMMON_DIR, 'shared', 'french', 'new.toml')]
])
	assert.equal(catalogueFile(relative), file, relative);
for (const relative of [
	'',
	undefined,
	'/french/a.toml',
	'french//a',
	'french/',
	'../a',
	'french/../a',
	'./a',
	'a/.'
])
	assert.throws(() => catalogueFile(relative), new RegExp('invalid path «'), String(relative));

const real = fs.existsSync;
fs.existsSync = () => true;
try {
	for (const pack of ['fr_2', 'a']) assert.equal(packDir(pack), path.join(LANGUAGES_DIR, pack));
	// A name that is no pack is refused even when the path exists.
	for (const pack of ['French', '../french', '2fr', '_fr', 'fr-ca', 'fr ', ''])
		assert.throws(
			() => packDir(pack),
			(error) => error.message.includes(`« ${pack} »`),
			pack
		);
} finally {
	fs.existsSync = real;
}
assert.throws(() => packDir('klingon'), /« klingon »/);
console.log('[OK] hotstring catalogue paths: each path leads to the package, or is refused.');
