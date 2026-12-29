// tools/test/test-linux-launcher-deps.cjs

/**
 * ==============================================================================
 * MODULE: Linux Launcher Startup Guard
 * DESCRIPTION:
 * `apps/ergoptia/src/linux/install/ergopti-hotstrings` is the only thing standing
 * between a user who has installed the driver and a running daemon. It shipped
 * two defects that made it a wall instead of a door, and neither could be caught
 * by any Lua or AutoHotkey suite — a shell launcher belongs to no driver's test
 * runner, so it is guarded here.
 *
 * ROOT CAUSE 1 — A HARD FAILURE OVER A DEPENDENCY THE PROJECT REMOVED.
 * The launcher collected missing commands and exited 1 with
 * "Erreur : dépendances manquantes". `ydotool` was on that list, while
 * install.sh deliberately does NOT install it (the daemon writes /dev/uinput
 * itself; ydotool assumed a US layout, needed a root daemon and forked once per
 * event). So the supported install path produced a machine the launcher refused
 * to start on, and the user was told to install a package the driver stopped
 * using. NEITHER LIST IS HARDCODED HERE: both are parsed out of the two scripts,
 * so the rule keeps holding when the dependencies change, and it fails the day
 * someone adds a hard requirement the installer does not satisfy.
 *
 * ROOT CAUSE 2 — AN EXPORTED PATH TO A DIRECTORY THAT DOES NOT EXIST.
 * The launcher exported LUA_PATH over `${ERGOPTI_ROOT}/shared/`. The tree is
 * `_shared`, with an underscore, everywhere else — install.sh, the package
 * builder, the repo. It went unnoticed for so long because the daemon rebuilds
 * package.path from its own location before requiring anything, so the broken
 * entry was never the one that resolved a module: the export was decoration that
 * looked load-bearing. Every shared-tree path the launcher composes is therefore
 * resolved here and checked to exist, rather than read.
 *
 * The parses are floored: a regex that stopped matching would find nothing and
 * pass over nothing.
 *
 * ROOT CAUSE 3 — LIVE XKB WAS DECLARED OPTIONAL.
 * Capture resolves every evdev event through libxkbcommon and refuses to grab a
 * keyboard without it. A package that lists the library only as a recommendation
 * can therefore install successfully and ship a daemon that correctly refuses
 * to start. Each package recipe is checked against its native hard-dependency
 * syntax; PATH-only exposure in Nix is not accepted in place of the shared
 * library path used by LuaJIT FFI.
 *
 * ROOT CAUSE 4 — THREE PACKAGE COLUMNS PRETENDED TO COVER SIX MANAGERS.
 * zypper reused Fedora names while apk and xbps reused Arch names, so Alpine
 * requested `libxkbcommon` instead of the package that actually owns xkbcli.
 * A package-manager exit code was then accepted without re-probing the required
 * command or SONAME. The table and behavioral fixture below require every
 * manager/capability pair and prove that a false-success installer is rejected.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const { escapeRegExp } = require('../lib/text/text-escape.cjs');
const nativeRuntimeGenerator = require('../codegen/network/codegen-linux-native-runtime.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const DRIVER = path.join(ROOT, 'apps', 'ergoptia', 'src', 'linux');
// The installer's functions print through its message reader.
const MESSAGES_READER = require('./lib/shell-messages-fixture.cjs').readerSource();
// The installer sources the shared hosts before its functions; so do the fixtures.
const IDENTIFIERS_READER = `. ${JSON.stringify(
	bashPath(
		path.join(ROOT, 'apps', 'ergoptia', 'src', '_shared', 'core', 'text', 'data', 'identifiers.sh')
	)
)}\n`;
const LAUNCHER = path.join(DRIVER, 'install', 'ergopti-hotstrings');
const INSTALLER = path.join(DRIVER, 'install.sh');
const DEB_BUILDER = path.join(ROOT, 'tools', 'build', 'build-linux-deb.sh');
const RPM_BUILDER = path.join(ROOT, 'tools', 'build', 'build-linux-rpm.sh');
const PKGBUILD = path.join(ROOT, 'tools', 'build', 'PKGBUILD');
const NIX_FLAKE = path.join(ROOT, 'tools', 'build', 'nix', 'flake.nix');

const errors = [];

/** Reads a tracked script, or records why the whole guard cannot run. */
function readScript(abs, label) {
	if (!fs.existsSync(abs)) {
		errors.push(
			`${label} is missing at ${path.relative(ROOT, abs).split(path.sep).join('/')} — it moved, and this guard no longer covers it`
		);
		return '';
	}
	return fs.readFileSync(abs, 'utf8');
}

