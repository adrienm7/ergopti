// tools/test/test-windows-lua-host-identity.cjs

/**
 * ==============================================================================
 * MODULE: Windows Lua Host Identity Test
 * DESCRIPTION:
 * Pins the committed Lua host of the Windows driver (windows/vendor/lua_host.exe
 * and its identity JSON, built by build_windows_lua_export.ps1), which
 * runs the word engine and the export steps of the layout editor, to the sources
 * it claims: its source fingerprint is the pin's rule over the committed
 * lua_host.c, its archive and license digests are the pin's, and its exe_sha256
 * is the file's. A change of the source without a new executable fails here
 * instead of on a user's computer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const repoPaths = require('../lib/repo-paths.cjs');
const { PIN_PATH, sourceFingerprint } = require('../build/linux/build-lua-export-host.cjs');

const HOST = 'lua_host';
const sha256 = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
const VENDOR = repoPaths.abs('ergoptia.windows', 'vendor');
const vendored = (extension) => path.join(VENDOR, HOST + extension);

const pin = JSON.parse(fs.readFileSync(PIN_PATH, 'utf8'));
const identity = JSON.parse(fs.readFileSync(vendored('.json'), 'utf8'));
assert.equal(identity.schema_version, 1);
assert.equal(identity.lua_release, pin.lua_release, 'built from the pinned Lua release');
assert.equal(identity.lua_archive_sha256, pin.sha256, 'built from the pinned archive');
assert.equal(
	identity.source_fingerprint,
	sourceFingerprint(pin),
	'the committed executable was built from the committed host source: rebuild it'
);
assert.equal(
	identity.license_sha256,
	sha256(path.join(repoPaths.REPO_ROOT, repoPaths.expand(pin.license_file)))
);
assert.equal(
	identity.exe_sha256,
	sha256(vendored('.exe')),
	'the identity names the committed executable'
);
assert.deepEqual(identity.imports, ['kernel32.dll'], 'a static-runtime, kernel32-only closure');

// A listed file that is absent fails the build; one that is not listed ships nowhere.
const manifest = repoPaths.abs('tools.build', 'windows/windows_bundle_manifest.json');
const required = new Set(
	JSON.parse(fs.readFileSync(manifest, 'utf8')).required.map((entry) =>
		path.posix.basename(entry.dest)
	)
);
for (const extension of ['.exe', '.json'])
	assert(required.has(HOST + extension), `the bundle requires ${HOST}${extension}`);
console.log(
	`[OK] Windows Lua host: ${identity.lua_release}, fingerprint ${identity.source_fingerprint}.`
);
