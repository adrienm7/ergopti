// tools/test/tools-codegen/h-l/linux-native-runtime.test.cjs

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
const test = require('node:test');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { REPO, makeTree } = require('../helpers/script-tree-native.cjs');
const path = require('node:path');
const {
	SCRIPT,
	perManager,
	hex,
	fixture,
	changed,
	reversed,
	BAD_NAMES,
	REFUSALS,
	modules
} = require('../helpers/linux-native-runtime-fixture.cjs');
const {
	region,
	INPUTS,
	reader,
	EXPECTED_OUTPUTS
} = require('../helpers/linux-native-runtime-expected.cjs');
const gen = require(path.join(REPO, SCRIPT));

// ================================
// ================================
// ======= 1/ Refused Input =======
// ================================
// ================================

test('validate returns the very catalogue it accepted', () => {
	const data = fixture();
	assert.equal(gen.validate(data), data);
});

test('validate accepts the legal boundary spellings', () => {
	for (const mutate of [
		(d) => (d.archive_build_packages.apt = ['0a+_.-']),
		(d) => (d.archive_build_packages = perManager(() => null)),
		(d) => (d.libraries.x11.soname = 'libA_b-9.so.12'),
		(d) => (d.libraries.x11.packages.apt = 'A.b+c_d-e'),
		(d) => (d.libraries.x11.nix_package = 'a.b_c-D2'),
		(d) => (d.package_requirements.deb = ['x >= 1.0.3']),
		(d) => (d.network_runtime.source_luv_build_packages.dnf = null),
		(d) => (d.network_runtime.providers = perManager(() => null)),
		(d) => (d.optional_libraries.wayland_client = 'libw.a_b-1.so.10'),
		// Every digit is a legal SONAME version.
		(d) => (d.libraries.x11.soname = 'libx.so.5'),
		(d) => (d.optional_libraries.wayland_client = 'libw.so.5'),
		(d) => (d.network_runtime.libraries.gio = 'libg.so.5'),
		(d) => (d.network_runtime.pac_engine = 'libp.so.5')
	])
		assert.doesNotThrow(() => gen.validate(changed(mutate)), mutate.toString());
});

test('validate refuses every list of packages that could escape shell text', () => {
	const lists = [
		['archive_build_packages', 'apt', /source archive build package/],
		['network_runtime.source_luv_build_packages', 'dnf', /source luv build package/],
		['network_runtime.providers', 'apt', /native network provider/]
	];
	for (const [route, manager, message] of lists) {
		const at = (data) => route.split('.').reduce((node, key) => node[key], data);
		for (const bad of [[], 'gcc', {}, ['a', 'a'], ...BAD_NAMES.map((name) => ['ok', name])])
			assert.throws(
				() => gen.validate(changed((d) => (at(d)[manager] = bad))),
				{ name: 'TypeError', message },
				`${route} ${JSON.stringify(bad)}`
			);
	}
});

test('validate names what is wrong for every broken field', () => {
	for (const [message, mutate] of REFUSALS)
		assert.throws(
			() => gen.validate(changed(mutate)),
			{ name: 'TypeError', message },
			`${message} <- ${mutate}`
		);
});

test('every projection validates its input first', () => {
	const broken = changed((d) => (d.version = 2));
	for (const project of [
		() => gen.requirements(broken, 'deb'),
		() => gen.rpmRequirements(broken),
		() => gen.flatpakModules(broken),
		() => gen.render(broken, () => '')
	])
		assert.throws(project, /four ordered library identities/);
});

// ===============================
// ===============================
// ======= 2/ Requirements =======
// ===============================
// ===============================

test('requirements keeps the preserved names first and adds each native package once', () => {
	const data = fixture();
	assert.deepEqual(gen.requirements(data, 'deb'), [
		'base-deb',
		'tool (>= 1.2)',
		'xkb-apt',
		'xkbx-apt',
		'xx-apt',
		'xcb-apt'
	]);
	assert.deepEqual(gen.requirements(data, 'rpm'), [
		'base-rpm',
		'polkit',
		'udevrpm',
		'tool >= 2.0',
		'xkb-dnf',
		'xkbx-dnf',
		'xx-dnf',
		'xcb-dnf'
	]);
	assert.deepEqual(gen.requirements(data, 'arch'), [
		'base-arch',
		'glibc',
		'xkb-pacman',
		'xkbx-pacman',
		'xx-pacman',
		'xcb-pacman'
	]);
	// Nix has no private runtime: it takes the Nix names and libcrypto's package.
	assert.deepEqual(gen.requirements(data, 'nix_library_path'), [
		'nixbase',
		'openssl',
		'nixxkb',
		'xorg.libX11'
	]);
});