/** Drops whole-line shell comments so prose about a tool never counts as a use. */
function withoutComments(src) {
	return src
		.split(/\r?\n/)
		.filter((line) => !/^\s*#/.test(line))
		.join('\n');
}

const launcherSrc = readScript(LAUNCHER, 'the Linux launcher');
const installerSrc = readScript(INSTALLER, 'the Linux installer');
const debSrc = readScript(DEB_BUILDER, 'the Debian package builder');
const rpmSrc = readScript(RPM_BUILDER, 'the RPM package builder');
const pkgbuildSrc = readScript(PKGBUILD, 'the Arch PKGBUILD');
const nixSrc = readScript(NIX_FLAKE, 'the Nix flake');
const launcherCode = withoutComments(launcherSrc);
const installerCode = withoutComments(installerSrc);

// =========================================================
// =========================================================
// ======= 1/ No Hard Failure The Installer Ignores =======
// =========================================================
// =========================================================

// The launcher's hard-failure list: every command probed inside _check_deps,
// which is the function that ends in `exit 1`.
const checkDepsBody = (launcherCode.match(/_check_deps\(\)\s*\{([\s\S]*?)\n\}/) || [])[1] || '';
const launcherDeps = [...checkDepsBody.matchAll(/_has\s+([A-Za-z0-9_.-]+)/g)].map((m) => m[1]);

if (!/exit\s+1/.test(checkDepsBody)) {
	errors.push(
		'_check_deps() no longer exits 1 — either the function was renamed (this guard then measures an ' +
			'empty string) or a missing dependency stopped being fatal, in which case say so here.'
	);
}
if (launcherDeps.length < 2) {
	errors.push(
		`parsed ${launcherDeps.length} hard dependency(ies) out of the launcher — expected at least 2. ` +
			'The parser drifted, and a subset check over nothing passes forever.'
	);
}

// What install.sh actually provides: every command handed to _check_or_install,
// plus every _install_<name> helper that probes `command -v <name>` (a command
// installed by its own function rather than by the generic helper).
const installed = new Set(
	[...installerCode.matchAll(/_check_or_install\s+([A-Za-z0-9_.-]+)/g)].map((m) => m[1])
);
for (const m of installerCode.matchAll(/_install_([A-Za-z0-9_]+)\(\)/g)) {
	if (new RegExp(`command -v ${m[1]}\\b`).test(installerCode)) installed.add(m[1]);
}

if (installed.size < 3) {
	errors.push(
		`parsed ${installed.size} installed command(s) out of install.sh — expected at least 3; the parser drifted`
	);
}

const unmet = launcherDeps.filter((dep) => !installed.has(dep));
if (unmet.length > 0) {
	errors.push(
		`the launcher refuses to start without ${unmet.map((d) => `'${d}'`).join(', ')}, and install.sh does ` +
			'not install ' +
			(unmet.length > 1 ? 'them' : 'it') +
			'. A user who followed the supported install ' +
			'path then gets "Erreur : dépendances manquantes" and is told to install something the driver may ' +
			'no longer use. Either install it in install.sh, or stop making it fatal in the launcher.\n' +
			`      launcher requires: ${launcherDeps.join(', ')}\n` +
			`      install.sh installs: ${[...installed].sort().join(', ')}`
	);
}

const packageRows = [
	...installerCode.matchAll(
		/^\s*(apt|dnf|zypper|pacman|xbps|apk):([A-Za-z0-9_.-]+)\)\s+echo "([A-Za-z0-9_.+-]+)" ;;/gm
	)
];
const packageTable = new Map(packageRows.map((match) => [`${match[1]}:${match[2]}`, match[3]]));
const packageManagers = ['apt', 'dnf', 'zypper', 'pacman', 'xbps', 'apk'];
const requiredCapabilities = [
	'luajit',
	'notify-send',
	'sha256sum',
	'xkbcli',
	'libatspi.so.0',
	'secret-tool'
];
const nativePackages = {
	apt: ['libxkbcommon0', 'libxkbcommon-x11-0', 'libx11-6', 'libx11-xcb1'],
	dnf: ['libxkbcommon', 'libxkbcommon-x11', 'libX11', 'libX11-xcb'],
	zypper: ['libxkbcommon0', 'libxkbcommon-x11-0', 'libX11-6', 'libX11-xcb1'],
	pacman: ['libxkbcommon', 'libxkbcommon-x11', 'libx11', 'libx11'],
	xbps: ['libxkbcommon', 'libxkbcommon-x11', 'libX11', 'libX11'],
	apk: ['libxkbcommon', 'libxkbcommon-x11', 'libx11', 'libx11']
};
const nativeSonames = [
	'libxkbcommon.so.0',
	'libxkbcommon-x11.so.0',
	'libX11.so.6',
	'libX11-xcb.so.1'
];
for (const manager of packageManagers) {
	for (const [index, soname] of nativeSonames.entries()) {
		const actual = packageTable.get(`${manager}:${soname}`);
		if (actual !== nativePackages[manager][index])
			errors.push(
				`native runtime ${manager}:${soname} maps to ${actual}, expected ${nativePackages[manager][index]}`
			);
		if (!installerCode.includes(`_check_or_install_library ${soname}\n`))
			errors.push(`the installer never admits the native capability ${soname}`);
	}
}
if (packageRows.length !== packageTable.size) {
	errors.push('the required dependency table contains a duplicate manager/capability row');
}
for (const manager of packageManagers) {
	for (const capability of requiredCapabilities) {
		if (!packageTable.has(`${manager}:${capability}`)) {
			errors.push(`the required dependency table has no ${manager}:${capability} row`);
		}
	}
}

