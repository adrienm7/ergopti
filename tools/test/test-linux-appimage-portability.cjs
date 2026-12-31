// tools/test/test-linux-appimage-portability.cjs

/**
 * ==============================================================================
 * MODULE: Linux AppImage Portability
 * DESCRIPTION:
 * Pins what the AppImage catalogue test checks: every bundled ELF file loads on
 * the oldest supported Ubuntu LTS, the image is built and launched on it, and
 * its asset name carries no "linux".
 *
 * FEATURES & RATIONALE:
 * 1. Built on ubuntu-latest, the bundled luajit needed GLIBC_2.38 and died on
 *    Ubuntu 22.04 (glibc 2.35) before any tray icon appeared. The ceiling check
 *    must refuse that exact readelf output and admit 2.35.
 * 2. The build and the launch run in the container the check names, so moving
 *    the build back onto the runner fails here, not in the catalogue.
 * 3. The catalogue warns on a name containing "linux": one name, everywhere
 *    the release, its notes and the website refer to it.
 * 4. The catalogue's runner has GTK 3 and an XEmbed tray but no libayatana:
 *    the image bundles the tray library without GTK, and the smoke replays the
 *    catalogue's stalonetray check on a host without libayatana. The
 *    distribution sweep uses trayer where an image has no stalonetray.
 * 5. A musl system or an older glibc is refused in words by a plain-sh AppRun
 *    preflight, before the loader fails or bash is needed.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { matching } = require('../lib/path_pattern.cjs');
const { fillCatalogue } = require('../lib/product/products.cjs');
const { LOCALE_COUNT } = require('../lib/text/locale-set.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const Ceiling = require('../build/linux/check-elf-glibc-ceiling.cjs');
const { escapeRegExp } = require('../lib/text/text-escape.cjs');

const APPIMAGE_ASSET = 'Ergoptia-x86_64.AppImage';
let passed = 0;

function read(relative) {
	return readSpelled(path.join(ROOT, relative));
}

// readelf --version-info --wide of the v1.0.1 luajit, reduced to its needs.
const LUAJIT_NOBLE = [
	"Version symbols section '.gnu.version' contains 3 entries:",
	'  000:   0 (*local*)       2 (GLIBC_2.2.5)   3 (GLIBC_2.38)',
	'',
	"Version needs section '.gnu.version_r' contains 2 entries:",
	' Addr: 0x0000000000001a10  Offset: 0x001a10  Link: 7 (.dynstr)',
	'  000000: Version: 1  File: libm.so.6  Cnt: 2',
	'  0x0010:   Name: GLIBC_2.29  Flags: none  Version: 5',
	'  0x0020:   Name: GLIBC_2.2.5  Flags: none  Version: 4',
	'  0x0030: Version: 1  File: libc.so.6  Cnt: 2',
	'  0x0040:   Name: GLIBC_2.38  Flags: none  Version: 3',
	'  0x0050:   Name: GLIBC_2.34  Flags: none  Version: 2',
	''
].join('\n');

assert.deepEqual(Ceiling.parseVersionNeeds(LUAJIT_NOBLE), [
	{ file: 'libm.so.6', name: 'GLIBC_2.29' },
	{ file: 'libm.so.6', name: 'GLIBC_2.2.5' },
	{ file: 'libc.so.6', name: 'GLIBC_2.38' },
	{ file: 'libc.so.6', name: 'GLIBC_2.34' }
]);
assert.deepEqual(Ceiling.parseVersionNeeds('There are no version information sections.\n'), []);
passed++;

assert.equal(Ceiling.GLIBC_CEILING, '2.35');
for (const [name, exceeds] of [
	['GLIBC_2.38', true],
	['GLIBC_2.36', true],
	['GLIBC_3.0', true],
	['GLIBC_PRIVATE', true],
	['GLIBC_ABI_DT_RELR', true],
	['GLIBC_ABI_UNKNOWN', true],
	['GLIBC_2.35', false],
	['GLIBC_2.34', false],
	['GLIBC_2.2.5', false],
	['GLIBC_2.3.4', false],
	['GCC_7.0.0', false],
	['OPENSSL_3.2.0', false]
]) {
	assert.equal(Ceiling.exceedsCeiling(name), exceeds, name);
}
passed++;

// A tree: the v1.0.1 luajit, one admissible library, a non-ELF script and a
// symbolic link that must not be followed out of the tree.
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-glibc-ceiling-'));
try {
	const elf = Buffer.concat([Buffer.from([0x7f, 0x45, 0x4c, 0x46]), Buffer.alloc(16)]);
	fs.mkdirSync(path.join(scratch, 'usr/bin'), { recursive: true });
	fs.mkdirSync(path.join(scratch, 'usr/lib'), { recursive: true });
	fs.writeFileSync(path.join(scratch, 'usr/bin/luajit'), elf);
	fs.writeFileSync(path.join(scratch, 'usr/lib/libuv.so.1'), elf);
	fs.writeFileSync(path.join(scratch, 'AppRun'), '#!/bin/bash\n');
	const outputs = {
		luajit: LUAJIT_NOBLE,
		'libuv.so.1': LUAJIT_NOBLE.replaceAll('GLIBC_2.38', 'GLIBC_2.32')
	};
	const reads = [];
	const readVersions = (file) => {
		reads.push(path.basename(file));
		return outputs[path.basename(file)];
	};
	const result = Ceiling.checkTree([scratch], readVersions);
	assert.deepEqual(reads.sort(), ['libuv.so.1', 'luajit'], 'only ELF files are read');
	assert.equal(result.checked.length, 2);
	assert.deepEqual(
		result.violations.map((violation) => [path.basename(violation.path), violation.name]),
		[['luajit', 'GLIBC_2.38']]
	);
	outputs.luajit = LUAJIT_NOBLE.replaceAll('GLIBC_2.38', 'GLIBC_2.35');
	assert.deepEqual(Ceiling.checkTree([scratch], readVersions).violations, []);
	const empty = path.join(scratch, 'empty');
	fs.mkdirSync(empty);
	assert.equal(Ceiling.checkTree([empty], readVersions).checked.length, 0);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}
passed++;

// 1b. The image uses the recipient's glibc AND loader: an executable must ask for
// the standard loader, and no copy of the C library or its loader may be staged.
{
	assert.equal(Ceiling.STANDARD_INTERPRETER, '/lib64/ld-linux-x86-64.so.2');
	assert.equal(
		Ceiling.parseInterpreter(
			'      [Requesting program interpreter: /nix/store/abc-glibc/lib/ld-linux-x86-64.so.2]'
		),
		'/nix/store/abc-glibc/lib/ld-linux-x86-64.so.2'
	);
	assert.equal(Ceiling.parseInterpreter('There is no dynamic section in this file.'), null);
	assert.equal(
		Ceiling.parseInterpreter(
			'      [Requesting program interpreter: /lib64/ld-linux-x86-64.so.2 bad]'
		),
		'/lib64/ld-linux-x86-64.so.2 bad',
		'the complete interpreter is compared, including spaces'
	);
	assert.equal(
		Ceiling.parseInterpreter('  [Requesting program interpreter: /lib64/ld-linux-x86-64.so.2]bad]'),
		'/lib64/ld-linux-x86-64.so.2]bad'
	);
	assert.throws(
		() =>
			Ceiling.parseInterpreter(
				'  [Requesting program interpreter: /lib64/ld-linux-x86-64.so.2\nbad]'
			),
		/unreadable program interpreter/
	);
	for (const name of [
		'libc.so.6',
		'libm.so.6',
		'libpthread.so.0',
		'ld-linux-x86-64.so.2',
		'libnss_dns.so.2',
		'ld-musl-x86_64.so.1'
	]) {
		assert.ok(Ceiling.isHostLibcFile(name), `${name} is the recipient's, never staged`);
	}
	for (const name of [
		'libluv.so.1',
		'libcurl.so.4',
		'libayatana-appindicator3.so.1',
		'libcrypt.so.1'
	]) {
		assert.ok(!Ceiling.isHostLibcFile(name), `${name} may be staged`);
	}
	const tree = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-loader-'));
	try {
		const elf = Buffer.concat([Buffer.from([0x7f, 0x45, 0x4c, 0x46]), Buffer.alloc(16)]);
		fs.mkdirSync(path.join(tree, 'usr/bin'), { recursive: true });
		fs.mkdirSync(path.join(tree, 'usr/lib'), { recursive: true });
		fs.writeFileSync(path.join(tree, 'usr/bin/luajit'), elf);
		fs.writeFileSync(path.join(tree, 'usr/bin/helper'), elf);
		fs.writeFileSync(path.join(tree, 'usr/lib/libluv.so.1'), elf);
		const noNeeds = () => '';
		const loaders = {
			luajit: Ceiling.STANDARD_INTERPRETER,
			helper: '/lib/ld-musl-x86_64.so.1',
			'libluv.so.1': null
		};
		const readInterpreter = (file) => loaders[path.basename(file)];
		let result = Ceiling.checkTree([tree], noNeeds, readInterpreter);
		assert.deepEqual(
			result.loaders.map((loader) => [path.basename(loader.path), loader.interpreter]),
			[['helper', '/lib/ld-musl-x86_64.so.1']],
			'a musl loader is refused, a library without one is not'
		);
		loaders.helper = '/nix/store/xyz/lib/ld-linux-x86-64.so.2';
		assert.equal(
			Ceiling.checkTree([tree], noNeeds, readInterpreter).loaders.length,
			1,
			'a Nix loader is refused'
		);
		loaders.helper = Ceiling.STANDARD_INTERPRETER;
		result = Ceiling.checkTree([tree], noNeeds, readInterpreter);
		assert.deepEqual([result.loaders, result.bundledLibc], [[], []]);
		assert.equal(
			Ceiling.checkTree([tree], noNeeds).loaders.length,
			0,
			'the loader is only read when asked'
		);
		fs.writeFileSync(path.join(tree, 'usr/lib/libc.so.6'), elf);
		fs.writeFileSync(path.join(tree, 'usr/lib/ld-linux-x86-64.so.2'), elf);
		assert.deepEqual(
			Ceiling.checkTree([tree], noNeeds, readInterpreter).bundledLibc.map((file) =>
				path.basename(file)
			),
			['ld-linux-x86-64.so.2', 'libc.so.6'],
			'a staged C library or loader is refused'
		);
		fs.unlinkSync(path.join(tree, 'usr/lib/libc.so.6'));
		fs.unlinkSync(path.join(tree, 'usr/lib/ld-linux-x86-64.so.2'));
		fs.symlinkSync('libluv.so.1', path.join(tree, 'usr/lib/libc.so.6'));
		fs.symlinkSync('missing-target', path.join(tree, 'usr/lib/ld-linux-x86-64.so.2'));
		assert.deepEqual(
			Ceiling.checkTree([tree], noNeeds, readInterpreter).bundledLibc.map((file) =>
				path.basename(file)
			),
			['ld-linux-x86-64.so.2', 'libc.so.6'],
			'recipient library aliases are refused without following their targets'
		);
	} finally {
		fs.rmSync(tree, { recursive: true, force: true });
	}
	// The plain statement a user reads: the minimum glibc and the musl refusal, in the
	// docs and in the locale text AppRun prints.
	const readme = read(repoPaths.expand('{ergoptia.linux}/README.md'));
	assert.ok(
		readme.includes(`**glibc ${Ceiling.GLIBC_CEILING} or newer**`),
		'the README states the minimum glibc'
	);
	assert.ok(
		/\*\*musl\*\*[\s\S]{0,200}cannot run programs built for\s+glibc/.test(readme),
		'the README says musl hosts cannot run it'
	);
	const english = fillCatalogue(JSON.parse(read(repoPaths.rel('i18n', 'data/locales/en.json'))));
	assert.match(english['startup.linux_appimage_musl_body'], /musl/i);
	assert.match(english['startup.linux_appimage_musl_body'], /cannot|can't|not/i);
}
passed++;

// The packager refuses its own image, and CI builds and launches it in the
// container of the ceiling's LTS.
const builder = read(repoPaths.expand('{tools.build}/linux/appimage/build-linux-appimage.sh'));
/** The AppRun the packager writes. */
function appRunSourceOf(text) {
	const start = 'cat > "$APPDIR/AppRun" << \'APPRUN_EOF\'\n';
	return text.slice(text.indexOf(start) + start.length, text.indexOf('\nAPPRUN_EOF\n') + 1);
}
assert.match(builder, /\nnode "\$SCRIPT_DIR\/\.\.\/check-elf-glibc-ceiling\.cjs" "\$APPDIR"\n/);
assert.ok(
	builder.indexOf('check-elf-glibc-ceiling.cjs" "$APPDIR"') <
		builder.indexOf('ARCH="$ARCH" appimagetool'),
	'the ceiling is checked before the image is packaged'
);
const stager = read(
	repoPaths.expand('{tools.build}/linux/network-runtime/stage-linux-network-runtime.py')
);
for (const library of ['libglib-2.0.so.0', 'libgio-2.0.so.0', 'libstdc++.so.6']) {
	assert.ok(stager.includes(`"${library}"`), `${library} is left to the recipient`);
}
// v1.0.3 exited in the catalogue with "libayatana-appindicator3 is missing":
// its runner has GTK 3 and an XEmbed tray but no libayatana. The image carries
// the tray library and its non-GTK dependencies, never GTK itself.
const trayList = stager.slice(
	stager.indexOf('TRAY_LIBRARIES = frozenset('),
	stager.indexOf('\n)\n', stager.indexOf('TRAY_LIBRARIES = frozenset('))
);
assert.ok(stager.includes('TRAY_ROOT = "libayatana-appindicator3.so.1"'));
for (const library of [
	'libayatana-indicator3.so.7',
	'libayatana-ido3-0.4.so.0',
	'libdbusmenu-glib.so.4',
	'libdbusmenu-gtk3.so.4'
]) {
	assert.ok(trayList.includes(`"${library}"`), `${library} is bundled with the tray`);
}
assert.ok(
	!/gtk-3|gdk-3|cairo|pango/.test(trayList.replace('dbusmenu-gtk3', '')),
	"GTK stays the recipient's"
);
// They link the recipient's GTK 3, so they are only a fallback: outside the lib/
// every staged file searches, behind the recipient's own libayatana.
assert.match(
	stager,
	/for name, source in sorted\(tray_sources\(\)\.items\(\)\):\n\s+copy_unique\(source, prefix \/ TRAY_LIBRARY_DIRECTORY \/ name, owners\)/
);
assert.ok(stager.includes('TRAY_LIBRARY_DIRECTORY = "lib/tray"'));
assert.ok(stager.includes('search = "$ORIGIN"'), 'the fallback tray libraries find each other');
const container = read(repoPaths.expand('{tools.build}/linux/appimage/appimage-oldest-lts.sh'));
const containerBuildBody = container.slice(
	container.indexOf('container_build() {'),
	container.indexOf('container_smoke() {')
);
// The prefix's libraries once reached every host program through LD_LIBRARY_PATH:
// the build host's readline there killed bash 5.3 on Arch before the daemon
// started. Each staged file now carries a RUNPATH the build container must be
// able to write, and sqlite3 alone reaches the readline directory.
assert.match(stager, /SQLITE3_ONLY_LIBRARIES = frozenset\(\{"libreadline\.so\.8"\}\)/);
assert.match(
	stager,
	/search = "\$ORIGIN\/\.\.\/" \+ SQLITE3_LIBRARY_DIRECTORY \+ ":" \+ search/,
	'sqlite3 alone reaches its library directory'
);
assert.ok(/\bpatchelf\b/.test(containerBuildBody), 'the build container carries patchelf');
assert.doesNotMatch(
	read(repoPaths.expand('{tools.build}/linux/templates/linux-portable-runtime-env.sh')).replace(
		/^\s*#.*$/gm,
		''
	),
	/LD_LIBRARY_PATH/,
	'the launch environment reaches host programs and names no library directory'
);
assert.doesNotMatch(
	read(repoPaths.expand('{ergoptia.linux}/install.sh')),
	/LD_LIBRARY_PATH/,
	'the installer has no library path of its own to keep from apt, dnf or pkexec'
);
const containerSmokeBody = container.slice(
	container.indexOf('container_smoke() {'),
	container.indexOf('user_smoke() {')
);
assert.ok(
	containerBuildBody.includes('libayatana-appindicator3-1'),
	'the build host has the tray library'
);
assert.ok(
	!/apt_install[^\n]*(\\\n[^\n]*)*libayatana/.test(containerSmokeBody),
	'the smoke host lacks libayatana, as the catalogue does'
);
assert.ok(containerSmokeBody.includes('libgtk-3-0 stalonetray x11-utils'));
// Ubuntu 22.04's lua-posix 33.4 is one monolithic posix.so, which the stager's
// split-layout check refuses ("Native network packaging refused: ..."): the build
// container compiles luaposix from the manifest's pin and installs no lua-posix.
assert.ok(
	!/apt_install[^\n]*(\\\n[^\n]*)*\blua-posix\b/.test(containerBuildBody),
	"the build host's monolithic lua-posix is never staged"
);
assert.ok(
	containerBuildBody.includes('\tbuild_owned_luaposix\n'),
	'the build compiles the pinned luaposix'
);
const ownedLuaposix = container.slice(
	container.indexOf('build_owned_luaposix() {'),
	container.indexOf('container_build() {')
);
assert.match(
	ownedLuaposix,
	/\["flatpak_sources"\]\["luaposix"\]/,
	"the pin is the runtime manifest's"
);
assert.match(
	ownedLuaposix,
	/rev-parse HEAD\)" = "\$commit"/,
	'the checked-out commit is the pinned one'
);
assert.match(ownedLuaposix, /test -f "\$prefix\/lib\/lua\/5\.1\/posix\/sys\/stat\.so"/);
assert.match(ownedLuaposix, /export LUA_CPATH="\$prefix\/lib\/lua\/5\.1\/\?\.so;;"/);
// The AppImage left lgi to the recipient, and Arch's generic lua-lgi is a Lua 5.4
// build: the windows stayed closed (field report, 2026-11-25). The image carries
// an lgi built for LuaJIT from the shared pin, and the GLib and freedesktop
// typelibs GTK's typelib names, behind the recipient's typelib directories.
assert.ok(containerBuildBody.includes('\tbuild_owned_lgi\n'), 'the build compiles the pinned lgi');
const ownedLgi = container.slice(
	container.indexOf('build_owned_lgi() {'),
	container.indexOf('container_build() {')
);
assert.match(ownedLgi, /native_pin lgi revision/, 'the lgi pin is the shared one');
assert.match(ownedLgi, /rev-parse HEAD\)" = "\$commit"/, 'the checked-out lgi is the pinned one');
assert.match(
	ownedLgi,
	/LUA_CFLAGS=-I\/usr\/include\/luajit-2\.1/,
	'lgi is built for the LuaJIT ABI'
);
assert.ok(
	!/apt_install[^\n]*(\\\n[^\n]*)*\blua-lgi\b/.test(containerBuildBody),
	"the release's lua-lgi 0.9.2, older than GLib 2.80, is never staged"
);
assert.match(
	JSON.parse(read(repoPaths.expand('{tools.build}/macos/native-source-pins.json'))).lgi.revision,
	/^[0-9a-f]{40}$/
);
// The release's lua-luv 1.36.0-0 keyed a directory handle by its address: a
// closed handle collected after the next fs_opendir reused that address freed
// the live directory twice (glibc abort at boot, CI run 47882699395). The
// private runtime carries the pinned luv 1.44.2 instead, and the stager refuses
// any luv that still aborts on that reuse.
assert.ok(
	containerBuildBody.includes('\tbuild_owned_luaposix\n\tbuild_owned_luv\n\tbuild_owned_lgi\n'),
	'the build compiles the pinned luv after luaposix, which resets LUA_CPATH'
);
const ownedLuv = container.slice(
	container.indexOf('build_owned_luv() {'),
	container.indexOf('build_owned_lgi() {')
);
assert.match(ownedLuv, /native_pin luv revision/, 'the luv pin is the shared one');
assert.match(ownedLuv, /rev-parse HEAD\)" = "\$commit"/, 'the checked-out luv is the pinned one');
assert.match(ownedLuv, /-DWITH_LUA_ENGINE=LuaJIT/, 'luv is built for the LuaJIT ABI');
assert.match(ownedLuv, /export LUA_CPATH="\$prefix\/lib\/lua\/5\.1\/\?\.so;\$LUA_CPATH"/);
assert.ok(
	!/apt_install[^\n]*(\\\n[^\n]*)*\blua-luv\b/.test(containerBuildBody),
	"the release's lua-luv 1.36.0-0 is never staged"
);
assert.match(stager, /run\(\[luajit, "-e", LUV_DIRECTORY_REUSE_PROBE\]\)/, 'the stager probes luv');
assert.match(
	stager,
	/uv\.fs_closedir\(first\)[\s\S]*collectgarbage\(\)[\s\S]*uv\.fs_closedir\(second\)/
);
assert.match(
	stager,
	/lua_modules \+= stage_lgi\(binaries\[0\], prefix, owners\)/,
	'the stager stages lgi'
);
{
	// The native qualification runs this stager on the runner (E2E updater shard):
	// without lua-lgi and the introspection packages its LuaJIT lgi admission
	// refused, and the shard failed on "Native packaging command refused: luajit"
	// (2026-11-25).
	const ciLinux = read(repoPaths.expand('{github.workflows}/ci-linux.yml'));
	const start = ciLinux.indexOf('- name: Install portable network staging prerequisites');
	assert.ok(start >= 0, 'the updater shard installs the staging prerequisites');
	const step = ciLinux.slice(start, ciLinux.indexOf('\n      - name:', start));
	for (const pkg of [
		'lua-lgi',
		'libgirepository1.0-dev',
		'gir1.2-glib-2.0',
		'gir1.2-girepository-2.0',
		'gir1.2-freedesktop'
	])
		assert.match(
			step,
			new RegExp(`\\s${escapeRegExp(pkg)}(\\s|$)`),
			`the staging runner installs ${pkg}`
		);
}
for (const typelib of [
	'GLib-2.0',
	'GObject-2.0',
	'Gio-2.0',
	'cairo-1.0',
	'xlib-2.0',
	'freetype2-2.0'
])
	assert.ok(stager.includes(`"${typelib}.typelib"`), `the image carries the ${typelib} typelib`);
