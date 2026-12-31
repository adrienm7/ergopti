// tools/test/tools-codegen/helpers/linux-native-runtime-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Linux Native Runtime Codegen Behaviour Tests
 * DESCRIPTION:
 * The catalogue feeds package metadata, shell code and Lua strings, so every
 * refusal of validate() and the exact projected text are pinned from a small
 * fictional catalogue (never the committed one, which may change freely).
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const path = require('node:path');
const { REPO, makeTree } = require('./script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/network/codegen-linux-native-runtime.cjs`;

// ==================================
// ==================================
// ======= 1/ Fixture Catalogue =====
// ==================================
// ==================================

const MANAGERS = ['apt', 'dnf', 'zypper', 'pacman', 'xbps', 'apk'];

const perManager = (value) => Object.fromEntries(MANAGERS.map((m) => [m, value(m)]));

const hex = (char, length) => char.repeat(length);

const gitSource = (name, char) => ({
	url: `https://github.com/org/${name}.git`,
	commit: hex(char, 40)
});

const archive = (host, name, char) => ({
	url: `https://${host}/org/${name}.tar.gz`,
	sha256: hex(char, 64)
});

/** A complete, valid catalogue whose names all say where they come from. */
const library = (stem, nix) => ({
	soname: `lib${stem}.so.1`,
	packages: perManager((m) => `${stem}-${m}`),
	nix_package: nix
});

const FIXTURE_DATA = {
	version: 1,
	archive_build_packages: {
		apt: ['cc-apt', 'hdr-apt'],
		dnf: ['cc-dnf'],
		zypper: ['cc-zypper'],
		pacman: ['cc-pacman'],
		xbps: null,
		apk: ['cc-apk']
	},
	libraries: {
		xkbcommon: library('xkb', 'nixxkb'),
		xkbcommon_x11: library('xkbx', 'nixxkb'),
		x11: library('xx', 'xorg.libX11'),
		x11_xcb: library('xcb', 'xorg.libX11')
	},
	optional_libraries: { description: 'd', wayland_client: 'libwl.so.0', xfixes: 'libxf.so.3' },
	package_requirements: {
		deb: ['base-deb', 'tool (>= 1.2)'],
		rpm: ['base-rpm', 'polkit', 'udevrpm', 'tool >= 2.0'],
		arch: ['base-arch', 'glibc'],
		nix_library_path: ['nixbase', 'openssl'],
		rpm_suse_alternatives: { description: 'why', polkit: '/usr/bin/pkexec', udevrpm: 'udev' }
	},
	archive_digest_runtime: {
		soname: 'libcrypto.so.3',
		nix_package: 'openssl',
		deb_dependency_alternatives: ['libssl3t64', 'libssl3'],
		package_alternatives: {
			apt: ['libssl3t64', 'libssl3'],
			dnf: null,
			zypper: null,
			pacman: null,
			xbps: null,
			apk: null
		},
		portable_dlopen_roots: ['libcrypto.so.3']
	},
	network_runtime: {
		libraries: { gio: 'libgio.so.0', gobject: 'libgobj.so.0', glib: 'libglib.so.0' },
		proxy_schema: 'org.gnome.system.proxy',
		curl_package: 'curl',
		pac_engine: 'libduktape.so.207',
		providers: {
			apt: ['prov-apt', 'luv-apt'],
			dnf: null,
			zypper: ['prov-zypper'],
			pacman: ['prov-pacman'],
			xbps: null,
			apk: ['prov-apk']
		},
		source_luv_build_packages: {
			apt: null,
			dnf: ['git', 'gcc'],
			zypper: null,
			pacman: null,
			xbps: null,
			apk: null
		},
		portable: {
			system_ca_files: ['/etc/a.pem', '/etc/b_2/c-d.crt'],
			flatpak_sources: {
				luv: gitSource('luv', '1'),
				schemas: gitSource('schemas', '2'),
				krb5: gitSource('krb5', '3'),
				curl: gitSource('curl', '4'),
				duktape: archive('github.com', 'duktape', '5'),
				libproxy: gitSource('libproxy', '6'),
				glib_networking: gitSource('glibnet', '7'),
				luafilesystem: gitSource('lfs', '8'),
				luaposix: gitSource('luaposix', '9'),
				sqlite: archive('www.sqlite.org', 'sqlite', 'a'),
				zstd: archive('github.com', 'zstd', 'b'),
				openssl: archive('github.com', 'openssl', 'c'),
				luajit: gitSource('luajit', 'd')
			}
		}
	},
	managed_python: {
		description: 'd',
		uv_release: '9.9.9',
		version: '3.11.7',
		build: '20990101',
		archives: {
			'x86_64-gnu': { triple: 'x86_64-unknown-linux-gnu', sha256: hex('1', 64), bytes: 11 },
			'aarch64-gnu': { triple: 'aarch64-unknown-linux-gnu', sha256: hex('2', 64), bytes: 22 },
			'x86_64-musl': { triple: 'x86_64-unknown-linux-musl', sha256: hex('3', 64), bytes: 33 },
			'aarch64-musl': { triple: 'aarch64-unknown-linux-musl', sha256: hex('4', 64), bytes: 1 }
		}
	}
};

function fixture() {
	return structuredClone(FIXTURE_DATA);
}

/** Returns a fixture changed by one mutation. */
function changed(mutate) {
	const data = fixture();
	mutate(data);
	return data;
}

const reversed = (object) => Object.fromEntries(Object.entries(object).reverse());

const BAD_NAMES = ['', '-x', '.x', 'a b', 'a;rm', 'a"b', "a'b", 'a$b', 'a/b', 7, null];

const REFUSALS = [
	['Incomplete source archive build package mapping.', (d) => delete d.archive_build_packages],
	['Incomplete source archive build package mapping.', (d) => delete d.archive_build_packages.apk],
	[
		'Incomplete source archive build package mapping.',
		(d) => (d.archive_build_packages = reversed(d.archive_build_packages))
	],
	['Invalid source archive build package list.', (d) => (d.archive_build_packages.apt = [])],
	['Invalid source archive build package identity.', (d) => (d.archive_build_packages.apt = [''])],
	['Linux runtime catalogue requires its four ordered library identities.', (d) => (d.version = 2)],
	[
		'Linux runtime catalogue requires its four ordered library identities.',
		(d) => delete d.libraries
	],
	[
		'Linux runtime catalogue requires its four ordered library identities.',
		(d) => (d.libraries = reversed(d.libraries))
	],
	...[
		'xlib.so.1',
		'libx.so.1;',
		'libx.so',
		'libx.so.a',
		'libx.so.+',
		'lib.so.1',
		'libx.y.so.1',
		'alibx.so.1'
	].map((soname) => ['Invalid runtime SONAME for x11.', (d) => (d.libraries.x11.soname = soname)]),
	[
		'Incomplete native distribution package mapping for x11.',
		(d) => delete d.libraries.x11.packages
	],
	[
		'Incomplete native distribution package mapping for x11.',
		(d) => (d.libraries.x11.packages = reversed(d.libraries.x11.packages))
	],
	...BAD_NAMES.map((name) => [
		'Invalid native package for x11.',
		(d) => (d.libraries.x11.packages.apk = name)
	]),
	...['1pkg', 'a b', 'a;b', '', 'a+b'].map((name) => [
		'Invalid Nix native package for x11.',
		(d) => (d.libraries.x11.nix_package = name)
	]),
	...['deb', 'rpm', 'arch', 'nix_library_path'].flatMap((format) =>
		[undefined, [], 'xclip', ['a', 'a']].map((value) => [
			`Missing or duplicate preserved ${format} requirements.`,
			(d) => (d.package_requirements[format] = value)
		])
	),
	...['-a', 'a b', 'a (>= x)', 'a (> 1)', 'a >= ', 'a (>= 1) x', "a'", 7].map((value) => [
		'Invalid preserved deb requirement.',
		(d) => (d.package_requirements.deb = [value])
	]),
	['Missing or duplicate preserved deb requirements.', (d) => delete d.package_requirements],
	...[undefined, {}, { description: 3 }].map((value) => [
		'Missing reviewed openSUSE alternatives for the RPM requirements.',
		(d) => (d.package_requirements.rpm_suse_alternatives = value)
	]),
	[
		'openSUSE alternative for an unrequired RPM package ghost.',
		(d) => (d.package_requirements.rpm_suse_alternatives.ghost = 'x')
	],
	...[7, 'a b', '/usr/lib/x', '/usr/bin/', '/opt/usr/bin/x', '/usr/bin/x y', 'x)', '(x'].map(
		(value) => [
			'Invalid openSUSE alternative for polkit.',
			(d) => (d.package_requirements.rpm_suse_alternatives.polkit = value)
		]
	),
	...[
		(d) => delete d.archive_digest_runtime,
		(d) => (d.archive_digest_runtime.soname = 'libcrypto.so.1.1'),
		(d) => (d.archive_digest_runtime.nix_package = 'libressl')
	].map((mutate) => ['Missing or invalid OpenSSL3 digest runtime identity.', mutate]),
	...[undefined, 'libssl3t64,libssl3', ['libssl3', 'libssl3t64'], ['libssl3']].map((value) => [
		'Invalid ordered Debian OpenSSL3 alternatives.',
		(d) => (d.archive_digest_runtime.deb_dependency_alternatives = value)
	]),
	[
		'Incomplete digest runtime repair availability.',
		(d) => delete d.archive_digest_runtime.package_alternatives
	],
	...[
		(d) => (d.archive_digest_runtime.package_alternatives.dnf = ['libssl3t64', 'libssl3']),
		(d) => (d.archive_digest_runtime.package_alternatives.apt = ['libssl3']),
		(d) => (d.archive_digest_runtime.package_alternatives.apt = 'libssl3t64,libssl3')
	].map((mutate) => ['Unreviewed digest runtime repair provider.', mutate]),
	...[undefined, 'libcrypto.so.3', ['libssl.so.3'], []].map((value) => [
		'Missing explicit portable OpenSSL3 dlopen root.',
		(d) => (d.archive_digest_runtime.portable_dlopen_roots = value)
	]),
	...[
		(d) => delete d.optional_libraries,
		(d) => delete d.optional_libraries.description,
		(d) => (d.optional_libraries.extra = 'libx.so.1')
	].map((mutate) => ['Missing ordered optional native library identities.', mutate]),
	...[7, 'libwl.so.+', 'wl.so.0', 'libwl.so.0"', 'xlibwl.so.0', 'libwl.so'].map((value) => [
		'Invalid optional runtime SONAME for wayland_client.',
		(d) => (d.optional_libraries.wayland_client = value)
	]),
	['Incomplete source luv build package mapping.', (d) => delete d.network_runtime],
	[
		'Incomplete source luv build package mapping.',
		(d) => delete d.network_runtime.source_luv_build_packages.apk
	],
	...[
		(d) => delete d.network_runtime.libraries,
		(d) => (d.network_runtime.libraries = reversed(d.network_runtime.libraries))
	].map((mutate) => ['Missing ordered native network library identities.', mutate]),
	...[7, 'libgio.so.+', 'gio.so.0', 'libgio.so.0;', 'xlibgio.so.0', 'libgio.so'].map((value) => [
		'Invalid native network SONAME.',
		(d) => (d.network_runtime.libraries.glib = value)
	]),
	...[
		(d) => (d.network_runtime.proxy_schema = 'org.other'),
		(d) => (d.network_runtime.curl_package = 'wget')
	].map((mutate) => ['Invalid network schema or curl package identity.', mutate]),
	...[7, 'libd.so.+', 'duktape.so.1', 'libd.so.1 ', 'xlibd.so.1', 'libd.so'].map((value) => [
		'Invalid PAC engine SONAME.',
		(d) => (d.network_runtime.pac_engine = value)
	]),
	['Incomplete explicit network provider availability.', (d) => delete d.network_runtime.providers],
	...[
		(d) => delete d.network_runtime.portable,
		(d) => (d.network_runtime.portable.gio_modules = [])
	].map((mutate) => ['The portable runtime bundles no GIO module.', mutate]),
	...[
		undefined,
		[],
		'/etc/a.pem',
		['/a', '/a'],
		[7],
		['etc/a.pem'],
		['/etc/a b'],
		['/etc/a"'],
		['/etc/../a']
	].map((value) => [
		'Invalid recipient system trust candidates.',
		(d) => (d.network_runtime.portable.system_ca_files = value)
	]),
	...[
		(d) => delete d.network_runtime.portable.flatpak_sources,
		(d) => delete d.network_runtime.portable.flatpak_sources.luajit
	].map((mutate) => ['Incomplete portable native source inventory.', mutate]),
	...[
		['luv', 'http://github.com/org/luv.git'],
		['luv', 'https://gitlab.com/org/luv.git'],
		['luv', 'https://githubXcom/org/luv.git'],
		['luv', 'https://github.com/org'],
		['luv', 'https://github.com/org/luv.git?x=1'],
		['luv', 'https://github.com/org/../luv.git'],
		['luv', ' https://github.com/org/luv.git'],
		['sqlite', 'https://github.com/org/sqlite.zip'],
		['sqlite', 'https://wwwXsqliteXorg/2024/x.zip']
	].map(([name, url]) => [
		'Invalid portable native source identity.',
		(d) => (d.network_runtime.portable.flatpak_sources[name].url = url)
	]),
	...['duktape', 'sqlite', 'zstd', 'openssl'].flatMap((name) =>
		[hex('a', 40), hex('a', 65), `x${hex('a', 64)}`, hex('A', 64)].map((sha256) => [
			'Unpinned portable native source.',
			(d) => (d.network_runtime.portable.flatpak_sources[name].sha256 = sha256)
		])
	),
	...[hex('a', 39), hex('a', 41), `x${hex('a', 40)}`, 'main'].map((commit) => [
		'Unpinned portable native source.',
		(d) => (d.network_runtime.portable.flatpak_sources.luv.commit = commit)
	])
];

// ==================================
// ==================================
// ======= 2/ Flatpak Modules =======
// ==================================
// ==================================

/**
 * The one-line YAML items, parsed back into module objects. A fresh instance of
 * the generator per call: flatpakModules grows the LUV_CMAKE_OPTIONS constant of
 * its own module on every call, which would make these tests order dependent.
 */
function modules() {
	const file = path.join(REPO, SCRIPT);
	delete require.cache[file];
	const text = require(file).flatpakModules(fixture());
	assert.ok(text.endsWith('\n'));
	return text
		.slice(0, -1)
		.split('\n')
		.map((line) => {
			assert.ok(line.startsWith('  - {'), line);
			return JSON.parse(line.slice(4));
		});
}

module.exports = {
	MANAGERS,
	SCRIPT,
	perManager,
	hex,
	fixture,
	changed,
	reversed,
	BAD_NAMES,
	REFUSALS,
	modules
};