const expectedPackages = new Map([
	['apt:luajit', 'luajit'],
	['apt:notify-send', 'libnotify-bin'],
	['apt:sha256sum', 'coreutils'],
	['apt:xkbcli', 'libxkbcommon-tools'],
	['apt:libatspi.so.0', 'at-spi2-core'],
	['dnf:luajit', 'luajit'],
	['dnf:notify-send', 'libnotify'],
	['dnf:sha256sum', 'coreutils'],
	['dnf:xkbcli', 'libxkbcommon-utils'],
	['dnf:libatspi.so.0', 'at-spi2-core'],
	['zypper:luajit', 'luajit'],
	['zypper:notify-send', 'libnotify-tools'],
	['zypper:sha256sum', 'coreutils'],
	['zypper:xkbcli', 'libxkbcommon-tools'],
	['zypper:libatspi.so.0', 'at-spi2-core'],
	['pacman:luajit', 'luajit'],
	['pacman:notify-send', 'libnotify'],
	['pacman:sha256sum', 'coreutils'],
	['pacman:xkbcli', 'libxkbcommon'],
	['pacman:libatspi.so.0', 'at-spi2-core'],
	['xbps:luajit', 'LuaJIT'],
	['xbps:notify-send', 'libnotify'],
	['xbps:sha256sum', 'coreutils'],
	['xbps:xkbcli', 'libxkbcommon-tools'],
	['xbps:libatspi.so.0', 'at-spi2-core'],
	['apk:luajit', 'luajit'],
	['apk:notify-send', 'libnotify'],
	['apk:sha256sum', 'coreutils'],
	['apk:xkbcli', 'xkbcli'],
	['apk:libatspi.so.0', 'at-spi2-core'],
	// The package that ships /usr/bin/secret-tool on each distribution (checked
	// against the distribution indexes: Debian and openSUSE split the command).
	['apt:secret-tool', 'libsecret-tools'],
	['dnf:secret-tool', 'libsecret'],
	['zypper:secret-tool', 'secret-tool'],
	['pacman:secret-tool', 'libsecret'],
	['xbps:secret-tool', 'libsecret'],
	['apk:secret-tool', 'libsecret'],
	// Both clipboard tools, as every package requires them (checked against the
	// distribution indexes).
	['apt:xclip', 'xclip'],
	['dnf:xclip', 'xclip'],
	['zypper:xclip', 'xclip'],
	['pacman:xclip', 'xclip'],
	['xbps:xclip', 'xclip'],
	['apk:xclip', 'xclip'],
	['apt:wl-copy', 'wl-clipboard'],
	['dnf:wl-copy', 'wl-clipboard'],
	['zypper:wl-copy', 'wl-clipboard'],
	['pacman:wl-copy', 'wl-clipboard'],
	['xbps:wl-copy', 'wl-clipboard'],
	['apk:wl-copy', 'wl-clipboard']
]);
// Remote API keys are refused without the secret service command, so the
// installer admits it like every other required command.
for (const command of ['xclip', 'wl-copy']) {
	if (!new RegExp(`^_check_or_install ${command}$`, 'm').test(installerCode)) {
		errors.push(
			`the installer never admits ${command} (the clipboard the injector pastes through)`
		);
	}
}
if (!/^_check_or_install secret-tool$/m.test(installerCode)) {
	errors.push('the installer never admits secret-tool (remote API keys)');
}
for (const [dependency, expectedPackage] of expectedPackages) {
	const actualPackage = packageTable.get(dependency);
	if (actualPackage !== expectedPackage) {
		errors.push(
			`install.sh maps ${dependency} to '${actualPackage || '<missing>'}', expected '${expectedPackage}'`
		);
	}
}