assert.ok(
	stager.includes('GI_TYPELIB_PATH="$2/lib/girepository-1.0" "$2/bin/luajit"'),
	'the build admits lgi with the bundled typelibs alone'
);
{
	const template = read(
		repoPaths.expand('{tools.build}/linux/templates/linux-portable-runtime-env.sh')
	);
	const line = template.split('\n').find((entry) => entry.startsWith('export GI_TYPELIB_PATH='));
	assert.ok(line, 'the launch environment names the typelib search');
	const order = [
		'/usr/lib64/girepository-1.0',
		'/usr/lib/girepository-1.0',
		'$ERGOPTI_PACKAGE_PREFIX/lib/girepository-1.0'
	];
	const positions = order.map((entry) => line.indexOf(entry));
	assert.ok(
		positions.every((at) => at > 0),
		'every typelib directory is searched'
	);
	assert.ok(
		positions[0] < positions[1] && positions[1] < positions[2],
		"the recipient's typelibs come before the image's fallback"
	);
	assert.ok(template.includes('"$ERGOPTI_PACKAGE_PREFIX/lib/lua/5.1/lgi/corelgilua51.so"'));
}
passed++;
assert.ok(
	container.includes(
		'env -u DBUS_SESSION_BUS_ADDRESS xvfb-run -a bash "$SELF" xembed-in-display "$appimage"'
	),
	"the catalogue's XEmbed tray check runs without a session bus"
);
assert.ok(container.includes("grep -E '^ +0x' | grep -v ' 1x1+'"), 'an icon docked in stalonetray');
assert.ok(
	containerSmokeBody.includes('x11-utils xdotool'),
	'the smoke clicks the icon as the catalogue does'
);
assert.ok(
	container.includes('Map State: IsViewable'),
	'the no-keyboard status window the catalogue screenshots is on screen (its title match runs below)'
);
assert.ok(
	/for button in 1 3; do\n\t\txdotool mousemove [^\n]* click "\$button"\n\t\tif ! wait_for_menu_popups 1; then/.test(
		container
	),
	'a left and a right click on the docked icon each map the tray menu'
);
assert.ok(
	container.includes("grep -q 'Override Redirect State: yes'"),
	'a menu is an override-redirect popup'
);
assert.ok(container.includes(`\nOLDEST_LTS_IMAGE="${Ceiling.OLDEST_LTS_IMAGE}"\n`));
assert.ok(
	container.includes(
		repoPaths.expand('\n\tbash {tools.build}/linux/appimage/build-linux-appimage.sh\n')
	)
);
assert.ok(container.includes('unshare --net -- runuser -u "$SMOKE_USER"'), 'launched offline');
assert.ok(
	container.includes('xvfb-run -a "$appimage"'),
	'launched with no arguments, as a desktop does'
);
assert.ok(container.includes('runuser -u "$SMOKE_USER"'), 'launched outside the input group');
const workflow = read(repoPaths.expand('{github.workflows}/ci-linux.yml'));
// The package job builds through the shared Linux build action (c05264e217).
const packageJob = read(repoPaths.expand('{github}/actions/build-linux/action.yml'));
const containerBuild = packageJob.indexOf(
	repoPaths.expand('run: bash {tools.build}/linux/appimage/appimage-oldest-lts.sh build\n')
);
assert.ok(
	containerBuild >
		packageJob.indexOf(repoPaths.expand('run: bash {tools.build}/linux/build-linux-driver.sh\n'))
);
assert.ok(
	containerBuild <
		packageJob.indexOf(
			repoPaths.expand(
				'run: bash {tools.build}/linux/build-linux-bundle-archive.sh "$LINUX_BUNDLE_ASSET"'
			)
		) &&
		containerBuild <
			packageJob.indexOf(repoPaths.expand('bash {tools.build}/linux/build-linux-deb.sh')),
	'every package is made from the bundle after its native backend is rebuilt'
);
assert.ok(
	!matching`\n\s+bash {tools.build}/linux/appimage/build-linux-appimage\.sh\n`.test(packageJob),
	'the AppImage is never built on the runner itself'
);
const installJob = workflow.slice(workflow.indexOf('\n  install-linux:\n'));
assert.ok(
	installJob.includes(
		repoPaths.expand('node {tools.build}/linux/check-elf-glibc-ceiling.cjs squashfs-root pkg')
	)
);
assert.ok(
	installJob.includes(
		repoPaths.expand(
			'run: bash {tools.build}/linux/appimage/appimage-oldest-lts.sh smoke "$(find pkg'
		)
	)
);
passed++;

