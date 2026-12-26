// tools/test/tools-codegen/h-l/linux-native-runtime-formats.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Native Runtime Requirements Per Format
 * DESCRIPTION:
 * Which formats ship the private runtime, what Nix alone adds, and refusals that
 * name the catalogue's fault before any projection reads it.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { REPO } = require('../helpers/script-tree-native.cjs');
const { SCRIPT, fixture, changed } = require('../helpers/linux-native-runtime-fixture.cjs');

const gen = require(path.join(REPO, SCRIPT));

test('Nix takes libcrypto from the digest runtime, not only from the preserved list', () => {
	const data = changed((d) => (d.package_requirements.nix_library_path = ['nixbase']));
	assert.deepEqual(gen.requirements(data, 'nix_library_path'), [
		'nixbase',
		'nixxkb',
		'xorg.libX11',
		'openssl'
	]);
});

test('a .rpm never asks the host for the network providers of its private runtime', () => {
	const data = changed((d) => (d.network_runtime.providers.dnf = ['prov-dnf']));
	for (const format of ['deb', 'rpm', 'arch'])
		assert.ok(!gen.requirements(data, format).some((name) => name.startsWith('prov-')), format);
});

test('a dlopen root split in two is not the OpenSSL3 root', () => {
	const soname = fixture().archive_digest_runtime.soname;
	const data = changed(
		(d) => (d.archive_digest_runtime.portable_dlopen_roots = [soname.slice(0, 4), soname.slice(4)])
	);
	assert.throws(() => gen.validate(data), {
		name: 'TypeError',
		message: 'Missing explicit portable OpenSSL3 dlopen root.'
	});
});

test('the RPM requirements name the catalogue fault instead of failing while reading it', () => {
	assert.throws(() => gen.rpmRequirements(changed((d) => delete d.libraries)), {
		name: 'TypeError',
		message: 'Linux runtime catalogue requires its four ordered library identities.'
	});
});