const dependencyFunctions =
	(installerSrc.match(
		/(_required_dependency_package\(\)\s*\{[\s\S]*?)(?=\nif \$SKIP_DEPS; then)/
	) || [])[1] || '';
if (
	!dependencyFunctions.includes('_required_dependency_package()') ||
	!dependencyFunctions.includes('_install_required_package()') ||
	!dependencyFunctions.includes('_check_or_install()')
) {
	errors.push(
		'the dependency function fixture is incomplete; behavioral postcondition proof did not run'
	);
} else {
	const fixtureRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-linux-deps-'));
	const fakeManager = path.join(fixtureRoot, 'apk');
	const bash = bashExecutable();
	try {
		fs.writeFileSync(
			fakeManager,
			'#!/bin/bash\n' +
				'if [ "${ERGOPTI_FAKE_PROVIDE:-0}" = "1" ]; then\n' +
				'\tprintf \'#!/bin/bash\\nexit 0\\n\' > "${ERGOPTI_FAKE_BIN}/xkbcli"\n' +
				'\t/bin/chmod 0755 "${ERGOPTI_FAKE_BIN}/xkbcli"\n' +
				'fi\n' +
				'exit 0\n',
			'utf8'
		);
		fs.chmodSync(fakeManager, 0o755);
		const harness =
			'set -u\n' +
			MESSAGES_READER +
			IDENTIFIERS_READER +
			'_detect_pkg_manager() { echo apk; }\n' +
			'sudo() { "$@"; }\n' +
			dependencyFunctions +
			'\n_check_or_install xkbcli\n';
		const runFixture = (provide) =>
			spawnSync(bash, ['-s'], {
				input: harness,
				encoding: 'utf8',
				env: {
					...process.env,
					ERGOPTI_FAKE_BIN: bashPath(fixtureRoot),
					ERGOPTI_FAKE_PROVIDE: provide ? '1' : '0',
					PATH: bashPath(fixtureRoot)
				}
			});
		const falseSuccess = runFixture(false);
		if (falseSuccess.status === 0) {
			errors.push(
				'a package manager that exits 0 without providing xkbcli still passes the installer'
			);
		}
		const realSuccess = runFixture(true);
		if (realSuccess.status !== 0) {
			errors.push(
				`the dependency fixture installed xkbcli but the installer rejected it: ` +
					`${(realSuccess.stderr || realSuccess.error?.message || '').trim()}`
			);
		}
	} finally {
		fs.rmSync(fixtureRoot, { recursive: true, force: true });
	}
	// An installer's exit code cannot substitute for loading the exact native ABI.
	// The fake LuaJIT records both admission attempts and rejects any different SONAME.
	const nativeFixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-native-deps-'));
	try {
		const provideScript =
			'#!/bin/bash\n' +
			'[ "${@: -1}" = "$ERGOPTI_EXPECTED_PACKAGE" ] || exit 9\n' +
			'if [ "$ERGOPTI_FAKE_PROVIDE" = 1 ]; then : > "$ERGOPTI_FAKE_PRESENT"; fi\n';
		for (const binary of ['apt-get', 'dnf', 'zypper', 'pacman', 'xbps-install', 'apk']) {
			fs.writeFileSync(path.join(nativeFixture, binary), provideScript);
			fs.chmodSync(path.join(nativeFixture, binary), 0o755);
		}
		fs.writeFileSync(
			path.join(nativeFixture, 'luajit'),
			'#!/bin/bash\n' +
				'printf "%s\\n" "$2" >> "$ERGOPTI_PROBE_LOG"\n' +
				'[[ "$2" == *"ffi.load(\'$ERGOPTI_EXPECTED_SONAME\')"* ]] || exit 8\n' +
				'[ -f "$ERGOPTI_FAKE_PRESENT" ]\n'
		);
		fs.chmodSync(path.join(nativeFixture, 'luajit'), 0o755);
		for (const manager of packageManagers) {
			for (const [index, soname] of nativeSonames.entries()) {
				for (const provide of [false, true]) {
					const present = path.join(nativeFixture, 'present');
					const log = path.join(nativeFixture, 'probes');
					fs.rmSync(present, { force: true });
					fs.rmSync(log, { force: true });
					const result = spawnSync(bash, ['-s'], {
						input:
							`set -u\n${MESSAGES_READER}${IDENTIFIERS_READER}_detect_pkg_manager() { echo ${manager}; }\nsudo() { "$@"; }\n` +
							dependencyFunctions +
							`\n_check_or_install_library ${soname}\n`,
						encoding: 'utf8',
						env: {
							...process.env,
							PATH: bashPath(nativeFixture),
							ERGOPTI_EXPECTED_PACKAGE: nativePackages[manager][index],
							ERGOPTI_EXPECTED_SONAME: soname,
							ERGOPTI_FAKE_PRESENT: bashPath(present),
							ERGOPTI_PROBE_LOG: bashPath(log),
							ERGOPTI_FAKE_PROVIDE: provide ? '1' : '0'
						}
					});
					if ((result.status === 0) !== provide)
						errors.push(
							`native ${manager}:${soname} admission ${provide ? 'rejected a present ABI' : 'accepted a missing ABI'}: ${result.stderr || result.error || ''}`
						);
					const probes = fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n') : [];
					if (
						probes.length !== 2 ||
						probes.some((probe) => !probe.includes(`ffi.load('${soname}')`))
					)
						errors.push(
							`native ${manager}:${soname} did not re-probe the exact library after installation`
						);
				}
			}
		}
	} finally {
		fs.rmSync(nativeFixture, { recursive: true, force: true });
	}
}

// =========================================================
// =========================================================
// ======= 2/ Every Exported Path Exists =======
// =========================================================
// =========================================================

// The launcher composes its paths from shell variables, so they are resolved the
// way the shell resolves them: in order, following the same assignments. The
// launcher has one root, the tree it lives in (section 2b), so the clone resolves
// every path it exports.
const vars = new Map([['SCRIPT_DIR', path.dirname(LAUNCHER)]]);
// The two names of the shared tree, which the launcher sources.
for (const [, name, value] of fs
	.readFileSync(path.join(DRIVER, 'core', 'fs', 'engine', 'common_folder.sh'), 'utf8')
	.matchAll(/^([A-Z_]+)='([^']+)'$/gm))
	vars.set(name, value);

for (const line of launcherCode.split(/\r?\n/)) {
	// NAME="$(cd "${OTHER}/rel" && pwd -P)" — a walk relative to a known directory.
	let m = line.match(/^\s*([A-Z_]+)="\$\(cd "\$\{([A-Z_]+)\}\/([^"]*)"\s*&&\s*pwd -P\)"/);
	if (m && vars.has(m[2])) {
		vars.set(m[1], path.resolve(vars.get(m[2]), m[3]));
		continue;
	}
	// NAME="${OTHER}" or NAME="${OTHER}/suffix" — a plain composition.
	m = line.match(/^\s*([A-Z_]+)="\$\{([A-Z_]+)\}([^"$]*)"/);
	if (m && vars.has(m[2])) {
		vars.set(m[1], path.join(vars.get(m[2]), m[3]));
	}
	// NAME="${ROOT}/${FOLDER}": the shared tree under either of its names. The
	// launcher keeps the first one that is there, and so does this reading.
	m = line.match(/^\s*([A-Z_]+)="\$\{([A-Z_]+)\}\/\$\{([A-Z_]+)\}"/);
	if (m && vars.has(m[2]) && vars.has(m[3]) && !fs.existsSync(vars.get(m[1]) ?? '')) {
		vars.set(m[1], path.join(vars.get(m[2]), vars.get(m[3])));
	}
}

// The launcher exports a literal ';;' when a root holds a Lua pattern
// character (ERGOPTI_LITERAL_* then carry the roots); the composed export is
// the one that names the trees.
const exportLines = launcherCode.match(/^\s*(?:\*\)\s*)?export LUA_PATH=.*$/gm) || [];
const exportLine = exportLines.find((line) => /\$\{[A-Z_]+\}/.test(line)) || exportLines[0] || '';
if (exportLine === '') {
	errors.push(
		'no `export LUA_PATH=` line found in the launcher — the daemon would inherit whatever LUA_PATH the session had'
	);
}

const referenced = [...new Set([...exportLine.matchAll(/\$\{([A-Z_]+)\}/g)].map((m) => m[1]))];
if (referenced.length < 2) {
	errors.push(
		`the exported LUA_PATH references ${referenced.length} variable(s) — expected at least 2 (the driver ` +
			'tree and the shared tree). The parser drifted, and an existence check over nothing passes forever.'
	);
}

for (const name of referenced) {
	const resolved = vars.get(name);
	if (!resolved) {
		errors.push(
			`LUA_PATH is built from \${${name}}, which no assignment in the launcher defines — it expands to the empty string`
		);
		continue;
	}
	// An absolute install path cannot be checked from a clone; the checkout branch can.
	if (!resolved.startsWith(ROOT)) continue;
	if (!fs.existsSync(resolved)) {
		errors.push(
			`${name} resolves to ${path.relative(ROOT, resolved).split(path.sep).join('/')}, which does not ` +
				'exist. LUA_PATH would carry an entry that can never match, and the failure is invisible: the ' +
				'daemon rebuilds package.path from its own location, so a broken export looks harmless right up ' +
				'until something relies on it.'
		);
	}
}

// =========================================================
// =========================================================
// ======= 2b/ A Clone Run Runs The Clone =======
// =========================================================
// =========================================================

// (launcher-runs-its-own-tree) The launcher once preferred /usr/lib/ergopti
// whenever that directory existed, so a run from a clone on a machine with a
// package installed ran the package instead. No test can create /usr/lib/ergopti,
// so the rule is held twice: the code names no other tree, and a copy of the
// launcher placed in a scratch clone execs that clone's entry file and nothing else.
if (/\/usr\/lib\/ergopti/.test(launcherCode))
	errors.push(
		'the launcher names /usr/lib/ergopti: it must run the tree it lives in, so a clone run never runs an installed package'
	);
{
	const clone = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-launcher-clone-'));
	try {
		const driver = path.join(clone, 'ergopti_plus', 'linux');
		for (const rel of ['install', 'stub'])
			fs.mkdirSync(path.join(driver, rel), { recursive: true });
		fs.mkdirSync(path.join(clone, 'ergopti_plus', '_shared', 'lua'), { recursive: true });
		const copied = path.join(driver, 'install', 'ergopti-hotstrings');
		fs.copyFileSync(LAUNCHER, copied);
		fs.chmodSync(copied, 0o755);
		fs.copyFileSync(
			path.join(DRIVER, 'install', 'messages.sh'),
			path.join(driver, 'install', 'messages.sh')
		);
		// The names of the shared tree come from the file the launcher reads.
		const names = path.join('core', 'fs', 'engine', 'common_folder.sh');
		fs.mkdirSync(path.dirname(path.join(driver, names)), { recursive: true });
		fs.copyFileSync(path.join(DRIVER, names), path.join(driver, names));
		// The sentences it prints come from the generated catalogue beside install/.
		fs.cpSync(
			path.join(DRIVER, '_generated', 'shell_messages'),
			path.join(driver, '_generated', 'shell_messages'),
			{ recursive: true }
		);
		fs.writeFileSync(path.join(driver, 'ergopti_hotstrings.lua'), 'return true\n');
		for (const name of ['luajit', 'notify-send'])
			fs.writeFileSync(
				path.join(driver, 'stub', name),
				'#!/bin/bash\nprintf \'%s\\n\' "$0" "$@" "LUA_PATH=$LUA_PATH"\n',
				{ mode: 0o755 }
			);
		// Git Bash reads a POSIX PATH; its own tools stay reachable after the stubs.
		const systemPath = process.platform === 'win32' ? '/usr/bin:/bin' : process.env.PATH || '';
		const run = spawnSync(bashExecutable(), [bashPath(copied), '--tray'], {
			encoding: 'utf8',
			env: { ...process.env, PATH: bashPath(path.join(driver, 'stub')) + ':' + systemPath }
		});
		const lines = (run.stdout || '').split('\n');
		const realDriver = bashPath(fs.realpathSync(driver));
		if (run.status !== 0 || !lines[0].endsWith('/stub/luajit'))
			errors.push(
				`the launcher copied into a clone did not exec its luajit (exit ${run.status}): ${run.stderr}`
			);
		else if (lines[1] !== realDriver + '/ergopti_hotstrings.lua' || lines[2] !== '--tray')
			errors.push(
				`the launcher copied into a clone ran ${lines[1]} ${lines[2]}, not that clone's entry file`
			);
		else if (!lines[3].startsWith(`LUA_PATH=${realDriver}/?.lua;`))
			errors.push(`the launcher copied into a clone exported ${lines[3]}, not that clone's tree`);
	} finally {
		fs.rmSync(clone, { recursive: true, force: true });
	}
}

// =========================================================
// =========================================================
// ======= 3/ Live XKB Is A Runtime Dependency =======
// =========================================================
// =========================================================

const debDepends = (debSrc.match(/^Depends:\s*(.+)$/m) || [])[1] || '';
if (!/(?:^|,\s*)libxkbcommon0(?:\s|,|$)/.test(debDepends)) {
	errors.push('the Debian Depends line must require libxkbcommon0 for LuaJIT FFI capture');
}
if (!/(?:^|,\s*)libxkbcommon-tools(?:\s|,|$)/.test(debDepends)) {
	errors.push(
		'the Debian Depends line must require libxkbcommon-tools to obtain the session keymap'
	);
}
if (!/(?:^|,\s*)at-spi2-core(?:\s|,|$)/.test(debDepends)) {
	errors.push('the Debian Depends line must require at-spi2-core for secure-field detection');
}

// A rich dependency (openSUSE or Fedora) names both packages; either one counts.
const rpmRequires = new Set(
	[...rpmSrc.matchAll(/^Requires:\s*(.+?)\s*$/gm)].flatMap((m) =>
		m[1].replace(/^\((.*)\)$/, '$1').split(/\s+or\s+/)
	)
);
// One .rpm installs on Fedora and openSUSE: a Fedora-only name in Requires made
// zypper refuse the package (Tumbleweed and Leap 15.6 carry none of
// libxkbcommon-utils, systemd-udev, libayatana-appindicator-gtk3, libX11...).
for (const requirement of [
	'(libxkbcommon0 or libxkbcommon)',
	'(libxkbcommon-tools or libxkbcommon-utils)',
	'(udev or systemd-udev)',
	'(libayatana-appindicator3-1 or libayatana-appindicator-gtk3)',
	'(typelib-1_0-WebKit2-4_1 or webkit2gtk4.1)',
	'(libX11-6 or libX11)',
	// The command itself: an or would be met on openSUSE by libsecret-1-0 or
	// polkit, which other packages pull in, and never install the command.
	'/usr/bin/secret-tool',
	'/usr/bin/pkexec'
]) {
	if (!new RegExp(`^Requires:\\s+${escapeRegExp(requirement)}$`, 'm').test(rpmSrc))
		errors.push(`the RPM spec does not require ${requirement} (Fedora and openSUSE)`);
}
for (const fedoraOnly of ['libsecret', 'polkit', 'libxkbcommon-utils', 'systemd-udev']) {
	if (new RegExp(`^Requires:\\s+${fedoraOnly}$`, 'm').test(rpmSrc))
		errors.push(`the RPM spec requires the Fedora-only name ${fedoraOnly} alone`);
}
if (!rpmRequires.has('libxkbcommon')) {
	errors.push('the RPM spec must Require libxkbcommon for LuaJIT FFI capture');
}
if (!rpmRequires.has('libxkbcommon-utils')) {
	errors.push('the RPM spec must Require libxkbcommon-utils to obtain the session keymap');
}
if (!rpmRequires.has('at-spi2-core')) {
	errors.push('the RPM spec must Require at-spi2-core for secure-field detection');
}

const archDepends = (pkgbuildSrc.match(/^depends=\(([^\n]*)\)$/m) || [])[1] || '';
if (!/(?:^|\s)'libxkbcommon'(?:\s|$)/.test(archDepends)) {
	errors.push("the Arch depends() array must include 'libxkbcommon' as a hard dependency");
}
if (!/(?:^|\s)'at-spi2-core'(?:\s|$)/.test(archDepends)) {
	errors.push("the Arch depends() array must include 'at-spi2-core' as a hard dependency");
}

const nixLibraryPath =
	(nixSrc.match(/--prefix LD_LIBRARY_PATH[\s\S]*?makeLibraryPath[\s\S]*?\[([\s\S]*?)\]\)}/) ||
		[])[1] || '';