// A machine without a CA bundle still starts the app: the environment used to
// return 1 there, and an offline sandbox without /etc/ssl never showed its tray.
const environment = read(
	repoPaths.expand('{tools.build}/linux/templates/linux-portable-runtime-env.sh')
);
const missingTrust = environment.slice(
	environment.indexOf('if [ "$ERGOPTI_SYSTEM_CA_FOUND" != true ]; then')
);
assert.ok(missingTrust.length < environment.length, 'the missing-bundle branch exists');
assert.ok(
	!/\b(return|exit)\b/.test(missingTrust.slice(0, missingTrust.indexOf('\n  fi\n'))),
	'a missing CA bundle must not stop the launch'
);
if (process.platform === 'linux') {
	const { spawnSync } = require('node:child_process');
	const { bashExecutable } = require('../lib/host/git-bash.cjs');
	const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-no-trust-'));
	try {
		const prefix = path.join(sandbox, 'usr');
		for (const name of [
			'bin/luajit',
			'bin/curl',
			'bin/sqlite3',
			'bin/openssl',
			'bin/zstd',
			'lib/lua/5.1/luv.so',
			'lib/lua/5.1/lfs.so',
			'lib/lua/5.1/posix/sys/stat.so',
			'share/lua/5.1/posix/init.lua',
			'lib/lua/5.1/lgi/corelgilua51.so',
			'share/lua/5.1/lgi.lua',
			'lib/girepository-1.0/GObject-2.0.typelib',
			'lib/gio/modules/libgiolibproxy.so',
			'share/glib-2.0/schemas/gschemas.compiled'
		]) {
			fs.mkdirSync(path.dirname(path.join(prefix, name)), { recursive: true });
			fs.writeFileSync(path.join(prefix, name), 'existence fixture, never executed');
		}
		const script = path.join(sandbox, 'environment.sh');
		fs.writeFileSync(
			script,
			environment.replace(
				/ERGOPTI_SYSTEM_CA_FILES=\([^)]*\)/,
				`ERGOPTI_SYSTEM_CA_FILES=("${path.join(sandbox, 'absent-bundle.crt')}")`
			)
		);
		const env = { ...process.env };
		for (const name of ['CURL_CA_BUNDLE', 'SSL_CERT_FILE', 'SSL_CERT_DIR']) delete env[name];
		const observed = spawnSync(
			bashExecutable(),
			[
				'-c',
				'set -euo pipefail; source "$1" "$2" "$3"; echo "started:${CURL_CA_BUNDLE:-none}"',
				'no-trust',
				script,
				prefix,
				path.join(prefix, 'lib/ergopti')
			],
			{ encoding: 'utf8', env }
		);
		assert.equal(observed.status, 0, observed.stderr);
		assert.equal(observed.stdout, 'started:none\n');
		assert.match(observed.stderr, /certificate bundle unavailable/);
	} finally {
		fs.rmSync(sandbox, { recursive: true, force: true });
	}
}
passed++;

