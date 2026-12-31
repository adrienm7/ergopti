// tools/test/lib/lua-host-identity.cjs

/**
 * ==============================================================================
 * MODULE: Windows Lua Host Identity
 * DESCRIPTION:
 * Pins a committed Lua host of the Windows driver (its executable and identity
 * JSON beside the other vendored programs, built by the Windows build of both)
 * to the sources it claims: its source fingerprint is the pin's rule over the
 * committed host source, its archive and license digests are the pin's, and
 * its exe_sha256 is the file's. Before the executable is committed, the bundle
 * requires neither file, so a half-committed host (an identity without its
 * executable, or the reverse) fails here instead of on a user's computer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const repoPaths = require('../../lib/repo-paths.cjs');
const { PIN_PATH, sourceFingerprint } = require('../../build/linux/build-lua-export-host.cjs');

const sha256 = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');

/**
 * Checks one host.
 * @param {{name: string, source: string, title: string, absent: string}} host Its file name without extension, its
 *   C source, what it is called in a sentence, and what stands in for it while it is not committed.
 */
function checkLuaHost({ name, source, title, absent }) {
	const vendor = repoPaths.abs('ergoptia.windows', 'vendor');
	const identityFile = path.join(vendor, `${name}.json`);
	const exe = path.join(vendor, `${name}.exe`);
	const manifest = repoPaths.abs('tools.build', 'windows/windows_bundle_manifest.json');
	const pin = JSON.parse(fs.readFileSync(PIN_PATH, 'utf8'));
	// The names of the bundle's required files: a listed one that is absent fails the build.
	const required = new Set(
		JSON.parse(fs.readFileSync(manifest, 'utf8')).required.map((entry) =>
			path.posix.basename(entry.dest)
		)
	);
	const files = [`${name}.exe`, `${name}.json`];
	assert.equal(
		fs.existsSync(identityFile),
		fs.existsSync(exe),
		`the ${title} and its identity are committed together`
	);
	if (!fs.existsSync(identityFile)) {
		for (const file of files)
			assert(
				!required.has(`vendor/${file}`),
				`the bundle requires no ${file} before it is committed`
			);
		console.log(
			`[OK] ${title}: not committed yet; the bundle requires neither file and ${absent}.`
		);
		return;
	}
	const identity = JSON.parse(fs.readFileSync(identityFile, 'utf8'));
	assert.equal(identity.schema_version, 1);
	assert.equal(identity.lua_release, pin.lua_release, 'built from the pinned Lua release');
	assert.equal(identity.lua_archive_sha256, pin.sha256, 'built from the pinned archive');
	assert.equal(
		identity.source_fingerprint,
		sourceFingerprint(pin, source),
		'the committed executable was built from the committed host source: rebuild it'
	);
	assert.equal(
		identity.license_sha256,
		sha256(path.join(repoPaths.REPO_ROOT, repoPaths.expandData(pin.license_file)))
	);
	assert.equal(identity.exe_sha256, sha256(exe), 'the identity names the committed executable');
	assert.deepEqual(identity.imports, ['kernel32.dll'], 'a static-runtime, kernel32-only closure');
	for (const file of files) assert(required.has(file), `the bundle requires ${file}`);
	console.log(
		`[OK] ${title}: ${identity.lua_release}, fingerprint ${identity.source_fingerprint}.`
	);
}

module.exports = { checkLuaHost };