if (!/\blibxkbcommon\b/.test(nixLibraryPath)) {
	errors.push('the Nix wrapper must expose libxkbcommon through LD_LIBRARY_PATH, not PATH alone');
}
if (!/\bat-spi2-core\b/.test(nixLibraryPath)) {
	errors.push('the Nix wrapper must expose at-spi2-core through LD_LIBRARY_PATH');
}
const nixBinPath =
	(nixSrc.match(/--prefix PATH[\s\S]*?makeBinPath[\s\S]*?\[([\s\S]*?)\]\)}/) || [])[1] || '';
if (!/\blibxkbcommon\b/.test(nixBinPath)) {
	errors.push('the Nix wrapper must expose xkbcli from libxkbcommon through PATH');
}
if (!/\blibsecret\b/.test(nixBinPath)) {
	errors.push('the Nix wrapper must expose secret-tool from libsecret through PATH');
}

const packageDependencyChecks = [debDepends, rpmRequires, archDepends, nixLibraryPath, nixBinPath];
if (packageDependencyChecks.some((value) => value == null || value === '' || value.size === 0)) {
	errors.push(
		'one or more XKB package dependency parsers matched nothing — the guard is not allowed to pass vacuously'
	);
}

// Exercise actual generator outputs, including the metadata read by native packagers.
// Independent historical floors keep a catalogue edit from quietly dropping old requirements.
const preservedRequirements = {
	deb: [
		...'xclip, libnotify-bin, libxkbcommon0, libxkbcommon-tools, at-spi2-core, pkexec, kmod, udev, libayatana-appindicator3-1, login, passwd, util-linux, lua-lgi, gir1.2-webkit2-4.1'.split(
			', '
		),
		'libsecret-tools',
		// The private runtime ships no certificate store: a machine without this
		// package (a minimal Debian) starts the app and fails every HTTPS request.
		'ca-certificates'
	],
	rpm: [
		'xclip',
		'libnotify',
		'libxkbcommon',
		'libxkbcommon-utils',
		'at-spi2-core',
		'polkit',
		'kmod',
		'systemd-udev',
		'libayatana-appindicator-gtk3',
		'shadow-utils',
		'util-linux',
		'libsecret',
		'ca-certificates'
	],
	// secret-tool: remote API keys are refused without the secret service, so
	// the packages depend on it as install.sh does, never only recommend it.
	arch: ['xclip', 'libnotify', 'libxkbcommon', 'at-spi2-core', 'libsecret', 'ca-certificates'],
	nix_library_path: ['libayatana-appindicator', 'gtk3', 'glib', 'libxkbcommon', 'at-spi2-core']
};
// The .deb, the .rpm and the Arch repack carry the AppImage's private runtime (owned runtimes,
// PIN): a host package for any of these would let the host decide what runs.
const privateRuntimePackages = {
	deb: ['luajit (>= 2.1)', 'curl', 'lua-luv', 'openssl', 'sqlite3', 'libssl3t64 | libssl3'],
	rpm: ['luajit >= 2.1', 'curl', 'openssl', 'sqlite'],
	// The Arch recipe repacks the release tarball, which carries the same prefix.
	// glib-networking is the host's: the prefix carries no GIO module, since one
	// loads into the host GLib inside the daemon.
	arch: ['luajit', 'lua51-luv', 'curl', 'openssl', 'sqlite']
};
try {
	const data = JSON.parse(fs.readFileSync(path.join(ROOT, nativeRuntimeGenerator.SOURCE), 'utf8'));
	const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');
	const generated = nativeRuntimeGenerator.render(data, read);
	const registry = require('../build/generators.cjs').GENERATORS.find(
		(entry) => entry.script === 'codegen/network/codegen-linux-native-runtime.cjs'
	);
	if (!registry || registry.outputs.length !== Object.keys(generated).length)
		errors.push('the generator registry does not own every native runtime projection');
	for (const [file, output] of Object.entries(generated)) {
		if (read(file) !== output) errors.push(`native runtime projection drift: ${file}`);
		if (!registry?.outputs.includes(file))
			errors.push(`native runtime projection has no execution owner: ${file}`);
	}
	for (const [format, floors] of Object.entries(preservedRequirements)) {
		const actual = nativeRuntimeGenerator.requirements(data, format);
		for (const requirement of floors)
			if (!actual.includes(requirement))
				errors.push(`${format} dropped historical requirement ${requirement}`);
		for (const owned of privateRuntimePackages[format] || [])
			if (actual.includes(owned))
				errors.push(`${format} depends on the host ${owned} instead of its private runtime`);
		// Every dialog is Ergopti's own GTK window (linux/core/ui/ui/dialog_host.lua):
		// no package may pull the host's dialog programs back in.
		for (const dialog of ['zenity', 'kdialog'])
			if (actual.includes(dialog))
				errors.push(`${format} depends on the host ${dialog} instead of the owned dialog host`);
		if (actual.some((pkg) => /xvfb|x11-xkb-utils|(?:^|-)dev(?:el)?$|xkbcomp|setxkbmap/i.test(pkg)))
			errors.push(`${format} leaked validation or development packages into end-user requirements`);
	}
	for (const [format, manager] of [
		['deb', 'apt'],
		['rpm', 'dnf'],
		['arch', 'pacman']
	]) {
		const actual = nativeRuntimeGenerator.requirements(data, format);
		for (const pkg of nativePackages[manager])
			if (!actual.includes(pkg))
				errors.push(`${format} metadata does not require native package ${pkg}`);
	}
	if (!nixLibraryPath.includes('xorg.libX11'))
		errors.push('Nix does not expose both native X11 libraries through LD_LIBRARY_PATH');
	const changed = structuredClone(data);
	changed.libraries.x11.soname = 'libX11.so.7';
	changed.libraries.x11.packages.apt = 'libx11-7';
	changed.libraries.x11.packages.dnf = 'libX11-next';
	changed.libraries.x11.packages.pacman = 'libx11-next';
	changed.libraries.x11.nix_package = 'xorg.libX11Next';
	const changedOutputs = nativeRuntimeGenerator.render(changed, read);
	if (
		!changedOutputs[nativeRuntimeGenerator.LUA_OUTPUT].includes('libX11.so.7') ||
		!changedOutputs['apps/ergoptia/src/linux/install.sh'].includes(
			'_check_or_install_library libX11.so.7'
		) ||
		!changedOutputs['tools/build/build-linux-deb.sh'].includes('libx11-7') ||
		!changedOutputs['tools/build/build-linux-rpm.sh'].includes('libX11-next') ||
		!changedOutputs['tools/build/PKGBUILD'].includes('libx11-next') ||
		!changedOutputs['tools/build/nix/flake.nix'].includes('xorg.libX11Next')
	)
		errors.push(
			'a catalogue change failed to reach the actual FFI, installer and package projection'
		);
	for (const mutate of [
		(value) => {
			delete value.libraries.x11.packages.apk;
		},
		(value) => {
			value.libraries.x11.packages.apk = 'libx11;touch /tmp/injected';
		},
		(value) => {
			value.libraries.x11.soname = "libX11.so.6'); os.execute('x')";
		}
	]) {
		const invalid = structuredClone(data);
		mutate(invalid);
		let rejected = false;
		try {
			nativeRuntimeGenerator.render(invalid, read);
		} catch {
			rejected = true;
		}
		if (!rejected)
			errors.push('the native runtime generator accepted an incomplete or executable catalogue');
	}
} catch (error) {
	errors.push(`native runtime projection proof failed: ${error.stack}`);
}

