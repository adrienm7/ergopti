// tools/test/test-launcher-single-instance.cjs

/**
 * ==============================================================================
 * MODULE: Launcher Single-Instance Guard
 * DESCRIPTION:
 * Regression guard for F-MED-29 — the generated Info.plist carried no
 * LSMultipleInstancesProhibited key, so two ErgoptiPlus launches could spawn
 * two competing embedded Hammerspoon children with no cross-process lock of
 * any kind (fighting eventtaps, duplicate Karabiner bridges, doubled hotstring
 * expansions).
 *
 * ROOT CAUSE ENCODED:
 * generate_info_plist() in {tools.build}/macos/build_macos_app.sh builds the launcher's
 * Info.plist from scratch via a heredoc (no static template — see the function's
 * own docstring for why). This guard fails if that heredoc stops declaring
 * <key>LSMultipleInstancesProhibited</key><true/>.
 * That key covers other user sessions only, so the guard also pins the
 * launcher's own flock, its embedded-only stale-runtime replacement and the Lua
 * admission's bundle identifiers (hs-second-instance-2026-10-22).
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath } = require('#paths');
const fs = require('fs');
const path = require('path');

const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');

const build = require('../lib/product/shell-identifiers.cjs').expandIdentifiers(
	read(repoPath('{tools.build}/macos/build_macos_app.sh'))
);
const constants = read(
	repoPath('{ergoptia.macos}/launcher/Sources/ErgoptiPlus/LauncherConstants.swift')
);
const LAUNCHER = repoPath('{ergoptia.macos}/launcher/Sources/ErgoptiPlus/main.swift');
const launcher = read(LAUNCHER);
// The Swift constant reads the generated Identifiers enum (PAR-83); resolve it
// through the one declaration, common/core/text/data/identifiers.json.
const { bundle_ids: bundleIds } = JSON.parse(
	read(repoPath('{ergoptia.shared}/core/text/data/identifiers.json'))
);
const swiftBundleId = (name) => {
	const value = constants.match(
		new RegExp(`^let ${name} = (?:"([^"]+)"|Identifiers\\.BundleIds\\.(\\w+))$`, 'm')
	);
	return value?.[1] ?? (value?.[2] ? bundleIds[value[2]] : undefined);
};

const errors = [];

// The key must be present and paired with <true/> — a present-but-false key
// would defeat the guard just as silently as an absent one.
const keyMatch = build.match(/<key>LSMultipleInstancesProhibited<\/key>\s*<(true|false)\/>/);

if (!keyMatch) {
	errors.push(
		'build_macos_app.sh: generate_info_plist() must declare ' +
			'<key>LSMultipleInstancesProhibited</key><true/> so two launches cannot ' +
			'spawn two competing embedded Hammerspoon children (F-MED-29).'
	);
} else if (keyMatch[1] !== 'true') {
	errors.push(
		'build_macos_app.sh: LSMultipleInstancesProhibited must be <true/>, found <' +
			keyMatch[1] +
			'/>.'
	);
}

const outerId = build.match(/^BUNDLE_ID="([^"]+)"$/m)?.[1];
const embeddedId = build.match(/^HAMMERSPOON_BUNDLE_ID="([^"]+)"$/m)?.[1];
const swiftEmbeddedId = swiftBundleId('kEmbeddedHammerspoonBundleId');
if (!outerId || !embeddedId || outerId === embeddedId) {
	errors.push(
		'the single-instance outer app and its embedded GUI runtime need distinct bundle IDs.'
	);
}
if (
	!/plutil -replace CFBundleIdentifier -string "\$HAMMERSPOON_BUNDLE_ID" "\$hs_plist"/.test(build)
) {
	errors.push('the embedded Hammerspoon Info.plist must use HAMMERSPOON_BUNDLE_ID.');
}
if (!embeddedId || swiftEmbeddedId !== embeddedId) {
	errors.push(
		'Swift CFPreferences and the build script must share the embedded runtime bundle ID.'
	);
}
// The seeder is the one preference-domain use since the top-level write went (MLC-001).
if ((launcher.match(/kEmbeddedHammerspoonBundleId as CFString/g) || []).length !== 1) {
	errors.push(
		'the one Hammerspoon preference-domain use (the seeder) must target the embedded runtime ID.'
	);
}
for (const inheritedKey of ['__CFBundleIdentifier', 'XPC_SERVICE_NAME']) {
	const escapedKey = inheritedKey.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	if (!new RegExp(`environment\\.removeValue\\(forKey: "${escapedKey}"\\)`).test(launcher)) {
		errors.push(
			`the embedded GUI child must not inherit the outer Launch Services identity ${inheritedKey}.`
		);
	}
}
if (!/NSWorkspace\.shared\.openApplication\(/.test(launcher)) {
	errors.push('the embedded Hammerspoon GUI must be launched through NSWorkspace.');
}
if (!/embeddedApplicationBundleURL\(binaryPath: binaryPath\)/.test(launcher)) {
	errors.push('Launch Services must receive the embedded .app, not its inner Mach-O.');
}
if (/proc\.executableURL\s*=/.test(launcher)) {
	errors.push('the embedded AppKit GUI must not be executed directly as a Process.');
}

// A second launcher started by `open -n`, a direct exec or an update relaunch
// is not stopped by LSMultipleInstancesProhibited (which only covers other
// user sessions); the sole-launcher lock must run before any child start.
const finishAt = launcher.indexOf('func applicationDidFinishLaunching(');
const lockAt = launcher.indexOf('acquireSoleLauncherOwnership(attempt: 0)', finishAt);
const soleAt = launcher.indexOf('private func finishLaunchingAsSoleLauncher()');
const seedAt = launcher.indexOf('seedHammerspoonConfig()', soleAt);
const startAt = launcher.indexOf('startManagedHammerspoon(at: hsBinary)', soleAt);
if (finishAt < 0 || lockAt < 0 || soleAt < lockAt || seedAt < soleAt || startAt < seedAt) {
	errors.push(
		'main.swift: applicationDidFinishLaunching must take the sole-launcher lock before it seeds ' +
			'MJConfigFile or starts embedded Hammerspoon (hs-second-instance-2026-10-22).'
	);
}
// Every MJConfigFile write is the seeder's, and only the sole launcher calls it:
// a top-level write before the lock let a second launcher repoint the running
// copy's runtime at its own bundle (MLC-001).
{
	const writes = [...launcher.matchAll(/CFPreferencesSetValue\(\s*kHammerspoonConfigKey/g)].map(
		(m) => m.index
	);
	const seederAt = launcher.indexOf('func seedEmbeddedHammerspoonConfig(initLuaPath: String) {');
	const seederEnd = seederAt < 0 ? -1 : launcher.indexOf('\n}\n', seederAt);
	if (writes.length === 0 || seederAt < 0 || writes.some((at) => at < seederAt || at > seederEnd)) {
		errors.push(
			'main.swift: MJConfigFile (kHammerspoonConfigKey) may be written only inside ' +
				'seedEmbeddedHammerspoonConfig (MLC-001).'
		);
	}
	const calls = [...launcher.matchAll(/seedHammerspoonConfig\(\)/g)].map((m) => m.index);
	const helperAt = launcher.indexOf('private func seedHammerspoonConfig()');
	const retryAt = launcher.indexOf('exited before bootstrap readiness; retrying once');
	const callers = calls.filter((at) => at !== helperAt + 'private func '.length);
	if (
		callers.length !== 2 ||
		!(callers[0] > soleAt && callers[0] < startAt) ||
		!(retryAt > 0 && callers[1] > retryAt)
	) {
		errors.push(
			'main.swift: MJConfigFile is seeded once the sole-launcher lock is held and again before the ' +
				'bootstrap retry, nowhere else (MLC-001).'
		);
	}
	const topLevelAt = launcher.indexOf('let app      = NSApplication.shared');
	if (
		topLevelAt > 0 &&
		/kHammerspoonConfigKey/.test(
			launcher.slice(launcher.lastIndexOf('\n}\n', topLevelAt), topLevelAt)
		)
	) {
		errors.push('main.swift: the top-level code writes no MJConfigFile before the lock (MLC-001).');
	}
}
// The same key makes Launch Services answer a request for another copy of the app
// with the process that asks, without an error: the updated app exited on that
// answer and nothing ran (macos-update-2026-12-23). Only CopyHandover, which
// opens the copy once this process has ended, may start one.
{
	const folder = path.posix.dirname(LAUNCHER);
	for (const entry of fs.readdirSync(path.join(ROOT, folder), { recursive: true })) {
		const file = entry.split(path.sep).join('/');
		if (
			file.endsWith('.swift') &&
			file !== path.basename(LAUNCHER) &&
			/createsNewApplicationInstance/.test(read(`${folder}/${file}`))
		)
			errors.push(
				`${file}: another copy of the app is opened by CopyHandover, never by ` +
					'NSWorkspace.openApplication, which answers with the running one.'
			);
	}
}
const ownership = read(
	repoPath('{ergoptia.macos}/launcher/Sources/ErgoptiPlus/LauncherInstanceOwnership.swift')
);
if (!/O_CLOEXEC/.test(ownership) || !/LOCK_EX \| LOCK_NB/.test(ownership)) {
	errors.push(
		'LauncherInstanceOwnership.swift: the launcher lock must be a non-blocking exclusive flock ' +
			'on a close-on-exec descriptor.'
	);
}
if (!/candidate\.bundleIdentifier == embeddedBundleId/.test(ownership)) {
	errors.push(
		'LauncherInstanceOwnership.swift: stale-runtime replacement must select the embedded bundle ' +
			'identity only, so a Hammerspoon the user installed is never terminated.'
	);
}
// A leftover runtime gets its own controlled-exit bound before it is killed;
// a 3 s literal killed it inside its quit fence (MLC-004).
if (
	!/^let kStaleRuntimeTerminateGrace = LauncherTimings\.userQuitDeadline$/m.test(ownership) ||
	!/^let kStaleRuntimePoll = LauncherTimings\.staleRuntimePoll$/m.test(ownership)
) {
	errors.push(
		'LauncherInstanceOwnership.swift: the leftover-runtime grace must be [ui] user_quit_deadline_ms ' +
			'and its poll [launcher] stale_runtime_poll_ms, both from LauncherTimings (MLC-004).'
	);
}
const admission = read(
	repoPath('{ergoptia.macos}/core/lifecycle/engine/reload/instance_admission.lua')
);
// Both Lua sites read the ids from identifiers.json (generated into identifiers.lua);
// the ids below are what that file declares, compared with the build script's.
const identifiers = JSON.parse(read(repoPath('{ergoptia.shared}/core/text/data/identifiers.json')));
const luaLauncherId = /^M.LAUNCHER_BUNDLE_ID = Identifiers\.bundle_ids\.launcher$/m.test(admission)
	? identifiers.bundle_ids.launcher
	: undefined;
const updaterEmbeddedId = /^local BUNDLED_ID = Identifiers\.bundle_ids\.hammerspoon$/m.test(
	read(repoPath('{ergoptia.macos}/updater/engine/init.lua'))
)
	? identifiers.bundle_ids.hammerspoon
	: undefined;
if (updaterEmbeddedId !== embeddedId) {
	errors.push("updater/engine/init.lua must name the build script's HAMMERSPOON_BUNDLE_ID.");
}
const rootBoot = read(repoPath('{ergoptia.macos}/init.lua'));
if (
	!rootBoot.includes('require("updater.engine").is_local_source()') ||
	!rootBoot.includes('InstanceAdmission.decide(admission_mode, packaged_runtime)')
) {
	errors.push(
		'init.lua must ask Updater.is_local_source() whether it is the packaged runtime before admission.'
	);
}
if (luaLauncherId !== outerId) {
	errors.push("instance_admission.lua must name the build script's launcher BUNDLE_ID.");
}

if (errors.length > 0) {
	console.error('\x1b[31m[ERROR] launcher Info.plist is missing the single-instance guard:\x1b[0m');
	for (const e of errors) console.error('  - ' + e);
	process.exit(1);
}
console.log(
	'\x1b[32m[OK] launcher Info.plist declares LSMultipleInstancesProhibited (F-MED-29).\x1b[0m'
);