test('rpmRequirements pairs openSUSE names with Fedora names', () => {
	const data = changed((d) => {
		d.libraries.xkbcommon.packages.zypper = 'xkb-dnf';
	});
	assert.deepEqual(gen.rpmRequirements(data), [
		'base-rpm',
		'/usr/bin/pkexec',
		'(udev or udevrpm)',
		'tool >= 2.0',
		'xkb-dnf',
		'(xkbx-zypper or xkbx-dnf)',
		'(xx-zypper or xx-dnf)',
		'(xcb-zypper or xcb-dnf)'
	]);
	assert.equal(data.package_requirements.rpm_suse_alternatives.description, 'why');
});

test('flatpak modules are ordered so each one finds what it links', () => {
	assert.deepEqual(
		modules().map((m) => [m.name, m.buildsystem]),
		[
			['network-luv', 'cmake-ninja'],
			['network-schemas', 'meson'],
			['network-krb5', 'simple'],
			['network-curl', 'cmake-ninja'],
			['network-duktape', 'simple'],
			['network-libproxy', 'meson'],
			['network-gio-proxy', 'meson'],
			['owned-luafilesystem', 'simple'],
			['owned-luaposix', 'simple'],
			['owned-sqlite3', 'simple'],
			['owned-zstd', 'simple'],
			['owned-openssl', 'simple']
		]
	);
});

test('flatpak sources are pinned: archives by SHA-256, the others by commit', () => {
	const data = fixture();
	const sources = data.network_runtime.portable.flatpak_sources;
	const git = (name) => [{ type: 'git', url: sources[name].url, commit: sources[name].commit }];
	const tarball = (name) => [
		{
			type: 'archive',
			url: sources[name].url,
			sha256: sources[name].sha256,
			'disable-http-decompression': true
		}
	];
	assert.deepEqual(
		modules().map((m) => m.sources),
		[
			git('luv'),
			git('schemas'),
			git('krb5'),
			git('curl'),
			tarball('duktape'),
			git('libproxy'),
			git('glib_networking'),
			git('luafilesystem'),
			git('luaposix'),
			tarball('sqlite'),
			tarball('zstd'),
			tarball('openssl')
		]
	);
});

test('flatpak modules install into /app/lib with the reviewed options and checks', () => {
	const byName = Object.fromEntries(
		modules().map((module) => {
			const { name, sources, buildsystem, ...recipe } = module;
			return [name, recipe];
		})
	);
	assert.deepEqual(byName, require('../helpers/flatpak-recipes.cjs').RECIPES);
});

// ==============================
// ==============================
// ======= 3/ Projections =======
// ==============================
// ==============================

test('projectRegion replaces only the body of its one named region', () => {
	const source = 'a\n\t# BEGIN GENERATED X\nold\nolder\n\t# END GENERATED X\nb\n';
	assert.equal(
		gen.projectRegion(source, 'X', 'new $& $1'),
		'a\n\t# BEGIN GENERATED X\nnew $& $1\n\t# END GENERATED X\nb\n'
	);
});

test('projectRegion refuses a missing, doubled, renamed or unterminated region', () => {
	const region = '# BEGIN GENERATED X\n# END GENERATED X\n';
	for (const source of [
		'nothing\n',
		region + region,
		'# BEGIN GENERATED X\nbody\n',
		'# BEGIN GENERATED X\n# END GENERATED XY\n',
		'# BEGIN GENERATED XY\n# END GENERATED X\n',
		'echo # BEGIN GENERATED X\n# END GENERATED X\n'
	])
		assert.throws(
			() => gen.projectRegion(source, 'X', 'b'),
			{ message: 'Expected exactly one generated region: X.' },
			JSON.stringify(source)
		);
});

test('render projects the catalogue into every native consumer', () => {
	assert.deepEqual(gen.render(fixture(), reader(INPUTS)), EXPECTED_OUTPUTS);
});

test('the projected shell functions answer per package manager', () => {
	const install = gen.render(fixture(), reader(INPUTS))[
		`${repoPath('{ergoptia.linux}')}/install.sh`
	];
	const body = (label) =>
		install.split(`# BEGIN GENERATED ${label}\n`)[1].split(`# END GENERATED ${label}`)[0];
	const call = (label, script) =>
		spawnSync(bashExecutable(), ['-c', `${body(label)}\n${script}`], { encoding: 'utf8' });
	const provider = call('LINUX NETWORK PROVIDERS', '_network_runtime_packages apt');
	assert.equal(provider.stdout, 'prov-apt luv-apt\n');
	assert.equal(call('LINUX NETWORK PROVIDERS', '_network_runtime_packages dnf').status, 1);
	assert.equal(call('LINUX NETWORK PROVIDERS', '_network_runtime_packages nope').status, 1);
	assert.equal(
		call('LINUX ARCHIVE BUILD PACKAGES', '_native_output_build_packages nope').status,
		1
	);
});