// =========================================================
// =========================================================
// ======= 4/ GNOME Tray Host Is Never Claimed Without Its Files =======
// =========================================================
// =========================================================

// openSUSE, Alpine and Void package no AppIndicator extension. The installer
// used to "install" a name those archives do not carry, then write the GNOME
// setting for an extension that was not on disk and print « enabled at the next
// login »: the next login showed no icon and nothing had said why.
const gnomeTrayFunctions =
	(installerSrc.match(
		/(GNOME_TRAY_EXTENSION="[\s\S]*?_ensure_gnome_tray_host\(\) \{[\s\S]*?\n\})\n/
	) || [])[1] || '';
if (!gnomeTrayFunctions.includes('_gnome_tray_extension_installed()')) {
	errors.push('the GNOME tray host fixture is incomplete; its postcondition proof did not run');
} else {
	const gnomeFixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-gnome-tray-'));
	const bash = bashExecutable();
	try {
		const bin = path.join(gnomeFixture, 'bin');
		fs.mkdirSync(bin);
		// The running shell knows no extension and refuses to enable one, as it
		// does for a package installed during the session or none at all.
		fs.writeFileSync(
			path.join(bin, 'gnome-extensions'),
			'#!/bin/bash\n[ "$1" = list ] && exit 0\nexit 2\n'
		);
		fs.writeFileSync(
			path.join(bin, 'gsettings'),
			'#!/bin/bash\nif [ "$1" = get ]; then echo "@as []"; exit 0; fi\n' +
				'printf "%s\\n" "$*" >> "$ERGOPTI_GSETTINGS_LOG"\n'
		);
		for (const name of ['gnome-extensions', 'gsettings']) fs.chmodSync(path.join(bin, name), 0o755);
		for (const [manager, onDisk, expectWritten, expectInstall] of [
			['zypper', false, false, null],
			['apk', false, false, null],
			['xbps', false, false, null],
			['dnf', false, false, 'gnome-shell-extension-appindicator'],
			['dnf', true, true, 'gnome-shell-extension-appindicator'],
			['zypper', true, true, null]
		]) {
			const home = path.join(gnomeFixture, `home-${manager}-${onDisk}`);
			const extension = path.join(
				home,
				'.local',
				'share',
				'gnome-shell',
				'extensions',
				'appindicatorsupport@rgcjonas.gmail.com'
			);
			fs.mkdirSync(home, { recursive: true });
			if (onDisk) {
				fs.mkdirSync(extension, { recursive: true });
				fs.writeFileSync(path.join(extension, 'metadata.json'), '{}');
			}
			const gsettingsLog = path.join(gnomeFixture, `gsettings-${manager}-${onDisk}`);
			const installLog = path.join(gnomeFixture, `install-${manager}-${onDisk}`);
			const result = spawnSync(bash, ['-s'], {
				input:
					`set -u\n${MESSAGES_READER}${IDENTIFIERS_READER}_detect_pkg_manager() { echo ${manager}; }\n` +
					'_install_required_package() { printf "%s\\n" "$2" >> "$ERGOPTI_INSTALL_LOG"; return 1; }\n' +
					dependencyFunctions.replace(/\n_install_required_package\(\) \{[\s\S]*?\n\}\n/, '\n') +
					'\n' +
					gnomeTrayFunctions +
					'\n_ensure_gnome_tray_host\n',
				encoding: 'utf8',
				env: {
					...process.env,
					HOME: bashPath(home),
					XDG_DATA_HOME: '',
					XDG_DATA_DIRS: bashPath(path.join(gnomeFixture, 'no-system-data')),
					XDG_CURRENT_DESKTOP: 'GNOME',
					LC_ALL: 'C',
					PATH: `${bashPath(bin)}:/usr/bin:/bin`,
					ERGOPTI_GSETTINGS_LOG: bashPath(gsettingsLog),
					ERGOPTI_INSTALL_LOG: bashPath(installLog)
				}
			});
			const label = `GNOME tray host on ${manager} (extension ${onDisk ? 'on disk' : 'absent'})`;
			if (result.status !== 0) {
				errors.push(`${label}: the installer step failed: ${result.stderr || result.error}`);
				continue;
			}
			const written = fs.existsSync(gsettingsLog);
			if (written !== expectWritten) {
				errors.push(
					`${label}: the next-login setting was ${written ? 'written' : 'not written'}, expected ${expectWritten ? 'written' : 'not written'}`
				);
			}
			const installed = fs.existsSync(installLog)
				? fs.readFileSync(installLog, 'utf8').trim()
				: null;
			if (!onDisk && installed !== expectInstall) {
				errors.push(`${label}: installed '${installed}', expected '${expectInstall}'`);
			}
			if (!expectWritten && !result.stderr.includes('extensions.gnome.org/extension/615/')) {
				errors.push(`${label}: the user was not sent to the extension's page: ${result.stderr}`);
			}
			if (/next login/i.test(result.stdout) !== expectWritten) {
				errors.push(
					`${label}: the next-login claim does not match what was written: ${result.stdout}`
				);
			}
		}
	} finally {
		fs.rmSync(gnomeFixture, { recursive: true, force: true });
	}
}

// =========================================================
// =========================================================
// ======= 5/ Report =======
// =========================================================
// =========================================================

if (errors.length > 0) {
	console.error(
		'\x1b[31m[FAIL] the Linux launcher cannot start where install.sh leaves a machine:\x1b[0m'
	);
	for (const e of errors) console.error(`  - ${e}`);
	process.exit(1);
}

console.log(
	`\x1b[32m[OK] launcher hard-requires ${launcherDeps.length} command(s), all installed by install.sh; ` +
		`${referenced.length} exported LUA_PATH root(s) resolve to real directories; ` +
		`4 package recipe(s) hard-provide live XKB; 24 native mappings and 48 library admission trials pass.\x1b[0m`
);