// Nothing that loads into, or must match, the recipient's GLib and GTK is
// staged. The v1.0.9 image carried usr/lib/gio/modules (libdconfsettings.so,
// libgiognomeproxy.so, libgiolibproxy.so, giomodule.cache), libproxy and the
// compiled schemas, and pointed GIO_MODULE_DIR at them: on Arch (GLib 2.86) the
// Ubuntu 22.04 libdconfsettings.so crashed luajit before any window opened.
{
	const Closure = require('../build/linux/check-elf-needed-closure.cjs');
	const data = JSON.parse(fs.readFileSync(Closure.RECIPIENT_LIBRARIES, 'utf8'));
	const policy = Closure.neverBundled(data);
	const recipient = Closure.recipientLibraries(data);
	const image = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-never-bundled-'));
	try {
		const write = (name) => {
			fs.mkdirSync(path.dirname(path.join(image, name)), { recursive: true });
			fs.writeFileSync(path.join(image, name), 'fixture');
		};
		for (const name of [
			'usr/bin/luajit',
			'usr/lib/libcurl.so.4',
			'usr/lib/libuv.so.1',
			'usr/lib/tray/libdbusmenu-gtk3.so.4',
			'usr/lib/lua/5.1/luv.so',
			'usr/share/ergopti/native-build-ids.json'
		])
			write(name);
		assert.deepEqual(
			Closure.forbiddenEntries([image], policy, recipient),
			[],
			'a clean tree passes'
		);
		for (const name of [
			'usr/lib/gio/modules/libdconfsettings.so',
			'usr/lib/gio/modules/giomodule.cache',
			'usr/share/glib-2.0/schemas/gschemas.compiled',
			'usr/lib/libproxy.so.1',
			'usr/lib/libgiolibproxy.so',
			'usr/lib/libdconf.so.1',
			'usr/lib/libglib-2.0.so.0',
			'usr/lib/libgtk-3.so.0',
			'usr/lib/libz.so.1'
		])
			write(name);
		assert.deepEqual(
			Closure.forbiddenEntries([image], policy, recipient).map((entry) =>
				path.relative(image, entry).split(path.sep).join('/')
			),
			[
				'usr/lib/gio',
				'usr/lib/libdconf.so.1',
				'usr/lib/libgiolibproxy.so',
				'usr/lib/libglib-2.0.so.0',
				'usr/lib/libgtk-3.so.0',
				'usr/lib/libproxy.so.1',
				'usr/lib/libz.so.1',
				'usr/share/glib-2.0'
			]
		);
	} finally {
		fs.rmSync(image, { recursive: true, force: true });
	}
	assert.throws(() => Closure.neverBundled({}), /never_bundled/);
	// The stager reads the same policy, stages no GIO module, schema or cache,
	// and refuses a closure that reached one anyway.
	assert.ok(!/giomoduledir|gio_querymodules|gschemas\.compiled|lib\/gio\/modules/.test(stager));
	assert.ok(stager.includes('refuse_recipient_stack(prefix, owners)'));
	assert.ok(
		stager.includes('recipient = recipient_dependencies(seeds) | recipient_stack_policy()[1]'),
		'no library the recipient list documents is staged'
	);
	const runtime = JSON.parse(
		read(repoPaths.expand('{ergoptia.shared}/core/network/data/linux_native_runtime.json'))
	);
	assert.ok(!Object.hasOwn(runtime.network_runtime.portable, 'gio_modules'));
	// The release workflow runs the closure check, which now refuses them too.
	assert.ok(
		installJob.includes(
			repoPaths.expand('node {tools.build}/linux/check-elf-needed-closure.cjs squashfs-root pkg')
		)
	);
}
passed++;

// The launch environment reaches every process the daemon starts. A prefix
// without its own GIO (every format but the Flatpak) sets no GIO, GSettings,
// XDG, PATH or LD_LIBRARY_PATH variable, and records the host value of every
// variable it does change for core/process/adapters/host_environment.lua.
assert.ok(!/LD_LIBRARY_PATH=/.test(environment), 'no library path reaches host programs');
assert.ok(!/LD_LIBRARY_PATH/.test(appRunSourceOf(builder)), 'AppRun sets no library path');
assert.ok(!/export PATH=/.test(environment), 'owned programs run by absolute path');
// The record's variable names are declared once, in identifiers.json, and the
// daemon reads them from there; the template spells them as shell variable
// names, so they are pinned here (a rename on one side alone loses the record).
const HostRecord = JSON.parse(
	read(repoPaths.expand('{ergoptia.shared}/core/text/data/identifiers.json'))
).linux_host_environment;
assert.ok(
	environment.includes(`${HostRecord.names_env}="LUA_PATH `) &&
		environment.includes(`export ${HostRecord.names_env}\n`),
	'the template writes the name list the daemon reads'
);
assert.ok(
	environment.includes(`export "${HostRecord.value_prefix}$ERGOPTI_PACKAGE_HOST_NAME=`),
	'the template writes each host value under the prefix the daemon reads'
);
assert.ok(
	environment.includes(`export ${HostRecord.driver_root_env}="$DRIVER_ROOT"`),
	'the template exports the driver root the daemon keeps the bundle environment for'
);
if (process.platform === 'linux') {
	const { spawnSync } = require('node:child_process');
	const { bashExecutable } = require('../lib/host/git-bash.cjs');
	const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-host-env-'));
	try {
		const prefix = path.join(sandbox, 'usr');
		for (const name of [
			'bin/luajit',
			'bin/curl',
			'bin/sqlite3',
			'bin/openssl',
			'bin/zstd',
			'lib/lua/5.1/luv.so',
			'lib/lua/5.1/lfs.so',
			'lib/lua/5.1/posix/sys/stat.so',
			'share/lua/5.1/posix/init.lua',
			'lib/lua/5.1/lgi/corelgilua51.so',
			'share/lua/5.1/lgi.lua',
			'lib/girepository-1.0/GObject-2.0.typelib'
		]) {
			fs.mkdirSync(path.dirname(path.join(prefix, name)), { recursive: true });
			fs.writeFileSync(path.join(prefix, name), 'existence fixture, never executed');
		}
		const script = path.join(sandbox, 'environment.sh');
		fs.writeFileSync(script, environment);
		const trust = path.join(sandbox, 'trust.pem');
		fs.writeFileSync(trust, 'fixture');
		const observe = (extra, sourced = true) =>
			spawnSync(
				bashExecutable(),
				[
					'-c',
					`set -euo pipefail; ${sourced ? 'source "$1" "$2" "$3"; ' : ''}env | LC_ALL=C sort`,
					'host-env',
					script,
					prefix,
					path.join(prefix, 'lib/ergopti')
				],
				{ encoding: 'utf8', env: { PATH: '/usr/bin:/bin', ...extra } }
			);
		const parse = (observed) => {
			assert.equal(observed.status, 0, observed.stderr);
			return Object.fromEntries(
				observed.stdout
					.trim()
					.split('\n')
					.map((line) => [line.slice(0, line.indexOf('=')), line.slice(line.indexOf('=') + 1)])
			);
		};
		const hostEnvironment = { LUA_PATH: 'host;;', CURL_CA_BUNDLE: trust };
		const host = parse(observe(hostEnvironment, false));
		const variables = parse(observe(hostEnvironment));
		for (const name of [
			'GIO_MODULE_DIR',
			'GIO_EXTRA_MODULES',
			'GSETTINGS_SCHEMA_DIR',
			'XDG_DATA_DIRS',
			'LD_LIBRARY_PATH',
			'PATH'
		])
			assert.equal(variables[name], host[name], `${name} stays the host's`);
		const recorded = (name) => variables[`${HostRecord.value_prefix}${name}`];
		assert.equal(
			variables[HostRecord.names_env],
			'LUA_PATH LUA_CPATH CURL_CA_BUNDLE GI_TYPELIB_PATH'
		);
		assert.equal(recorded('GI_TYPELIB_PATH'), undefined, 'GI_TYPELIB_PATH was unset');
		assert.ok(variables.GI_TYPELIB_PATH.endsWith(path.join(prefix, 'lib/girepository-1.0')));
		assert.equal(recorded('LUA_PATH'), 'host;;');
		assert.equal(recorded('CURL_CA_BUNDLE'), trust);
		assert.equal(recorded('LUA_CPATH'), undefined, 'LUA_CPATH was unset');
		assert.equal(variables[HostRecord.driver_root_env], path.join(prefix, 'lib/ergopti'));
		assert.ok(variables.LUA_PATH.startsWith(path.join(prefix, 'lib/ergopti')));
		// A nested launch from the bundle keeps the first record.
		const nested = parse(
			observe({
				LUA_PATH: 'bundle;;',
				[HostRecord.names_env]: 'LUA_PATH LUA_CPATH CURL_CA_BUNDLE',
				[`${HostRecord.value_prefix}LUA_PATH`]: 'host;;'
			})
		);
		assert.equal(nested[`${HostRecord.value_prefix}LUA_PATH`], 'host;;');
		// A prefix that builds its own GIO (the Flatpak's /app) still points GIO at it.
		for (const name of [
			'lib/gio/modules/libgiolibproxy.so',
			'share/glib-2.0/schemas/gschemas.compiled'
		]) {
			fs.mkdirSync(path.dirname(path.join(prefix, name)), { recursive: true });
			fs.writeFileSync(path.join(prefix, name), 'existence fixture, never executed');
		}
		const owned = observe({ CURL_CA_BUNDLE: trust });
		assert.equal(owned.status, 0, owned.stderr);
		assert.match(owned.stdout, /^GIO_MODULE_DIR=.*\/usr\/lib\/gio\/modules$/m);
		assert.ok(
			parse(owned)[HostRecord.names_env].startsWith(
				'LUA_PATH LUA_CPATH CURL_CA_BUNDLE GI_TYPELIB_PATH GIO_MODULE_DIR '
			)
		);
	} finally {
		fs.rmSync(sandbox, { recursive: true, force: true });
	}
}
passed++;