test('render turns an unavailable digest repair provider into a refusal row', () => {
	const data = changed((d) => (d.archive_digest_runtime.package_alternatives.apt = null));
	const install = gen.render(data, reader(INPUTS))[`${repoPath('{ergoptia.linux}')}/install.sh`];
	assert.match(install, /^\t\tapt:libcrypto\.so\.3\) return 1 ;;$/m);
	assert.doesNotMatch(install, /_available_apt_runtime_package/);
});

test('render refuses a luv source that is not a repository on the shared GitHub host', () => {
	const cases = [
		['https://github.com/org/luv', reader(INPUTS)],
		['https://github.com/org/deep/luv.git', reader(INPUTS)],
		['https://github.com/org/luv.git/x', reader(INPUTS)],
		[
			'https://github.com/org/luv.git',
			reader({
				...INPUTS,
				[`${repoPath('{ergoptia.shared}')}/core/text/data/identifiers.json`]: JSON.stringify({
					hosts: { github: 'ghe.corp' }
				})
			})
		]
	];
	for (const [url, read] of cases) {
		const data = changed((d) => (d.network_runtime.portable.flatpak_sources.luv.url = url));
		assert.throws(() => gen.render(data, read), {
			message: new RegExp(`^The luv source ${url.replace(/[.]/g, '\\.')} is not a repository on `)
		});
	}
});

test('render rewrites the Depends field, not a field ending in the same word', () => {
	const inputs = {
		...INPUTS,
		[`${repoPath('{tools.build}')}/linux/build-linux-deb.sh`]: 'Pre-Depends: keep\nDepends: old\n'
	};
	assert.match(
		gen.render(fixture(), reader(inputs))[`${repoPath('{tools.build}')}/linux/build-linux-deb.sh`],
		/^Pre-Depends: keep\nDepends: base-deb, /
	);
});

test('render requires exactly one Debian Depends field', () => {
	for (const text of ['Package: x\n', 'Depends: a\nDepends: b\n', ' Depends: a\n'])
		assert.throws(
			() =>
				gen.render(
					fixture(),
					reader({ ...INPUTS, [`${repoPath('{tools.build}')}/linux/build-linux-deb.sh`]: text })
				),
			{ message: 'Expected exactly one Debian control dependency field.' }
		);
});

test('render holds the managed Python pin to the shared release', () => {
	const pinError = 'The Linux managed Python pin must name the shared managed Python release.';
	for (const mutate of [
		(d) => delete d.managed_python,
		(d) => (d.managed_python.extra = 1),
		(d) => delete d.managed_python.description,
		(d) => (d.managed_python.uv_release = '9.9.8'),
		(d) => (d.managed_python.version = '3.11.8'),
		(d) => (d.managed_python.build = '20990102'),
		(d) => delete d.managed_python.archives,
		(d) => (d.managed_python.archives = null),
		(d) => (d.managed_python.archives = reversed(d.managed_python.archives))
	])
		assert.throws(() => gen.render(changed(mutate), reader(INPUTS)), {
			name: 'TypeError',
			message: pinError
		});
	const archiveOf = (d) => d.managed_python.archives['aarch64-gnu'];
	for (const mutate of [
		(d) => (archiveOf(d).url = 'x'),
		(d) => delete archiveOf(d).bytes,
		(d) => (archiveOf(d).triple = 'x86_64-unknown-linux-gnu'),
		(d) => (archiveOf(d).sha256 = hex('a', 63)),
		(d) => (archiveOf(d).sha256 = `x${hex('a', 64)}`),
		(d) => (archiveOf(d).sha256 = `${hex('a', 64)}x`),
		(d) => (archiveOf(d).bytes = 1.5),
		(d) => (archiveOf(d).bytes = 0),
		(d) => (archiveOf(d).bytes = -1),
		(d) => (archiveOf(d).bytes = '22')
	])
		assert.throws(() => gen.render(changed(mutate), reader(INPUTS)), {
			name: 'TypeError',
			message: 'Invalid Linux managed Python archive aarch64-gnu.'
		});
});

// ==============================
// ==============================
// ======= 4/ Entry Point =======
// ==============================
// ==============================

test('running the generator rewrites every consumer, requiring it writes nothing', (t) => {
	const tree = makeTree(t, [SCRIPT]);
	const catalogue = `${repoPath('{ergoptia.shared}')}/core/network/data/linux_native_runtime.json`;
	assert.equal(gen.SOURCE, catalogue);
	tree.write(catalogue, JSON.stringify(fixture()));
	for (const [file, content] of Object.entries(INPUTS)) tree.write(file, content);

	const required = spawnSync(process.execPath, ['-e', `require('./${SCRIPT}')`], {
		cwd: tree.root,
		encoding: 'utf8'
	});
	assert.equal(required.status, 0, required.stderr);
	assert.ok(!tree.exists(gen.LUA_OUTPUT));

	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, 'Linux native runtime dependency projections regenerated.\n');
	for (const [file, content] of Object.entries(EXPECTED_OUTPUTS))
		assert.equal(tree.read(file), content, file);
});
