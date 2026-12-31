// tools/test/test-linux-package-layout.cjs

/**
 * ==============================================================================
 * MODULE: Linux Package-Layout Guard
 * DESCRIPTION:
 * Regression guard for the Linux packaging runtime layout, across all four
 * formats: .deb, .rpm, AppImage and Flatpak. Each installs the driver into a
 * runtime root and generates a launcher that boots the daemon from that same
 * root (via the exec'd entry script plus a LUA_PATH rooted at the shared tree).
 * If the install directory and the launcher's boot path ever diverge — one
 * bumped without the other — the installed package silently fails to start,
 * exactly the class of drift the macOS bundle-layout guard catches for the .app.
 *
 * ROOT CAUSE ENCODED:
 * The runtime root, the exec'd bundle entry, and the LUA_PATH shared root must
 * agree WITHIN each packager. The prefix itself is per-format and legitimately
 * differs (/usr/lib/ergopti for the system packages, /app/lib/ergopti for the
 * Flatpak, a relocatable $HERE/usr/lib/ergopti for the AppImage), so each root
 * is declared per entry and every check runs against that entry's own root.
 * This guard fails if a packager moves its install root without updating its
 * wrapper, re-introduces a legacy static/drivers prefix, ships a systemd unit it
 * declared it would not, or points a launcher somewhere it staged nothing.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
// The command and its systemd unit bear the application's name.
const COMMAND = require('../lib/product/products.cjs').name('app', 'slug');
const path = require('path');
const pipeline = require('./ci-pipeline.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
// The shared build and publication actions the Linux lane and the release call.
const ACTION = (name) => `${repoPaths.rel('github')}/actions/${name}/action.yml`;

const ROOT = repoPaths.REPO_ROOT;
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');

// Canonical runtime layout every Linux packager must agree on.
const SHARED_LUA_EXPR = '$DRIVER_ROOT/_shared'; // LUA_PATH shared root, relative to the driver root
const SERVICE_UNIT = `usr/lib/systemd/user/${COMMAND}.service`; // systemd user unit path
const SERVICE_EXEC = 'ExecStart=/usr/bin/ergoptia'; // the unit must boot via the wrapper

// Pre-reorg prefix that must never reappear in a packager (mirror of the macOS guard).
const LEGACY_PREFIXES = ['static/drivers'];

// Every packager that produces an installable artifact and stages the layout.
//
// The install PREFIX is per-format and legitimately differs — an AppImage is
// relocatable and only knows where it was mounted, a Flatpak owns /app — so the
// invariant this guard enforces is not one literal path. It is that each
// packager's wrapper agrees with its OWN payload: the tree is staged under the
// declared root, DRIVER_ROOT names that same root, the entry point is exec'd
// from under it, and the shared tree hangs off it. A packager whose wrapper
// points somewhere it never staged anything is the failure being caught, and
// pinning one prefix could only ever catch it for the two system packages.
//
// `systemdUnit` is declared rather than inferred: a .deb silently losing its
// unit must fail here, while an AppImage has nowhere to install one.
const PACKAGERS = [
	{
		label: '.deb',
		rel: repoPaths.expand('{tools.build}/linux/build-linux-deb.sh'),
		root: '/usr/lib/ergopti',
		wrapperBin: 'usr/bin/ergoptia',
		systemdUnit: true
	},
	{
		label: '.rpm',
		rel: repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh'),
		root: '/usr/lib/ergopti',
		wrapperBin: 'usr/bin/ergoptia',
		systemdUnit: true
	},
	{
		// Relocatable: AppRun resolves $HERE at run time, so the root is an
		// expression rather than an absolute path.
		label: 'AppImage',
		rel: repoPaths.expand('{tools.build}/linux/appimage/build-linux-appimage.sh'),
		root: '$HERE/usr/lib/ergopti',
		wrapperBin: 'usr/bin/ergoptia',
		systemdUnit: false
	},
	{
		// Flatpak owns /app inside its sandbox; a user unit cannot be installed
		// from inside one, so autostart is the portal's business, not ours.
		label: 'Flatpak',
		rel: repoPaths.expand('{tools.build}/linux/build-linux-flatpak.sh'),
		root: '/app/lib/ergopti',
		wrapperBin: '/app/bin/ergoptia',
		systemdUnit: false
	}
];

const errors = [];

for (const pkg of PACKAGERS) {
	const src = read(pkg.rel);
	const tag = `${pkg.rel} (${pkg.label})`;

	// 1. The driver tree installs into this packager's declared runtime root.
	if (!src.includes(pkg.root)) {
		errors.push(`${tag}: must install the driver into ${pkg.root}.`);
	}

	// 2. The wrapper's DRIVER_ROOT is that same runtime root...
	if (!src.includes(`DRIVER_ROOT="${pkg.root}"`)) {
		errors.push(`${tag}: wrapper must set DRIVER_ROOT="${pkg.root}".`);
	}
	// ...it execs the bundle entry from under that root (install dir == boot dir).
	// Either spelling counts: the absolute path, or $DRIVER_ROOT — which is the
	// only form available to a relocatable image that learns its root at run time.
	const entryLiteral = `${pkg.root}/ergopti_hotstrings.lua`;
	const entryViaVar = '$DRIVER_ROOT/ergopti_hotstrings.lua';
	const graphicalLauncher =
		src.includes('exec bash "$DRIVER_ROOT/install/launch.sh" "$@"') &&
		read(repoPaths.expand('{ergoptia.linux}/install/launch.sh')).includes(
			'exec luajit "$DRIVER_ROOT/ergopti_hotstrings.lua" "$@"'
		);
	if (!src.includes(entryLiteral) && !src.includes(entryViaVar) && !graphicalLauncher) {
		errors.push(
			`${tag}: wrapper must exec ${entryLiteral} (or the same path via $DRIVER_ROOT) — install dir must be boot dir.`
		);
	}
	// ...and it roots the shared Lua tree on LUA_PATH relative to that root.
	// This one IS universal: it is written relative to DRIVER_ROOT, so every
	// format spells it identically no matter where its prefix lands.
	// A wrapper that sources the private runtime environment delegates it to
	// that one owner, which must then spell it the same way.
	const viaRuntimeEnvironment =
		src.includes('source "$DRIVER_ROOT/network-runtime-env.sh"') &&
		read(repoPaths.expand('{tools.build}/linux/templates/linux-portable-runtime-env.sh')).includes(
			`SHARED_LUA="${SHARED_LUA_EXPR}"`
		);
	if (!src.includes(`SHARED_LUA="${SHARED_LUA_EXPR}"`) && !viaRuntimeEnvironment) {
		errors.push(
			`${tag}: wrapper must set SHARED_LUA="${SHARED_LUA_EXPR}" for LUA_PATH resolution.`
		);
	}

	// 3. The launcher lands at this format's canonical path, and — for formats
	//    that install one — the systemd unit boots through that launcher.
	if (!src.includes(pkg.wrapperBin)) {
		errors.push(`${tag}: must generate the launcher at ${pkg.wrapperBin}.`);
	}
	if (pkg.systemdUnit) {
		if (!src.includes(SERVICE_UNIT)) {
			errors.push(`${tag}: must install the systemd user unit at /${SERVICE_UNIT}.`);
		}
		if (!src.includes(SERVICE_EXEC)) {
			errors.push(`${tag}: systemd unit must boot via ${SERVICE_EXEC}.`);
		}
	} else if (src.includes(SERVICE_UNIT)) {
		// Declared unit-less but shipping one anyway: the declaration is stale,
		// and section 5's --tray enumeration would not be covering it.
		errors.push(
			`${tag}: declared as shipping no systemd unit, but installs ${SERVICE_UNIT} — update PACKAGERS and UNIT_SOURCES.`
		);
	}

	// 4. No legacy pre-reorg prefix may reappear.
	for (const legacy of LEGACY_PREFIXES) {
		if (src.includes(legacy)) {
			errors.push(`${tag}: still references the legacy '${legacy}' prefix — must be ${pkg.root}.`);
		}
	}
}

// ─── 4b. Every runtime directory of the driver reaches the package ──────────
//
// ROOT CAUSE ENCODED: the .deb and .rpm staged the driver with a hand-written
// list — `*.lua modules adapters infra ui vendor` — and each line ended in
// `2>/dev/null || true`. So `_generated/` and `platform/` were never copied and
// nothing said a word: `vendor/` had already stopped existing in the bundle,
// and the missing manifest killed the daemon on its first line
// ("cannot load generated manifest"), which is where CI finally caught it after
// the packages had been structurally "validated" for months.
//
// The list is derived from the source tree, so a directory added tomorrow is
// covered the day it appears rather than the day someone remembers it.
const DRIVER_SRC = repoPaths.abs('ergoptia.linux');
// Not runtime: tests are dead weight in a system package, __pycache__ is a
// build artefact, bin/ is superseded by the generated /usr/bin wrapper, and
// vendor/ is excluded from the bundle before a packager ever sees it.
const NON_RUNTIME_DIRS = new Set(['tests', '__pycache__', 'bin', 'vendor']);

const runtimeDirs = fs
	.readdirSync(DRIVER_SRC, { withFileTypes: true })
	.filter((d) => d.isDirectory() && !NON_RUNTIME_DIRS.has(d.name))
	.map((d) => d.name);

if (runtimeDirs.length === 0) {
	errors.push(
		'the driver source tree yielded no runtime directory — this scan is broken, not the tree.'
	);
}

for (const pkg of PACKAGERS) {
	const src = read(pkg.rel);
	// Copying the tree wholesale is the shape that cannot rot; naming
	// directories one by one is allowed only if the naming is complete.
	const copiesWholeTree = /linux\/\.["']?\s/.test(src) || src.includes('linux/."');
	if (copiesWholeTree) continue;

	for (const dir of runtimeDirs) {
		// The DIRECTORY as a copy source, not a path INTO it. Both packagers
		// copy `linux/_generated/config_template.toml` — one file — so a plain
		// substring test reported _generated as covered while the other three
		// files in it were being dropped. That is the very bug this catches.
		const copiesDir = new RegExp(`linux/${dir}(?=["'\\s])`).test(src);
		if (!copiesDir) {
			errors.push(
				`${pkg.rel} (${pkg.label}): stages the driver by name but never copies '${dir}/' — ` +
					`either copy the tree wholesale, or add it. The daemon reads every runtime directory.`
			);
		}
	}
}

// ─── 4c. The bundle and every derived format retain the shared WebView tree ─
//
// Every production opener is checked against a source page by the Linux Lua
// suite. This gate owns the next edge: every byte under that source UI tree must
// reach the release bundle, and every packager must consume either its ui/
// subtree or the complete _shared/ tree. A four-file helper allow-list once made
// fifteen windows disappear while all package builders still exited zero.
const BUNDLE_BUILDER = repoPaths.expand('{tools.build}/linux/build-linux-driver.sh');
const bundleBuilderSrc = read(BUNDLE_BUILDER);

if (/--exclude\s+['"]ui\/\*['"]/.test(bundleBuilderSrc)) {
	errors.push(
		`${BUNDLE_BUILDER}: excludes every shared WebView application from the release bundle.`
	);
}
for (const invariant of [
	'copy_tree "${SHARED_SRC}/" "${BUILD_DIR}/_shared/" --exclude-groups "${BUNDLE_MANIFEST}" --target _shared',
	'node "${SCRIPT_DIR}/../mounts/copy-tracked-tree.cjs" "${REPO_ROOT}" "$src" "$dst" "$@"',
	'git -C "${REPO_ROOT}" ls-files -z -- "${SHARED_RELATIVE}/ui"',
	'cmp -s "${SHARED_SRC}/ui/${relative}" "${BUILD_DIR}/_shared/ui/${relative}"'
]) {
	if (!bundleBuilderSrc.includes(invariant)) {
		errors.push(
			`${BUNDLE_BUILDER}: must derive and byte-check the complete shared UI closure; ` +
				`missing invariant ${JSON.stringify(invariant)}.`
		);
	}
}
if (/cp\s+-r\s+"\$src"/.test(bundleBuilderSrc) || /rsync\s+.*"\$src"/.test(bundleBuilderSrc)) {
	errors.push(
		`${BUNDLE_BUILDER}: must inventory tracked files instead of recursively copying ignored ` +
			'WebView caches that can contain personal metrics.'
	);
}

const packageUiCopies = new Map([
	[repoPaths.expand('{tools.build}/linux/build-linux-deb.sh'), '$BUILD_DIR/_shared/.'],
	[repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh'), '$BUILD_DIR/_shared/.'],
	[
		repoPaths.expand('{tools.build}/linux/appimage/build-linux-appimage.sh'),
		'$BUILD_DIR/_shared/.'
	],
	[repoPaths.expand('{tools.build}/linux/build-linux-flatpak.sh'), '$BUILD_DIR/_shared/.'],
	[repoPaths.expand('{tools.build}/linux/PKGBUILD'), '$bundle/_shared/.']
]);
for (const [rel, copySource] of packageUiCopies) {
	if (!read(rel).includes(copySource)) {
		errors.push(
			`${rel}: must copy ${copySource}; otherwise a complete release bundle is ` +
				'truncated again while staging this package format.'
		);
	}
}

// tap_hold/ is a shared runtime root beside lua/, data/, modules/ and ui/. The
// system packagers previously maintained a four-entry allow-list, so their
// tap-hold defaults went missing while other formats retained them — and the
// in-daemon tap-hold engine reads tap_hold/defaults.toml at startup. Require the complete assembled closure in both system formats.
for (const rel of [
	repoPaths.expand('{tools.build}/linux/build-linux-deb.sh'),
	repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh')
]) {
	const src = read(rel);
	if (!src.includes('cp -r "$BUILD_DIR/_shared/."')) {
		errors.push(
			`${rel}: must copy the complete assembled _shared tree, including tap_hold/defaults.toml.`
		);
	}
}

const NIX_FLAKE = repoPaths.expand('{tools.build}/nix/flake.nix');
if (
	!read(NIX_FLAKE).includes(repoPaths.expand('cp -r {ergoptia.shared}/. $out/lib/ergopti/_shared/'))
) {
	errors.push(
		`${NIX_FLAKE}: the direct-source Nix path must copy the complete shared tree, including ui/.`
	);
}
// The daemon finds the layout registry only below its driver root, and the
// Ergopti extension inside it supplies SFB reduction, rolls and the magic key's
// repeat corrections: a Nix build without it drops those hotstrings.
if (
	!read(NIX_FLAKE).includes(
		repoPaths.expand(
			`cp -r {layouts.registry}/. $out/lib/ergopti/${repoPaths.expand('{layouts.registry}')}/`
		)
	)
) {
	errors.push(
		`${NIX_FLAKE}: the direct-source Nix path must ship the layout registry below the driver root.`
	);
}

// ─── 5. Every packaged unit must launch the daemon with a user-facing surface ──
//
// ROOT CAUSE ENCODED: opts.tray defaults to false and the whole tray/menu block
// is gated on `if opts.tray and tray_menu`, so a unit that omits --tray yields a
// driver with no icon and no menu. All five ExecStart lines that launch the
// daemon omitted it, which means the supported install path had no user-facing
// surface at all. Enumerated as a class over every packaging file, so a new unit
// definition is covered the moment it is added.

// Files that may declare a systemd unit for this project.
const UNIT_SOURCES = [
	`${repoPaths.expand('{ergoptia.linux}')}/${COMMAND}.service`,
	repoPaths.expand('{ergoptia.linux}/install.sh'),
	repoPaths.expand('{tools.build}/linux/build-linux-deb.sh'),
	repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh'),
	repoPaths.expand('{tools.build}/linux/PKGBUILD')
];

// An ExecStart launches the ergopti daemon when it points at the daemon launcher
// or the wrapper.
const DAEMON_EXEC_RE = new RegExp(
	String.raw`^ExecStart=(?<cmd>\S*(?:ergopti-hotstrings|/${COMMAND}?))(?<args>.*)$`,
	'gm'
);

let daemonExecStartsFound = 0;

for (const rel of UNIT_SOURCES) {
	const full = path.join(ROOT, rel);
	if (!fs.existsSync(full)) {
		errors.push(
			`${rel}: expected packaging file is missing — update UNIT_SOURCES or restore the file.`
		);
		continue;
	}
	const src = fs.readFileSync(full, 'utf8');

	for (const m of src.matchAll(DAEMON_EXEC_RE)) {
		daemonExecStartsFound++;
		if (!/\s--tray(\s|$)/.test(m.groups.args)) {
			errors.push(
				`${rel}: "${m[0].trim()}" launches the daemon without --tray, so the ` +
					`installed service has no tray icon and no menu.`
			);
		}
	}
}

if (daemonExecStartsFound === 0) {
	errors.push(
		'no daemon ExecStart line matched in any packaging file — the selector is stale, ' +
			'not the tree. A scan that silently finds nothing is the failure mode this check exists to avoid.'
	);
}

// Desktop launchers are a second user-facing entrypoint. Unlike the AppImage,
// whose AppRun injects --tray for an argument-free launch, these wrappers pass
// their arguments through verbatim and therefore need the flag in the entry.
// Every package writes its entry through {tools.lib}/product/app-metadata.cjs: the shell
// packagers pass the command as --exec, the Arch renderer as exec.
const EXPLICIT_TRAY_DESKTOP_SOURCES = [
	// The standalone installer emits through desktop_entry.sh; its real output
	// is asserted by test-linux-install-sandbox.cjs, including quoted prefixes.
	repoPaths.expand('{tools.build}/linux/build-linux-deb.sh'),
	repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh'),
	repoPaths.expand('{tools.build}/linux/build-linux-flatpak.sh'),
	repoPaths.expand('{tools.build}/linux/render-arch-pkgbuild.cjs')
];
let desktopEntriesFound = 0;
for (const rel of EXPLICIT_TRAY_DESKTOP_SOURCES) {
	const src = read(rel);
	for (const match of src.matchAll(
		new RegExp(`(?:^Exec=|desktop-entry --exec |exec: ')(?<command>"?${COMMAND}[^"'\\n]*)`, 'gm')
	)) {
		desktopEntriesFound++;
		if (!/\s--tray(?:\s|$)/.test(match.groups.command)) {
			errors.push(
				`${rel}: "${match[0]}" launches the daemon without --tray, so clicking ` +
					'the desktop entry starts an invisible background process.'
			);
		}
	}
}
if (desktopEntriesFound !== EXPLICIT_TRAY_DESKTOP_SOURCES.length) {
	errors.push(
		`expected ${EXPLICIT_TRAY_DESKTOP_SOURCES.length} explicit-tray desktop entries, ` +
			`found ${desktopEntriesFound}; the desktop-entry inventory is stale.`
	);
}

// ─── 6. The installer links no user file back at the install tree ──────────
//
// ROOT CAUSE ENCODED: install.sh used to symlink ~/.config/kanata/ergopti.kbd at
// the tracked template, and the daemon opened that exact path for writing on
// every start. The first restart therefore followed the link and rewrote the
// template inside the install tree. kanata is gone (the tap-holds run in the
// daemon since 2026-09-24), but the class remains: the daemon writes its user
// files (tap_hold.toml, config.toml, …) in place, so any of them linked into the
// install tree would make the daemon overwrite its own shipped source. The
// installer seeds copies and never links.

const INSTALL_SH = repoPaths.expand('{ergoptia.linux}/install.sh');
const installSrc = read(INSTALL_SH);

for (const line of installSrc.split('\n')) {
	if (/^\s*ln\s+-[A-Za-z]*s/.test(line) && /\.config|CONFIG/.test(line)) {
		errors.push(
			`${INSTALL_SH}: "${line.trim()}" links a user config file into the install tree; the ` +
				'daemon writes that path, so the link makes it overwrite its own source.'
		);
	}
}

// ─── 6.1. The standalone installer elects exactly one startup owner ─────────
//
// A systemd unit does not take precedence over an XDG autostart entry: desktop
// sessions start both. The installer used to write the latter unconditionally,
// so a normal systemd install launched two daemons racing for one evdev grab.

const startupOwner = 'STARTUP_OWNER="systemd"';
const autostartWrite = 'mv -f -- "$AUTOSTART_TMP" "$AUTOSTART_FILE"';
const autostartRetire = 'rm -f -- "${AUTOSTART_FILE}"';
if (installSrc.split(startupOwner).length - 1 !== 2) {
	errors.push(
		`${INSTALL_SH}: reachable systemd and an already-enabled no-bus unit must elect ` +
			'systemd as the sole startup owner.'
	);
}
if (installSrc.split(autostartRetire).length - 1 !== 2) {
	errors.push(
		`${INSTALL_SH}: every systemd path must retire the exact XDG autostart file before return.`
	);
}
if (installSrc.split(autostartWrite).length - 1 !== 1) {
	errors.push(
		`${INSTALL_SH}: the XDG entry must have one writer, guarded by the elected fallback owner.`
	);
}
const xdgGuard = 'if [ "${STARTUP_OWNER}" = "xdg" ]; then';
const xdgStart = installSrc.indexOf(xdgGuard);
const xdgEnd = installSrc.indexOf('\n\tfi\nfi', xdgStart);
const xdgBranch = xdgStart < 0 || xdgEnd < 0 ? '' : installSrc.slice(xdgStart, xdgEnd);
if (
	!xdgBranch.includes('write_autostart_entry > "$AUTOSTART_TMP"') ||
	!xdgBranch.includes(autostartWrite) ||
	xdgBranch.indexOf('write_autostart_entry > "$AUTOSTART_TMP"') > xdgBranch.indexOf(autostartWrite)
) {
	errors.push(`${INSTALL_SH}: the XDG writer must be inside the explicit xdg-owner branch.`);
}

// ─── 7. There is ONE unit, and every copy of it agrees ──────────────────────
//
// ROOT CAUSE ENCODED: six unit definitions lived in five files and disagreed on
// three things at once — the unit's NAME (ergopti.service vs
// the canonical one), its ExecStart (/usr/bin vs ~/.local/bin) and its
// WantedBy (default.target vs graphical-session.target). A user who installed
// the .deb and then ran install.sh ended up with TWO enabled units, both
// grabbing the keyboard, and neither knew about the other.
//
// The three properties below are the ones that decide whether "log out of X11,
// log back in under Wayland, touch nothing" works:
//   - one name, so two installers cannot both enable a daemon;
//   - PartOf=graphical-session.target, so the daemon stops with the session it
//     probed rather than outliving it;
//   - no Environment=DISPLAY, because a pinned :0 is wrong on a second seat and
//     under Wayland, and silently right often enough that only the users who
//     switch ever see the bug.

const CANONICAL_UNIT_NAME = `${COMMAND}.service`;
// The unit's name up to 1.2.x: a package links it to the unit, the installer
// ends it. A line that writes or enables it would make a second daemon.
const FORMER_UNIT_NAME = 'ergopti-hotstrings.service';
const MAKES_A_UNIT = /\benable\b|\brestart\b|\bstart\b|\bmv\b|\binstall -|>\s*"/;

let unitBlocksSeen = 0;

for (const rel of UNIT_SOURCES) {
	const full = path.join(ROOT, rel);
	if (!fs.existsSync(full)) continue;
	const src = fs.readFileSync(full, 'utf8');

	// Any other .service filename is a second unit by definition.
	for (const m of src.matchAll(/([A-Za-z0-9_.-]+)\.service\b/g)) {
		const name = m[1] + '.service';
		const lineStart = src.lastIndexOf('\n', m.index) + 1;
		const line = src.slice(lineStart, src.indexOf('\n', m.index));
		if (name === FORMER_UNIT_NAME && !MAKES_A_UNIT.test(line)) continue;
		if (name !== CANONICAL_UNIT_NAME) {
			errors.push(
				`${rel}: names "${name}" — there is one unit, ${CANONICAL_UNIT_NAME}. ` +
					`A second name means two installers can each enable a daemon, and both grab the keyboard.`
			);
		}
	}

	// Every [Install] section must want the graphical session.
	for (const m of src.matchAll(/^WantedBy=(.+)$/gm)) {
		unitBlocksSeen++;
		if (m[1].trim() !== 'graphical-session.target') {
			errors.push(
				`${rel}: "WantedBy=${m[1].trim()}" — the daemon needs a session to read input from ` +
					`and a tray to draw into; default.target starts it on a TTY login too.`
			);
		}
	}

	// A DISPLAY pinned in a unit overrides the runtime probe.
	for (const line of src.split('\n')) {
		if (/^Environment=DISPLAY/.test(line.trim())) {
			errors.push(
				`${rel}: "${line.trim()}" — the daemon probes the display server at runtime ` +
					`(core/ui/engine/display_server.lua). A pinned value is wrong on a second seat, wrong ` +
					`under Wayland, and breaks the X11-to-Wayland switch this unit exists to survive.`
			);
		}
	}
}

if (unitBlocksSeen === 0) {
	errors.push(
		'no [Install] section found in any packaging file — the selector is stale, not the tree. ' +
			'A scan that silently finds nothing is the failure mode this check exists to avoid.'
	);
}

// Every ergopti unit must stop with its session.
for (const rel of UNIT_SOURCES) {
	const full = path.join(ROOT, rel);
	if (!fs.existsSync(full)) continue;
	const src = fs.readFileSync(full, 'utf8');
	// Anchored to a line start: install.sh does not declare a unit, it rewrites
	// the ExecStart of the canonical unit file (itself scanned
	// here) with sed. Counting that sed expression as a unit let the kanata
	// unit's own PartOf line satisfy the check in its place.
	const daemonUnits = (
		src.match(new RegExp(String.raw`^ExecStart=\S*(?:ergopti-hotstrings|/${COMMAND}?)\b`, 'gm')) ||
		[]
	).length;
	const partOf = (src.match(/^PartOf=graphical-session\.target$/gm) || []).length;
	if (daemonUnits > 0 && partOf < daemonUnits) {
		errors.push(
			`${rel}: ${daemonUnits} daemon unit(s) but ${partOf} PartOf=graphical-session.target — ` +
				`without it the daemon outlives the session it probed at startup.`
		);
	}
}

// ─── 8. The PKGBUILD ships a driver, not an empty package ───────────────────
//
// ROOT CAUSE ENCODED: the PKGBUILD's five copy lines read build/linux/*.lua,
// build/linux/updater/engine, /adapters, /ui and /vendor — while the builder puts the
// driver under build/linux/LINUX/. Every one of those lines ended
// `2>/dev/null || true`, so makepkg SUCCEEDED and produced a package containing
// the shared Lua tree, a wrapper with no LUA_PATH, a .desktop file and a systemd
// unit, and no driver at all. Nothing caught it: the PACKAGERS list above covers
// only the two .sh packagers, and test-packaging-paths-exist.cjs filters
// {tools.build} to `.sh`, which a file named PKGBUILD is not.
//
// The two halves are independent and both fatal: a package with no driver, and
// a wrapper that cannot resolve `require("core.logger.engine.shim")` because LUA_PATH was
// never set.

const PKGBUILD = repoPaths.expand('{tools.build}/linux/PKGBUILD');
const pkgbuildSrc = read(PKGBUILD);

// Silent-failure suffixes on a copy that stages the package payload.
for (const line of pkgbuildSrc.split('\n')) {
	const isCopy = /^\s*(cp|install)\s/.test(line);
	if (isCopy && /2>\/dev\/null\s*\|\|\s*true/.test(line)) {
		errors.push(
			`${PKGBUILD}: "${line.trim()}" — a staging copy that swallows its own failure ` +
				`makes makepkg succeed with an empty package. Let it fail.`
		);
	}
}

// The recipe repacks the release tarball makepkg extracts into $srcdir; a
// test names the directory holding that tree instead.
if (!pkgbuildSrc.includes('local bundle="${ERGOPTI_ARCH_BUNDLE_DIR:-$srcdir}"')) {
	errors.push(
		`${PKGBUILD}: the bundle directory must default to $srcdir, where makepkg extracts ` +
			`the release tarball, and honor ERGOPTI_ARCH_BUNDLE_DIR.`
	);
}

// The driver tree, from where the builder actually puts it.
if (!/cp -r \"\$bundle\/linux\/\.\"\s/.test(pkgbuildSrc)) {
	errors.push(
		`${PKGBUILD}: must copy the driver from build/linux/linux/ — the builder nests it ` +
			`one level deeper than build/linux/, and copying the wrong path ships no driver.`
	);
}

// The shared tree, whole. _shared alone is not enough: the keycode tables,
// the hotstring packs, the locales and the resolver defaults live in
// _shared/data and _shared/modules, and the resolver fails fast without them.
if (!/cp -r \"\$bundle\/_shared\/\.\"\s/.test(pkgbuildSrc)) {
	errors.push(
		`${PKGBUILD}: must copy the whole _shared tree — _shared alone omits the ` +
			`keycode tables, the hotstring packs, the locales and defaults.toml, and the ` +
			`daemon fails fast on the last of those.`
	);
}

// The wrapper needs LUA_PATH or the daemon dies on its first require: the
// recipe either exports it or sources the private runtime environment that
// owns it (the same template as the AppImage, the .deb and the .rpm).
const pkgbuildViaRuntime =
	pkgbuildSrc.includes(
		'source "$DRIVER_ROOT/network-runtime-env.sh" "$DRIVER_ROOT/runtime" "$DRIVER_ROOT"'
	) &&
	read(repoPaths.expand('{tools.build}/linux/templates/linux-portable-runtime-env.sh')).includes(
		'export LUA_PATH='
	);
if (!/export LUA_PATH=/.test(pkgbuildSrc) && !pkgbuildViaRuntime) {
	errors.push(
		`${PKGBUILD}: the wrapper must export LUA_PATH — without it the daemon cannot ` +
			`resolve a single require and exits before it logs anything useful.`
	);
}

// ─── 9. The release publishes something installable ────────────────────────
//
// ROOT CAUSE ENCODED: the Linux release uploaded install.sh, the wrapper, and
// ONE Lua file — ergopti_hotstrings.lua. Not the driver tree, not _shared. A
// user who downloaded the release got an installer, no driver, and no way to
// discover that until it failed. The asset list looked plausible because every
// path in it existed.
//
// The archive must carry the driver AND the shared tree, and must preserve
// their relative layout: the daemon resolves _shared as a SIBLING of the driver
// root, so an archive that flattens them installs a tree the daemon cannot
// navigate.

// The one job that packs, checks and uploads the tarball. The loader throws when
// it is missing, so none of these checks can pass against an empty slice.
const packageLinux = pipeline.locate('package-linux');
const WORKFLOW = `${packageLinux.file} (job package-linux)`;
// The archive step runs the tracked bundle builder: judge what it runs, with
// its own names for the asset ($ASSET) and the packed tree ($STAGE).
const ARCHIVE_BUILDER = repoPaths.expand('{tools.build}/linux/build-linux-bundle-archive.sh');
const viaBuilder = packageLinux.body.includes(`bash ${ARCHIVE_BUILDER} "$LINUX_BUNDLE_ASSET"`);
const workflowSrc = viaBuilder ? read(ARCHIVE_BUILDER) : packageLinux.body;
const ASSET = viaBuilder ? '\\$ASSET' : '\\$LINUX_BUNDLE_ASSET';
const TREE = viaBuilder ? '"\\$STAGE"' : 'build\\/linux';

// Tolerant of a shell line continuation: the archive command may be written on
// one line or split across two, and the members are what matter either way.
const tarLine = workflowSrc.match(new RegExp(`tar --sort=name -c -C ${TREE} ([^\\n|]*)`));
if (!tarLine) {
	errors.push(
		`${WORKFLOW}: the Linux release must archive the driver bundle. Publishing ` +
			`individual files shipped an installer with no driver behind it.`
	);
} else {
	const members = tarLine[1].trim().split(/\s+/);
	for (const required of ['linux', '_shared', 'bin', 'install.sh']) {
		if (!members.includes(required)) {
			errors.push(
				`${WORKFLOW}: the release archive omits "${required}" — ` +
					`without it the downloaded release cannot install or cannot start.`
			);
		}
	}
}

if (!new RegExp(`sha256sum (?:-- )?"${ASSET}" > "${ASSET}\\.sha256"`).test(workflowSrc)) {
	errors.push(
		`${WORKFLOW}: the canonical Linux bundle must publish a filename-bound SHA-256 record.`
	);
}
if (!new RegExp(`sha256sum --check (?:-- )?"${ASSET}\\.sha256"`).test(workflowSrc)) {
	errors.push(`${WORKFLOW}: CI must verify the generated Linux bundle checksum before upload.`);
}
// The checksum must describe the staged basename, pass verification before
// either artifact is published, and the CI builder must run before upload.
if (viaBuilder) {
	const checksumStage =
		'(cd "$STAGE" && sha256sum -- "$ASSET" > "$ASSET.sha256" && sha256sum --check -- "$ASSET.sha256")';
	const publishArchive = 'mv -T -- "$STAGE/$ASSET" "$BUILD_DIR/$ASSET"';
	const publishChecksum = 'mv -T -- "$STAGE/$ASSET.sha256" "$BUILD_DIR/$ASSET.sha256"';
	const checksumIndex = workflowSrc.indexOf(checksumStage);
	const archiveIndex = workflowSrc.indexOf(publishArchive);
	const checksumPublishIndex = workflowSrc.indexOf(publishChecksum);
	const builderIndex = packageLinux.body.indexOf(`bash ${ARCHIVE_BUILDER} "$LINUX_BUNDLE_ASSET"`);
	const uploadIndex = packageLinux.body.indexOf('name: assets-linux');
	if (
		checksumIndex < 0 ||
		archiveIndex <= checksumIndex ||
		checksumPublishIndex <= archiveIndex ||
		builderIndex < 0 ||
		uploadIndex <= builderIndex ||
		!packageLinux.body.includes('build/linux/${{ env.LINUX_BUNDLE_ASSET }}.sha256')
	) {
		errors.push(
			`${WORKFLOW}: verify the staged checksum before publishing and uploading both artifacts.`
		);
	}
}
// The release tarball carries the private runtime install.sh installs with the
// driver (owned runtimes, PIN): the source install runs no host LuaJIT or curl.
if (
	!viaBuilder ||
	!workflowSrc.includes(
		'stage-linux-private-runtime.sh" "$BUILD_DIR/AppDir" "$STAGE/linux/runtime"'
	)
) {
	errors.push(
		`${WORKFLOW}: the release archive must be packed by ${ARCHIVE_BUILDER} with the private runtime in linux/runtime.`
	);
}
if (!/build\/linux\/\$\{\{ env\.LINUX_BUNDLE_ASSET \}\}\.sha256/.test(packageLinux.body)) {
	errors.push(`${WORKFLOW}: the Linux checksum must be included in the release artifact upload.`);
}

// The download page must expose the one self-contained entrypoint. The
// individual Python helpers import sibling modules and are not standalone
// downloads; advertising them separately produces an installer that fails at
// import time.
const LAYOUT_COMMANDS = repoPaths.rel('site.lib', 'server/downloads.server.js');
const layoutCommandsSrc = read(LAYOUT_COMMANDS);

if (
	!layoutCommandsSrc.includes('UNINSTALL_COMMAND = `${INSTALL_COMMAND} -s -- --uninstall --yes`;')
) {
	errors.push(
		`${LAYOUT_COMMANDS}: the uninstall command must reuse the self-contained install.sh ` +
			`entrypoint and let it infer the installed method from owned artifacts.`
	);
}
if (!layoutCommandsSrc.includes('| env BRANCH="${BRANCH}" bash`')) {
	errors.push(
		`${LAYOUT_COMMANDS}: the copy-paste command must pass BRANCH through env so it works ` +
			`in fish as well as POSIX shells.`
	);
}
const DOWNLOAD_ROUTES = repoPaths.rel('site.routes', '(site)/[[lang=language]]/download');
const layoutPages = [
	LAYOUT_COMMANDS,
	...['', '[system]/'].map((folder) => `${DOWNLOAD_ROUTES}/${folder}+page.server.js`)
];
for (const page of layoutPages)
	for (const helper of ['detect.sh', 'installer_clean', 'installer_legacy', '--user'])
		if (read(page).includes(helper))
			errors.push(
				`${page}: must not advertise « ${helper} »; only install.sh is a supported standalone entrypoint.`
			);
const systemPageSrc = read(layoutPages[2]);
if (!systemPageSrc.includes('uninstall: UNINSTALL_COMMAND')) {
	errors.push(`${layoutPages[2]}: the Linux page must show the uninstall command.`);
}

// ─── 10. The .rpm asset is named after the architecture it is built for ─────
//
// ROOT CAUSE ENCODED: 1731adf7e9 built the .rpm for x86_64 because it carries a
// native x86_64 library, yet the release asset kept the name
// ErgoptiPlus-linux-noarch.rpm, telling an aarch64 user it would install. The
// asset name is derived here from the packager's ARCH, which the spec's
// BuildArch also uses, so the name and the package cannot disagree again.

const RPM_BUILDER = repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh');
const rpmBuilderSrc = read(RPM_BUILDER);
const rpmArchMatch = rpmBuilderSrc.match(/^ARCH="([^"]+)"$/m);
if (!rpmArchMatch) {
	errors.push(`${RPM_BUILDER}: must declare the package architecture as ARCH="...".`);
} else {
	const rpmArch = rpmArchMatch[1];
	if (rpmArch !== 'x86_64') {
		errors.push(
			`${RPM_BUILDER}: ARCH is "${rpmArch}", but the bundle carries the x86_64 native ` +
				'archive backend, so the .rpm must be built for x86_64.'
		);
	}
	if (!/^BuildArch:\s+\$ARCH$/m.test(rpmBuilderSrc)) {
		errors.push(`${RPM_BUILDER}: the spec's BuildArch must be $ARCH, the asset's architecture.`);
	}
	const RPM_ASSET = `Ergoptia-linux-${rpmArch}.rpm`;
	// The Linux build and the release publication moved into shared actions
	// (c05264e217): they stage, log, upload, check and list the asset now.
	for (const [rel, minimum] of [
		[ACTION('build-linux'), 4],
		[ACTION('publish-release'), 3]
	]) {
		const text = read(rel);
		const count = text.split(RPM_ASSET).length - 1;
		if (count < minimum) {
			errors.push(
				`${rel}: names ${RPM_ASSET} ${count} time(s), expected at least ${minimum} ` +
					'(staging, metadata log and upload; release check, table and notes).'
			);
		}
		for (const asset of text.match(/(?:Ergoptia|ErgoptiPlus)-[A-Za-z0-9_.-]+/g) ?? []) {
			if (/noarch/i.test(asset)) {
				errors.push(`${rel}: Linux asset "${asset}" claims noarch; the packages are x86_64.`);
			}
		}
	}
}

// Every installed driver file a build or a CI step names exists in the source
// tree. The payload checks of the Flatpak and the .deb named infra/paths.lua
// for days after a structure step moved it to core/fs/engine/: the build lane
// was the first to notice, after the whole Flatpak compile (CI 44454150119).
// <prefix>/lib/ergopti/ is the driver root; its _shared/ is the shared tree,
// and the user install nests the driver under linux/ beside it.
const INSTALLED_FILE = /lib\/ergopti\/([A-Za-z0-9_./-]+\.(?:lua|json))/g;
const PATH_NAMERS = [
	repoPaths.expand('{github.workflows}/ci-linux.yml'),
	repoPaths.expand('{github.workflows}/ci-release.yml'),
	ACTION('build-linux'),
	ACTION('publish-release'),
	repoPaths.expand('{tools.build}/linux/build-linux-flatpak.sh'),
	repoPaths.expand('{tools.build}/linux/build-linux-deb.sh'),
	repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh'),
	repoPaths.expand('{tools.build}/linux/PKGBUILD'),
	repoPaths.expand('{tools.build}/nix/flake.nix')
];
let installedFilesChecked = 0;
for (const rel of PATH_NAMERS) {
	for (const [, installed] of read(rel).matchAll(INSTALLED_FILE)) {
		const source = installed.startsWith('_shared/')
			? repoPaths.rel('ergoptia.shared', installed.slice('_shared/'.length))
			: `${repoPaths.expand('{ergoptia.linux}')}/${installed.replace(/^linux\//, '')}`;
		installedFilesChecked += 1;
		if (!fs.existsSync(path.join(ROOT, source))) {
			errors.push(
				`${rel}: names the installed lib/ergopti/${installed}, but ${source} does not exist ` +
					'(a structure step moved it without updating this check).'
			);
		}
	}
}
if (installedFilesChecked === 0) {
	errors.push('no installed driver file found in the package and CI checks (pattern drift).');
}

// window_info.getAll() lists X11 windows through wmctrl: every system package that
// can install it names it, and the Flatpak states that it is a host program.
for (const [rel, pattern] of [
	[repoPaths.expand('{tools.build}/linux/build-linux-deb.sh'), /^Recommends:.*\bwmctrl\b/m],
	[repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh'), /^Recommends:\s+wmctrl\s*$/m],
	[repoPaths.expand('{tools.build}/linux/PKGBUILD'), /'wmctrl: /],
	[
		repoPaths.expand('{tools.build}/linux/build-linux-flatpak.sh'),
		/^#\s+wmctrl, yad\) are host programs/m
	]
]) {
	if (!pattern.test(read(rel))) {
		errors.push(`${rel}: does not declare wmctrl, which the X11 window list needs.`);
	}
}

if (errors.length > 0) {
	console.error(
		'\x1b[31m[ERROR] Linux package layout diverges from the canonical runtime layout:\x1b[0m'
	);
	for (const e of errors) console.error('  - ' + e);
	process.exit(1);
}
console.log(
	`\x1b[32m[OK] All ${PACKAGERS.length} Linux packager(s) (` +
		PACKAGERS.map((p) => p.label).join(', ') +
		') boot the daemon from the same root they install it into, ' +
		`and all ${daemonExecStartsFound} daemon ExecStart line(s) pass --tray.\x1b[0m`
);