// Only the private runtime's stager stages lgi and its fallback typelibs: the
// Flatpak's /app builds neither, so the launch environment must admit it
// without them. Requiring them of every prefix failed the Flatpak module's
// build-time self-check (CI run 45568762252), while a private runtime that
// lost its lgi must still be refused.
{
	const flatpakBuilder = read(repoPaths.expand('{tools.build}/linux/build-linux-flatpak.sh'));
	const flatpakModules =
		require('../codegen/network/codegen-linux-native-runtime.cjs').flatpakModules(
			JSON.parse(
				read(repoPaths.expand('{ergoptia.shared}/core/network/data/linux_native_runtime.json'))
			)
		);
	assert.ok(
		!/\blgi\b|girepository/.test(flatpakBuilder + flatpakModules),
		'the Flatpak manifest builds no lgi; model it in the fixture below if it does'
	);
}
if (process.platform === 'linux') {
	const { spawnSync } = require('node:child_process');
	const { bashExecutable } = require('../lib/host/git-bash.cjs');
	const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-prefix-components-'));
	try {
		const script = path.join(sandbox, 'environment.sh');
		fs.writeFileSync(script, environment);
		const trust = path.join(sandbox, 'trust.pem');
		fs.writeFileSync(trust, 'fixture');
		const common = [
			'bin/luajit',
			'bin/curl',
			'bin/sqlite3',
			'bin/openssl',
			'bin/zstd',
			'lib/lua/5.1/luv.so',
			'lib/lua/5.1/lfs.so',
			'lib/lua/5.1/posix/sys/stat.so',
			'share/lua/5.1/posix/init.lua'
		];
		const admit = (name, files) => {
			const prefix = path.join(sandbox, name);
			for (const file of files) {
				fs.mkdirSync(path.dirname(path.join(prefix, file)), { recursive: true });
				fs.writeFileSync(path.join(prefix, file), 'existence fixture, never executed');
			}
			return spawnSync(
				bashExecutable(),
				[
					'-c',
					'set -euo pipefail; source "$1" "$2" "$3"; echo admitted',
					'prefix-components',
					script,
					prefix,
					path.join(prefix, 'lib/ergopti')
				],
				{ encoding: 'utf8', env: { PATH: '/usr/bin:/bin', CURL_CA_BUNDLE: trust } }
			);
		};
		const flatpak = admit('app', [
			...common,
			'lib/gio/modules/libgiolibproxy.so',
			'share/glib-2.0/schemas/gschemas.compiled'
		]);
		assert.equal(flatpak.status, 0, flatpak.stderr);
		assert.equal(flatpak.stdout, 'admitted\n', 'the Flatpak prefix starts without lgi');
		const lgi = [
			'lib/lua/5.1/lgi/corelgilua51.so',
			'share/lua/5.1/lgi.lua',
			'lib/girepository-1.0/GObject-2.0.typelib'
		];
		assert.equal(admit('private', [...common, ...lgi]).status, 0, 'a full private runtime');
		for (const missing of lgi) {
			const refused = admit(
				`private-without-${path.basename(missing)}`,
				[...common, ...lgi].filter((file) => file !== missing)
			);
			assert.notEqual(refused.status, 0, `a private runtime without ${missing} is refused`);
			assert.match(refused.stderr, /Required installed native package component unavailable/);
		}
	} finally {
		fs.rmSync(sandbox, { recursive: true, force: true });
	}
}
passed++;

// A core of the bundled luajit names only its build-id and offsets: the stager
// records every staged ELF file's GNU build-id and package in the prefix, refuses
// a luajit without one, and the packager prints it into the build log.
assert.ok(stager.includes('BUILD_IDENTITY_FILE = "share/ergopti/native-build-ids.json"'));
assert.ok(stager.includes('raise RuntimeRefused("Bundled luajit carries no GNU build-id.")'));
assert.ok(stager.includes('write_build_identities(prefix, owners)'));
assert.ok(builder.includes('"$APPDIR/usr/share/ergopti/native-build-ids.json"'));
if (process.platform === 'linux') {
	// The real readelf on a real ELF file: one with its note is recorded, and the
	// same file with the note removed refuses the stage.
	const { spawnSync } = require('node:child_process');
	const identity = spawnSync(
		'python3',
		[
			'-I',
			'-c',
			`
import importlib.util,json,pathlib,shutil,subprocess,sys,tempfile
spec=importlib.util.spec_from_file_location('owned_stager',sys.argv[1]);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
m.run=lambda arguments,env=None,**options:subprocess.run(arguments,env=env,capture_output=True,text=True,check=True).stdout
def copy(source,destination,owners):
 destination.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(source,destination);owners[destination]={'source':pathlib.Path(source)}
m.copy_unique=copy
with tempfile.TemporaryDirectory() as scratch:
 prefix=pathlib.Path(scratch)/'usr';owners={}
 copy(shutil.which('true'),prefix/'bin/luajit',owners)
 build_id=m.gnu_build_id(prefix/'bin/luajit');assert build_id and len(build_id)>=16,build_id
 m.write_build_identities(prefix,owners)
 record=json.loads((prefix/m.BUILD_IDENTITY_FILE).read_text())
 assert [entry['path'] for entry in record['files']]==['bin/luajit'] and record['files'][0]['build_id']==build_id
 subprocess.run(['objcopy','--remove-section=.note.gnu.build-id',str(prefix/'bin/luajit')],check=True)
 assert m.gnu_build_id(prefix/'bin/luajit') is None
 try:m.write_build_identities(prefix,{prefix/'bin/luajit':owners[prefix/'bin/luajit']})
 except m.RuntimeRefused as refusal:assert str(refusal)=='Bundled luajit carries no GNU build-id.'
 else:raise AssertionError('a luajit without a build-id was recorded')
print('build identities ok')
`,
			repoPaths.abs('tools.build', 'linux/network-runtime/stage-linux-network-runtime.py')
		],
		{ encoding: 'utf8' }
	);
	assert.equal(identity.status, 0, identity.stderr);
	assert.equal(identity.stdout, 'build identities ok\n');
}
passed++;

// A system whose C library cannot load the image is refused in words, in the
// user's language, before anything glibc-linked runs. On glibc 2.31 the bundled
// luajit died with "version `GLIBC_2.34' not found"; on Alpine, AppRun itself
// died with "No such file or directory": musl systems have no bash.
const Preflight = require('../build/linux/appimage/render-appimage-libc-preflight.cjs');
const appRunSource = appRunSourceOf(builder);
assert.ok(appRunSource.startsWith('#!/bin/sh\n'), 'AppRun starts without bash, which musl lacks');
const sourcedAt = appRunSource.indexOf('\n. "$HERE/usr/lib/ergopti/libc-preflight.sh"\n');
assert.ok(sourcedAt > 0, 'AppRun sources the preflight');
assert.ok(
	sourcedAt < appRunSource.indexOf('exec bash "$0" "$@"') &&
		sourcedAt < appRunSource.indexOf('network-runtime-env.sh') &&
		sourcedAt < appRunSource.indexOf('exec "$LUAJIT_BIN"'),
	'the preflight runs before bash and before any bundled program'
);
assert.ok(
	builder.includes(
		'\nnode "$SCRIPT_DIR/render-appimage-libc-preflight.cjs" "$APPDIR_LIB/libc-preflight.sh"\n'
	),
	'the packager renders the preflight into the image'
);
// The catalogue keys the preflight reads ({tools.build} is outside the
// translation audit's usage scan, which skips every build directory).
assert.deepEqual(Preflight.MESSAGE_KEYS, {
	title: 'startup.linux_appimage_libc_title',
	musl: 'startup.linux_appimage_musl_body',
	old: 'startup.linux_appimage_old_glibc_body'
});
// The distribution matrix keeps a musl image, an image below the ceiling and
// the catalogue's LTS, and takes its expectations from the same two sources.
const matrix = read(
	require('#paths').rel('tools.build', 'linux/appimage/appimage-distro-sweep.sh')
);
const matrixImages = matrix.slice(matrix.indexOf('DEFAULT_IMAGES=('), matrix.indexOf('\n)\n'));
// Arch has the newest GLib and GTK the image meets: the bundled GIO modules
// crashed luajit there, so it stays in the sweep.
for (const image of [
	'alpine:latest',
	'ubuntu:20.04',
	'debian:11',
	'archlinux:latest',
	Ceiling.OLDEST_LTS_IMAGE
]) {
	assert.ok(matrixImages.includes(` ${image}`) || matrixImages.includes(`\t${image}`), image);
}
// Arch runs the desktop launch too, not only --help: with its own dconf and
// glib-networking modules loaded and no libayatana, so the image's fallback tray
// meets Arch's GTK.
{
	const check = read(repoPaths.expand('{tools.build}/linux/appimage/appimage-distro-check.sh'));
	const branch = check.indexOf('elif command -v pacman');
	const pacman = check.slice(branch, check.indexOf('\nelse\n', branch));
	for (const name of ['xorg-server-xvfb', 'gtk3', 'stalonetray', 'dconf', 'glib-networking'])
		assert.ok(pacman.includes(` ${name}`), `the Arch desktop launch installs ${name}`);
	assert.ok(!pacman.includes('ayatana'), 'Arch runs the bundled fallback tray');
	assert.ok(check.indexOf('install_desktop "$@"') < check.indexOf('useradd --create-home tester'));
}
assert.ok(matrix.includes("check-elf-glibc-ceiling.cjs').GLIBC_CEILING"));
assert.ok(matrix.includes("render-appimage-libc-preflight.cjs').REFUSAL_EXIT"));
assert.ok(
	read(repoPaths.expand('{tools.build}/linux/appimage/appimage-distro-check.sh')).startsWith(
		'#!/bin/sh\n'
	),
	'Alpine has no bash'
);
const preflightLocales = Preflight.readLocales();
assert.equal(preflightLocales.length, LOCALE_COUNT, 'every shipped locale reads the refusal');
const preflight = Preflight.render(preflightLocales);
assert.ok(
	preflight.includes('\nergopti_glibc_required_major=2\nergopti_glibc_required_minor=35\n')
);
if (process.platform === 'linux') {
	const { spawnSync } = require('node:child_process');
	const { bashExecutable } = require('../lib/host/git-bash.cjs');
	const sandbox = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-libc-preflight-'));
	try {
		// A requested image cannot succeed merely because its producer is absent.
		const missingProducer = path.join(sandbox, 'missing-appimagetool.sh');
		fs.writeFileSync(
			missingProducer,
			'command() { if [ "$1" = -v ] && [ "$2" = appimagetool ]; then return 1; fi; builtin command "$@"; }\n'
		);
		const isolatedBuild = path.join(sandbox, 'missing-producer-build');
		fs.mkdirSync(path.join(isolatedBuild, 'AppDir'), { recursive: true });
		const sentinel = path.join(isolatedBuild, 'AppDir/sentinel');
		fs.writeFileSync(sentinel, 'previous state\n');
		const unavailable = spawnSync(
			bashExecutable(),
			[repoPaths.abs('tools.build', 'linux/appimage/build-linux-appimage.sh')],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: { ...process.env, BASH_ENV: missingProducer, ERGOPTI_LINUX_BUILD_DIR: isolatedBuild }
			}
		);
		assert.equal(unavailable.status, 69, unavailable.stderr);
		assert.match(unavailable.stderr, /appimagetool/);
		assert.equal(fs.readFileSync(sentinel, 'utf8'), 'previous state\n');
		const stagingOnly = spawnSync(
			bashExecutable(),
			[repoPaths.abs('tools.build', 'linux/appimage/build-linux-appimage.sh'), '--skip-appimage'],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: { ...process.env, BASH_ENV: missingProducer, ERGOPTI_LINUX_BUILD_DIR: isolatedBuild }
			}
		);
		assert.notEqual(stagingOnly.status, 69, 'staging alone does not require appimagetool');
		assert.match(stagingOnly.stdout, /Driver bundle not found/);

		// Replaying the real producer tail must retain the last good output on failure.
		const publicationRoot = path.join(sandbox, 'appimage-publication');
		fs.mkdirSync(publicationRoot);
		const artifact = path.join(publicationRoot, 'ergopti.AppImage');
		fs.writeFileSync(artifact, 'previous image\n');
		fs.writeFileSync(`${artifact}.zsync`, 'previous metadata\n');
		const publicationStart = builder.indexOf('echo "Building AppImage..."');
		const publicationEnd = builder.indexOf('\nif [ -f "$APPIMAGE_FILE" ]; then', publicationStart);
		assert.ok(publicationStart >= 0 && publicationEnd > publicationStart);
		const publication = spawnSync(
			bashExecutable(),
			[
				'-c',
				`set -euo pipefail\nappimagetool() { printf partial > "$4"; return 42; }\n${builder.slice(publicationStart, publicationEnd)}`
			],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: {
					...process.env,
					BUILD_DIR: publicationRoot,
					APPDIR: '/unused-appdir',
					ARCH: 'x86_64',
					UPDATE_INFORMATION: 'fixture',
					APPIMAGE_ASSET: 'ergopti.AppImage',
					APPIMAGE_FILE: artifact,
					APPIMAGE_CHECK: '/unused-check'
				}
			}
		);
		assert.notEqual(publication.status, 0);
		assert.equal(fs.readFileSync(artifact, 'utf8'), 'previous image\n');
		assert.equal(fs.readFileSync(`${artifact}.zsync`, 'utf8'), 'previous metadata\n');
		const success = spawnSync(
			bashExecutable(),
			[
				'-c',
				`set -euo pipefail\nappimagetool() { printf image > "$4"; printf metadata > "$4.zsync"; }\nnode() { :; }\n${builder.slice(publicationStart, publicationEnd)}`
			],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: {
					...process.env,
					BUILD_DIR: publicationRoot,
					APPDIR: '/unused-appdir',
					ARCH: 'x86_64',
					UPDATE_INFORMATION: 'fixture',
					APPIMAGE_ASSET: 'ergopti.AppImage',
					APPIMAGE_FILE: artifact,
					APPIMAGE_CHECK: '/unused-check'
				}
			}
		);
		assert.equal(success.status, 0, success.stderr);
		assert.equal(fs.readFileSync(artifact, 'utf8'), 'image');
		assert.equal(fs.readFileSync(`${artifact}.zsync`, 'utf8'), 'metadata');
		assert.deepEqual(fs.readdirSync(publicationRoot).sort(), [
			'ergopti.AppImage',
			'ergopti.AppImage.zsync'
		]);

		const appDir = path.join(sandbox, 'AppDir\n');
		const write = (relative, text, mode = 0o755) => {
			fs.mkdirSync(path.dirname(path.join(appDir, relative)), { recursive: true });
			fs.writeFileSync(path.join(appDir, relative), text, { mode });
		};
		write('AppRun', appRunSource);
		const wrapperSource = builder
			.split(`cat > "$APPDIR/usr/bin/ergoptia" << 'WRAPPER_EOF'\n`)[1]
			.split('\nWRAPPER_EOF')[0];
		write('usr/bin/ergoptia', wrapperSource);

		write('usr/lib/ergopti/libc-preflight.sh', preflight, 0o644);
		write(
			'usr/lib/ergopti/network-runtime-env.sh',
			'# The bundled environment, not under test.\n',
			0o644
		);
		write('usr/bin/luajit', '#!/bin/sh\necho "launched $*"\n');
		// A tray launch goes through the packages' launcher, which sets up
		// keyboard access; AppRun used to start the daemon directly, and the
		// AppImage never reached the keyboard on Arch (2026-11-25).
		write(
			'usr/lib/ergopti/install/launch.sh',
			'#!/bin/sh\necho "launcher portable=$ERGOPTI_PORTABLE_LAUNCH $*"\n',
			0o644
		);
		// Only what AppRun needs before the preflight, and a getconf that answers
		// as the system under test does: no bash, as on Alpine.
		const bin = path.join(sandbox, 'bin');
		fs.mkdirSync(bin);
		for (const tool of ['sh', 'readlink', 'dirname']) {
			const found = spawnSync(bashExecutable(), ['-c', `command -v ${tool}`], {
				encoding: 'utf8'
			});
			assert.equal(found.status, 0, `${tool} is on this host`);
			fs.symlinkSync(found.stdout.trim(), path.join(bin, tool));
		}
		fs.writeFileSync(
			path.join(bin, 'getconf'),
			'#!/bin/sh\n[ "$1" = GNU_LIBC_VERSION ] && [ -n "$FAKE_LIBC" ] || exit 1\necho "$FAKE_LIBC"\n',
			{ mode: 0o755 }
		);
		const launch = (libc, language, withBash) => {
			const env = { PATH: bin, FAKE_LIBC: libc, LANG: language };
			if (withBash) {
				fs.symlinkSync(bashExecutable(), path.join(bin, 'bash'));
			}
			try {
				return spawnSync(path.join(appDir, 'AppRun'), [], { encoding: 'utf8', env });
			} finally {
				if (withBash) fs.unlinkSync(path.join(bin, 'bash'));
			}
		};
		const musl = launch('', 'C', false);
		assert.equal(musl.status, Preflight.REFUSAL_EXIT, musl.stderr);
		assert.equal(
			musl.stderr,
			'Ergoptia cannot start on this system\nThis AppImage needs the GNU C library (glibc) 2.35 or newer. ' +
				'This system uses another C library, such as musl on Alpine Linux, which cannot run programs built for glibc.\n'
		);
		assert.equal(musl.stdout, '');
		const old = launch('glibc 2.31', 'fr_FR.UTF-8', false);
		assert.equal(old.status, Preflight.REFUSAL_EXIT, old.stderr);
		assert.match(old.stderr, /^Ergoptia ne peut pas démarrer sur ce système\n/);
		assert.match(old.stderr, /glibc\) 2\.35 ou plus récente, et ce système a la glibc 2\.31\./);
		// 2.9 is older than 2.35: the comparison is numeric.
		assert.equal(launch('glibc 2.9', 'de_DE', false).status, Preflight.REFUSAL_EXIT);
		assert.match(launch('glibc 2.34', 'xx_XX', false).stderr, /this system has glibc 2\.34\./);
		fs.symlinkSync(bashExecutable(), path.join(bin, 'bash'));
		try {
			const wrapper = spawnSync(path.join(appDir, 'usr/bin/ergoptia'), [], {
				encoding: 'utf8',
				env: { PATH: bin, FAKE_LIBC: 'glibc 2.35' }
			});
			assert.equal(wrapper.status, 0, wrapper.stderr);
			assert.equal(wrapper.stdout, 'launcher portable=1 --tray\n');
		} finally {
			fs.unlinkSync(path.join(bin, 'bash'));
		}
		for (const libc of ['glibc 2.35', 'glibc 2.43', 'glibc 3.0']) {
			const admitted = launch(libc, 'en_US.UTF-8', true);
			assert.equal(admitted.status, 0, `${libc}: ${admitted.stderr}`);
			assert.equal(admitted.stderr, '');
			assert.equal(admitted.stdout, 'launcher portable=1 --tray\n');
		}
		// Any other launch (a terminal --version, a smoke probe) stays direct.
		fs.symlinkSync(bashExecutable(), path.join(bin, 'bash'));
		try {
			const direct = spawnSync(path.join(appDir, 'AppRun'), ['--version'], {
				encoding: 'utf8',
				env: { PATH: bin, FAKE_LIBC: 'glibc 2.35' }
			});
			assert.equal(direct.status, 0, direct.stderr);
			assert.equal(
				direct.stdout,
				`launched ${appDir}/usr/lib/ergopti/ergopti_hotstrings.lua --version\n`
			);
		} finally {
			fs.unlinkSync(path.join(bin, 'bash'));
		}
	} finally {
		fs.rmSync(sandbox, { recursive: true, force: true });
	}
}
passed++;

// One asset name, with no "linux" in it, wherever the release names it. The
// AppImage catalog (appimage.github.io, PR #10422) refuses an AppImage whose
// file name contains "Linux" in any case: Ergoptia-linux-x86_64.AppImage was
// rejected for v1.0.1. The other Linux assets (.deb, .rpm, .flatpak) keep their
// "linux-" prefix; only the AppImage must stay without it.
for (const [relative, minimum] of [
	// The Linux build and the release publication run in shared actions.
	[repoPaths.expand('{github}/actions/build-linux/action.yml'), 2],
	[repoPaths.expand('{github}/actions/publish-release/action.yml'), 3],
	[repoPaths.expand('{site.lib}/server/downloads.server.js'), 0],
	[repoPaths.expand('{tools.test}/browser/site-artifact-smoke.playwright.cjs'), 1],
	[repoPaths.expand('{tools.build}/linux/appimage/build-linux-appimage.sh'), 0],
	[repoPaths.expand('{tools.build}/linux/appimage/appimage-oldest-lts.sh'), 0],
	[
		repoPaths.expand(
			'{updater.package}/tests/linux/unit/engine/check/test_manager_module_loads_without.lua'
		),
		1
	]
]) {
	const text = read(relative);
	for (const name of text.match(/[A-Za-z0-9_.${}-]+\.AppImage\b/gi) ?? []) {
		assert.ok(
			!/linux/i.test(name),
			`${relative} names the AppImage "${name}"; the AppImage catalog refuses "linux" in it`
		);
	}
	assert.ok(
		text.split(APPIMAGE_ASSET).length - 1 >= minimum,
		`${relative} names ${APPIMAGE_ASSET}`
	);
}
assert.ok(!/linux/i.test(APPIMAGE_ASSET));
passed++;

// Update information: the AppImage embeds it, the .zsync is published beside it
// under the release asset name, and the verifier refuses anything else.
const Update = require('../build/linux/appimage/check-appimage-update.cjs');

/** A minimal ELF64 little-endian image with one `.upd_info` section. */
function elfWith(updateInformation, sectionName = Update.UPDATE_SECTION) {
	const names = Buffer.from(`\0${sectionName}\0.shstrtab\0`, 'latin1');
	const info = Buffer.alloc(1024);
	info.write(updateInformation, 'utf8');
	const header = Buffer.alloc(64);
	Buffer.from([0x7f, 0x45, 0x4c, 0x46, 2, 1, 1]).copy(header);
	header.writeUInt16LE(62, 0x12); // EM_X86_64
	const namesAt = 64;
	const infoAt = namesAt + names.length;
	const tableAt = infoAt + info.length;
	header.writeBigUInt64LE(BigInt(tableAt), 0x28);
	header.writeUInt16LE(64, 0x3a);
	header.writeUInt16LE(3, 0x3c);
	header.writeUInt16LE(2, 0x3e);
	const entry = (name, offset, size) => {
		const raw = Buffer.alloc(64);
		raw.writeUInt32LE(name, 0);
		raw.writeBigUInt64LE(BigInt(offset), 0x18);
		raw.writeBigUInt64LE(BigInt(size), 0x20);
		return raw;
	};
	return Buffer.concat([
		header,
		names,
		info,
		entry(0, 0, 0),
		entry(1, infoAt, info.length),
		entry(1 + sectionName.length + 1, namesAt, names.length)
	]);
}

/** A zsync file whose header matches an image of `length` bytes. */
function zsyncFor(length, overrides = {}) {
	const fields = {
		zsync: '0.6.2',
		Filename: Update.APPIMAGE_ASSET,
		MTime: 'Fri, 23 Oct 2026 17:00:04 +0000',
		Blocksize: '2048',
		Length: String(length),
		'Hash-Lengths': '2,2,4',
		URL: Update.APPIMAGE_ASSET,
		'SHA-1': require('node:crypto').createHash('sha1').update(image).digest('hex'),
		...overrides
	};
	const text = Object.entries(fields)
		.filter(([, value]) => value !== null)
		.map(([key, value]) => `${key}: ${value}`)
		.join('\n');
	const sizes = /^\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*$/.exec(fields['Hash-Lengths'] ?? '1,4,16');
	const weak = sizes && Number(sizes[2]) >= 1 && Number(sizes[2]) <= 4 ? Number(sizes[2]) : 2;
	const strong = sizes && Number(sizes[3]) >= 3 && Number(sizes[3]) <= 16 ? Number(sizes[3]) : 4;
	const blocksize = Number(fields.Blocksize) > 0 ? Number(fields.Blocksize) : 2048;
	return Buffer.concat([
		Buffer.from(`${text}\n\n`, 'latin1'),
		Update.zsyncBlockSums(image, blocksize, weak, strong)
	]);
}

assert.equal(
	Update.UPDATE_INFORMATION,
	'gh-releases-zsync|adrienm7|ergopti|latest|Ergoptia-*x86_64.AppImage.zsync'
);
assert.equal(Update.APPIMAGE_ASSET, APPIMAGE_ASSET);
// zsyncmake 0.6.2 -b 512 on the three bytes "abc", including final-block padding.
assert.equal(Update.zsyncBlockSums(Buffer.from('abc'), 512, 2, 3).toString('hex'), '4ad8259805');
assert.ok(
	Update.globMatches(
		Update.parseUpdateInformation(Update.UPDATE_INFORMATION).pattern,
		Update.ZSYNC_ASSET
	)
);
assert.ok(!Update.globMatches('Ergoptia-*x86_64.AppImage.zsync', 'Ergoptia-linux-amd64.deb'));
assert.throws(() => Update.parseUpdateInformation('zsync|a|b|c|d'), /gh-releases-zsync/);
const image = elfWith(Update.UPDATE_INFORMATION);
assert.equal(Update.readEmbeddedUpdateInformation(image), Update.UPDATE_INFORMATION);
const truncatedNames = Buffer.from(image);
const sectionTable = Number(truncatedNames.readBigUInt64LE(0x28));
truncatedNames.writeBigUInt64LE(1n, sectionTable + 2 * 64 + 0x20);
assert.throws(
	() => Update.readEmbeddedUpdateInformation(truncatedNames),
	/section.*name|name.*section/i
);
const unterminatedNames = Buffer.from(image);
unterminatedNames.writeBigUInt64LE(
	BigInt(1 + Update.UPDATE_SECTION.length),
	sectionTable + 2 * 64 + 0x20
);
assert.throws(() => Update.readEmbeddedUpdateInformation(unterminatedNames), /section.*name/i);

assert.deepEqual(Update.verify(image, zsyncFor(image.length)), []);
const corruptBlocks = zsyncFor(image.length);
corruptBlocks[corruptBlocks.length - 1] ^= 1;
assert.ok(
	Update.verify(image, corruptBlocks).some((problem) =>
		/block checksums do not match/.test(problem)
	)
);
const largeImage = Buffer.concat([image, Buffer.alloc(4 * 1024 * 1024)]);
const tinyTruncated = Buffer.from(
	[
		'zsync: 0.6.2',
		`Filename: ${Update.APPIMAGE_ASSET}`,
		`URL: ${Update.APPIMAGE_ASSET}`,
		`Length: ${largeImage.length}`,
		'Blocksize: 1',
		'Hash-Lengths: 2,2,4',
		`SHA-1: ${require('node:crypto').createHash('sha1').update(largeImage).digest('hex')}`,
		'',
		'x'
	].join('\n')
);
assert.ok(
	Update.verify(largeImage, tinyTruncated).some((problem) =>
		/truncated block checksums/.test(problem)
	),
	'truncated tiny blocks are rejected before constructing millions of records'
);
const wrongArch = Buffer.from(image);
wrongArch.writeUInt16LE(183, 0x12); // EM_AARCH64
const wrongArchHash = require('node:crypto').createHash('sha1').update(wrongArch).digest('hex');
assert.ok(
	Update.verify(wrongArch, zsyncFor(wrongArch.length, { 'SHA-1': wrongArchHash })).some((problem) =>
		/architecture/i.test(problem)
	)
);
for (const lengths of [null, '1,1,3', '2,4,16', '1, 4, 16'])
	assert.deepEqual(Update.verify(image, zsyncFor(image.length, { 'Hash-Lengths': lengths })), []);
const multipleBlocks = zsyncFor(image.length, { Blocksize: '512' });
assert.deepEqual(Update.verify(image, multipleBlocks), []);
assert.ok(
	Update.verify(image, multipleBlocks.subarray(0, -1)).some((problem) =>
		/truncated block checksums/.test(problem)
	)
);

for (const [what, badImage, badZsync, expected] of [
	['an AppImage built without -u', elfWith(''), zsyncFor(image.length), /differs from/],
	[
		'no update section at all',
		elfWith('x', '.other'),
		zsyncFor(image.length),
		/no \.upd_info section/
	],
	[
		'another repository',
		elfWith('gh-releases-zsync|someone|else|latest|*.zsync'),
		zsyncFor(image.length),
		/differs from/
	],
	[
		'a zsync made before the rename',
		image,
		zsyncFor(image.length, { URL: 'Ergopti-1.0.0-x86_64.AppImage' }),
		/URL is/
	],
	[
		'a zsync for another file name',
		image,
		zsyncFor(image.length, { Filename: 'x.AppImage' }),
		/Filename is/
	],
	['a zsync of another size', image, zsyncFor(image.length + 1), /Length/],
	['a zsync without a hash', image, zsyncFor(image.length, { 'SHA-1': null }), /SHA-1/],
	['a zsync with zero block size', image, zsyncFor(image.length, { Blocksize: '0' }), /Blocksize/],
	[
		'a zsync with non-power-of-two blocks',
		image,
		zsyncFor(image.length, { Blocksize: '3' }),
		/Blocksize/
	],
	...['0,2,4', '3,2,4', '1,0,4', '1,5,4', '1,2,2', '1,2,17', 'bad'].map((lengths) => [
		`invalid hash lengths ${lengths}`,
		image,
		zsyncFor(image.length, { 'Hash-Lengths': lengths }),
		/Hash-Lengths/
	]),
	['truncated checksum records', image, zsyncFor(image.length).subarray(0, -1), /block checksums/],

	[
		'a zsync with malformed block size',
		image,
		zsyncFor(image.length, { Blocksize: 'NaN' }),
		/Blocksize/
	],
	[
		'a zsync for different bytes',
		image,
		zsyncFor(image.length, { 'SHA-1': '0'.repeat(40) }),
		/SHA-1.*match/
	],
	[
		'a zsync with no blocks',
		image,
		Buffer.from(zsyncFor(image.length).subarray(0, -6)),
		/no block checksums/
	],
	['a zsync with no header end', image, Buffer.from('zsync: 0.6.2\n'), /terminating blank line/],
	['a file that is not ELF', Buffer.alloc(100), zsyncFor(100), /not an ELF64/]
]) {
	const problems = Update.verify(badImage, badZsync);
	assert.ok(
		problems.some((problem) => expected.test(problem)),
		`${what}: ${problems.join(' | ')}`
	);
}
passed++;

// The packager embeds the update information through the single source, builds
// the AppImage under its release name and refuses a missing or wrong .zsync;
// the workflows publish the .zsync and the release refuses to go without it.
const packager = read(repoPaths.expand('{tools.build}/linux/appimage/build-linux-appimage.sh'));
assert.match(packager, /--print-update-information/);
assert.match(packager, /appimagetool -u "\$UPDATE_INFORMATION" "\$APPDIR" "\$APPIMAGE_ASSET"/);
assert.match(
	packager,
	/node "\$APPIMAGE_CHECK" "\$APPIMAGE_STAGE\/\$APPIMAGE_ASSET" "\$APPIMAGE_STAGE\/\$APPIMAGE_ASSET\.zsync"/
);
assert.ok(
	!/Ergopti-\$\{VERSION\}/.test(packager),
	'the AppImage keeps the release name from the start'
);
const ZSYNC = `${APPIMAGE_ASSET}.zsync`;
// The Linux build and the release publication run in shared actions.
const linuxWorkflow = read(repoPaths.expand('{github}/actions/build-linux/action.yml'));
assert.ok(
	new RegExp(`\\n\\s+build/linux/${escapeRegExp(ZSYNC)}\\n`).test(linuxWorkflow),
	'the assets-linux artifact uploads the .zsync'
);
assert.ok(
	linuxWorkflow.includes(`build/linux/${ZSYNC}; do`),
	'the packaging step demands the .zsync'
);
const linuxRequired = read(repoPaths.expand('{github}/actions/publish-release/action.yml'));
assert.ok(
	linuxRequired
		.slice(linuxRequired.indexOf('if has linux; then\n            required+=('))
		.split('\n        fi')[0]
		.includes(` ${ZSYNC} `),
	'the release refuses to publish without the .zsync'
);
passed++;

// Debian 12 has no stalonetray (removed from bookworm, back in trixie): the
// distribution sweep installed it unconditionally and failed on debian:12 every
// time. The check picks the first XEmbed tray apt can install, and finds the
// docked icon by its WM class, since trayer's 1-pixel spacer is not 1x1.
const distroCheck = read(repoPaths.expand('{tools.build}/linux/appimage/appimage-distro-check.sh'));
assert.ok(
	!/apt-get install[^\n]* stalonetray /.test(distroCheck),
	'no unconditional stalonetray install'
);
assert.ok(distroCheck.includes('"$tray" xdotool'), 'the chosen tray is the one installed');
// The docked icon is found by its WM class, the indicator id the tray creates
// with (menu.lua's INDICATOR_ID, the application slug): run the check's own
// filter on a tray tree under the class the sweep passes, so a stale literal
// class cannot pass.
{
	const { spawnSync } = require('node:child_process');
	const { bashExecutable } = require('../lib/host/git-bash.cjs');
	const slug = require('#products').name('app', 'slug');
	const filter = /icon="\$\(xwininfo -tree -id "\$tray_window" \| (grep [^\n]*?) \|\| true\)"/.exec(
		distroCheck
	);
	assert.ok(filter, 'the docked icon is found by a filter on the tray tree');
	assert.ok(
		read(require('#paths').rel('tools.build', 'linux/appimage/appimage-distro-sweep.sh')).includes(
			`"$STATUS_TITLE" "$ICON_CLASS"; then`
		),
		'the sweep passes the icon class'
	);
	const tree = `  0x1 "stalonetray": ("stalonetray" "stalonetray")  24x24+0+0\n     0x1a00003 "x": ("${slug}" "Luajit")  24x24+0+0\n`;
	const found = spawnSync(bashExecutable(), ['-c', `printf '%s' "$TREE" | ${filter[1]}`], {
		encoding: 'utf8',
		env: { ...process.env, TREE: tree, ICON_CLASS: slug }
	});
	assert.match(found.stdout, /^ +0x1a00003 /, 'the docked icon is found by its WM class');
}
assert.ok(!distroCheck.includes("grep -v ' 1x1+' | tail -n 1"), 'not by its size');
// The sweep proves the windows' binding where the field report failed: on Arch,
// with the host's GTK 3 and WebKitGTK 4.1 and no lua51-lgi, the start check of
// the windows finds nothing missing; on apt images the bundled lgi loads.
{
	const arch = distroCheck.slice(distroCheck.indexOf('if command -v pacman'));
	assert.ok(arch.length < distroCheck.length, 'the Arch branch exists');
	assert.ok(arch.indexOf('pacman -Sy --noconfirm --needed gtk3 webkit2gtk-4.1') >= 0);
	assert.ok(arch.indexOf('pacman -Q lua51-lgi') >= 0, 'the image must not bring its own lgi');
	assert.ok(arch.indexOf('require("core.ui.engine.gui_stack").windows_missing()') >= 0);
	assert.ok(
		distroCheck.indexOf('if command -v pacman') <
			distroCheck.indexOf('the desktop launch is checked on apt and pacman images only'),
		'the Arch branch runs before the exit of an image with neither apt nor pacman'
	);
	assert.ok(distroCheck.includes('fail "The bundled lgi does not load beside the host\'s GLib."'));
	assert.match(
		read(require('#paths').rel('tools.build', 'linux/appimage/appimage-distro-sweep.sh')),
		/archlinux:latest/
	);
}
if (process.platform === 'linux') {
	const { spawnSync } = require('node:child_process');
	const start = distroCheck.indexOf('xembed_tray_package() {');
	assert.ok(start >= 0, 'the tray chooser exists');
	const chooser = distroCheck.slice(start, distroCheck.indexOf('\n}\n', start) + 3);
	const fakeBin = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-tray-chooser-'));
	try {
		fs.writeFileSync(
			path.join(fakeBin, 'apt-cache'),
			'#!/bin/sh\necho "$2:"\ncase " $AVAILABLE " in\n\t*" $2 "*) echo "  Candidate: 1.0-1" ;;\n' +
				'\t*) echo "  Candidate: (none)" ;;\nesac\n',
			{ mode: 0o755 }
		);
		const choose = (available) =>
			spawnSync('/bin/sh', ['-c', `${chooser}\nxembed_tray_package`], {
				encoding: 'utf8',
				env: { PATH: `${fakeBin}:/usr/bin:/bin`, AVAILABLE: available }
			});
		const both = choose('stalonetray trayer');
		assert.equal(both.status, 0);
		assert.equal(both.stdout.trim(), 'stalonetray', 'stalonetray where the image has it');
		const bookworm = choose('trayer');
		assert.equal(bookworm.status, 0);
		assert.equal(bookworm.stdout.trim(), 'trayer', 'Debian 12 gets trayer');
		const neither = choose('');
		assert.notEqual(neither.status, 0, 'no tray is a refusal, not an empty install');
		assert.equal(neither.stdout, '');
	} finally {
		fs.rmSync(fakeBin, { recursive: true, force: true });
	}
}
passed++;

// The catalogue checks find the status window by the application's display
// name: a literal title went stale at the rename and the oldest-LTS smoke then
// saw no window. Run each script's own match on a window list titled with the
// manifest's name, under the variable each script binds it to.
{
	const { spawnSync } = require('node:child_process');
	const { bashExecutable } = require('../lib/host/git-bash.cjs');
	const display = require('#products').name('app', 'display');
	const { rel } = require('#paths');
	const identifiers = read(
		require('../lib/paths.cjs').sharedRel('core', 'text', '_generated', 'identifiers.sh')
	);
	assert.match(identifiers, new RegExp(`^ERGOPTI_APP_DISPLAY_NAME="${display}"$`, 'm'));
	const windows = `  0x1 (has no name): ()\n     0x2a00003 "${display}": ("luajit" "Luajit")  400x200+0+0\n`;
	for (const [script, variable] of [
		[rel('tools.build', 'linux/appimage/appimage-oldest-lts.sh'), 'ERGOPTI_APP_DISPLAY_NAME'],
		[rel('tools.build', 'linux/appimage/appimage-distro-check.sh'), 'STATUS_TITLE']
	]) {
		const match = /status_window="\$\(xwininfo [^|]*\|\s*(awk [^\n]*?)\)"/.exec(read(script));
		assert.ok(match, `${script} still finds the status window with awk`);
		const found = spawnSync(bashExecutable(), ['-c', `printf '%s' "$WINDOWS" | ${match[1]}`], {
			encoding: 'utf8',
			env: { ...process.env, WINDOWS: windows, [variable]: display }
		});
		assert.equal(found.stdout.trim(), '0x2a00003', `${script} finds the window titled ${display}`);
	}
	passed++;
}

console.log(`Linux AppImage portability: ${passed} checks passed.`);
