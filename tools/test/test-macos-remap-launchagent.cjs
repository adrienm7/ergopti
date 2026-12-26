// tools/test/test-macos-remap-launchagent.cjs

/**
 * ==============================================================================
 * MODULE: macOS Remap LaunchAgent Crash Guard
 * DESCRIPTION:
 * Proves that ErgoptiPlus ships an independent user LaunchAgent that only the
 * driver registers, and only while « Ergopti uses Karabiner » is on (the GUI
 * launcher never registers it), and that the native lease worker cannot
 * activate a Karabiner generation before the guardian durably arms that exact
 * token.
 *
 * ROOT CAUSE ENCODED:
 * The in-process outer/inner pair can fence Hammerspoon loss, but SIGKILL of all
 * three private processes leaves no survivor to revoke the generation. Looking
 * up or killing a process named "Karabiner" is not a valid repair: Karabiner's
 * UI, Core Service, session agents, watchers, and VirtualHID components are
 * shared with the user's personal configuration. The independent survivor must
 * therefore derive and revoke only one exact ErgoptiPlus token.
 *
 * FEATURES & RATIONALE:
 * 1. Packaging: the signed app contains one own-label LaunchAgent and the build
 *    copies it into Contents/Library/LaunchAgents.
 * 2. Causal ordering: durable record + kernel liveness proof + ARMED precede
 *    inner spawn and ACTIVATE; source presence alone is not sufficient.
 * 3. Isolation: the guardian accepts only a token and derives the canonical CLI
 *    plus mode/tombstone names; no stock Karabiner process family is targeted.
 * 4. Native behavior: XCTest must include abandonment and pre-ARM failure cases,
 *    because a source grep cannot prove flock/fsync/process-loss semantics.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const fs = require('fs');
const path = require('path');
const os = require('node:os');
const { spawnSync } = require('node:child_process');
const { selectGates } = require('./verify-change.cjs');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const {
	commandPlan: swiftLauncherCommandPlan,
	run: runSwiftLauncherGate
} = require('./run-macos-swift-launcher.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const LAUNCHER_ROOT = path.join(ROOT, 'apps', 'ergoptia', 'src', 'macos', 'launcher');
const SOURCE_ROOT = path.join(LAUNCHER_ROOT, 'Sources', 'ErgoptiPlus');
const TEST_ROOT = path.join(LAUNCHER_ROOT, 'Tests', 'ErgoptiPlusTests');
const BUILD_SCRIPT = fs.readFileSync(
	path.join(ROOT, 'tools', 'build', 'macos/build_macos_app.sh'),
	'utf8'
);
const RAW_PACKAGE = fs.readFileSync(path.join(LAUNCHER_ROOT, 'Package.swift'), 'utf8');

/** Reads every matching source file under one fixed tree. */
function readTree(directory, extension) {
	return fs
		.readdirSync(directory, { withFileTypes: true })
		.flatMap((entry) => {
			const entryPath = path.join(directory, entry.name);
			if (entry.isDirectory()) return readTree(entryPath, extension);
			return entry.isFile() && entry.name.endsWith(extension)
				? [fs.readFileSync(entryPath, 'utf8')]
				: [];
		})
		.join('\n');
}

const SWIFT = readTree(SOURCE_ROOT, '.swift');
const XCTEST = readTree(TEST_ROOT, '.swift');
const PLIST_PATH = path.join(LAUNCHER_ROOT, 'fr.ergopti.ergoptia.remap-guardian.plist');
const PLIST = fs.existsSync(PLIST_PATH) ? fs.readFileSync(PLIST_PATH, 'utf8') : '';
const failures = [];

// Admit only the new Debug C target before the unchanged Swift-target guard.
const NATIVE_LISTENER_C_TARGET =
	'\t\t.target(\n\t\t\tname: "CPOSIXCompatibility",\n\t\t\tpath: "Sources/CPOSIXCompatibility",\n\t\t\tpublicHeadersPath: "include",\n\t\t\tcSettings: [.define("ERGOPTI_GUARDIAN_TEST_SUPPORT", .when(configuration: .debug))]\n\t\t),';
const ORIGINAL_C_TARGET =
	'\t\t.target(\n\t\t\tname: "CPOSIXCompatibility",\n\t\t\tpath: "Sources/CPOSIXCompatibility",\n\t\t\tpublicHeadersPath: "include"\n\t\t),';
check(
	RAW_PACKAGE.split(NATIVE_LISTENER_C_TARGET).length - 1 === 1,
	'the exact native compatibility target must compile listener fixture support only in debug builds'
);
const PACKAGE = RAW_PACKAGE.replace(NATIVE_LISTENER_C_TARGET, ORIGINAL_C_TARGET);

const PLIST_WITHOUT_COMMENTS = PLIST.replace(/<!--[\s\S]*?-->/g, '');

/** Escapes one literal value before interpolation into a regular expression. */
function escapeRegex(value) {
	return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/** Reads one simple string value from the fixed property-list fixture. */
function plistString(key) {
	const match = PLIST_WITHOUT_COMMENTS.match(
		new RegExp(`<key>\\s*${escapeRegex(key)}\\s*</key>\\s*<string>([^<]*)</string>`)
	);
	return match?.[1] ?? null;
}

/** Reads one simple boolean value from the fixed property-list fixture. */
function plistBoolean(key) {
	const match = PLIST_WITHOUT_COMMENTS.match(
		new RegExp(`<key>\\s*${escapeRegex(key)}\\s*</key>\\s*<(true|false)\\s*/>`)
	);
	return match?.[1] === 'true';
}

/** Reads one string-array value from the fixed property-list fixture. */
function plistArray(key) {
	const match = PLIST_WITHOUT_COMMENTS.match(
		new RegExp(`<key>\\s*${escapeRegex(key)}\\s*</key>\\s*<array>([\\s\\S]*?)</array>`)
	);
	return match ? [...match[1].matchAll(/<string>([^<]*)<\/string>/g)].map((item) => item[1]) : null;
}

/** Reads one decimal integer value from the fixed property-list fixture. */
function plistInteger(key) {
	const match = PLIST_WITHOUT_COMMENTS.match(
		new RegExp(`<key>\\s*${escapeRegex(key)}\\s*</key>\\s*<integer>(-?[0-9]+)</integer>`)
	);
	return match ? Number.parseInt(match[1], 10) : null;
}

/** Accumulates one mutation-sensitive contract failure. */
function check(condition, message) {
	if (!condition) failures.push(message);
}

/** Finds one ordered source boundary and records absence as a failure. */
function indexAfter(source, needle, after, message) {
	const index = source.indexOf(needle, after);
	check(index >= 0, message);
	return index;
}

check(SWIFT.length > 50000, 'native launcher sources are missing or truncated');
check(XCTEST.length > 20000, 'native launcher XCTest sources are missing or truncated');
check(PLIST.length > 200, 'the bundled remap LaunchAgent plist is missing or empty');
const topLevelKeys = [...PLIST_WITHOUT_COMMENTS.matchAll(/<key>\s*([^<]+?)\s*<\/key>/g)].map(
	(match) => match[1].trim()
);
const expectedPlistKeys = [
	'Label',
	'BundleProgram',
	'ProgramArguments',
	'RunAtLoad',
	'KeepAlive',
	'ProcessType',
	'ThrottleInterval'
];
check(
	JSON.stringify(topLevelKeys) === JSON.stringify(expectedPlistKeys),
	'the packaged LaunchAgent must contain each exact allowed top-level key once and no others'
);
check(
	/^\s*<\?xml[\s\S]*<\/plist>\s*$/.test(PLIST_WITHOUT_COMMENTS),
	'the packaged LaunchAgent must have one complete plist document with no trailing payload'
);
check(
	plistString('Label') === 'fr.ergopti.ergoptia.remap-guardian',
	'the LaunchAgent must use the exact ErgoptiPlus-owned label'
);
check(
	plistString('BundleProgram') === 'Contents/MacOS/Ergoptia',
	'the modern LaunchAgent must resolve the exact signed-bundle executable'
);
check(
	JSON.stringify(plistArray('ProgramArguments')) ===
		JSON.stringify(['Ergoptia', '--karabiner-lease-guardian']),
	'the LaunchAgent argv must contain only the dedicated headless guardian role'
);
check(plistBoolean('RunAtLoad'), 'the guardian must start when launchd loads the job');
check(plistBoolean('KeepAlive'), 'launchd must restart the guardian after Force Quit/SIGKILL');
check(
	plistString('ProcessType') === 'Background',
	'the guardian must remain an independent background process'
);
check(
	plistInteger('ThrottleInterval') === 10,
	'the guardian restart throttle must remain exactly 10 seconds'
);
// The label has one source, _shared/core/text/data/identifiers.json, generated into Swift.
const IDENTIFIERS = JSON.parse(
	fs.readFileSync(
		path.join(ROOT, 'apps/ergoptia/src/_shared/core/text/data/identifiers.json'),
		'utf8'
	)
);
const GUARDIAN_LABEL =
	IDENTIFIERS.service_labels && IDENTIFIERS.service_labels.macos_remap_guardian;
check(
	plistString('Label') === GUARDIAN_LABEL &&
		SWIFT.includes('let kRemapGuardianLabel = Identifiers.ServiceLabels.macosRemapGuardian'),
	'the Swift service label must be the shared identifier, equal to the packaged plist label'
);
check(
	SWIFT.includes('let kRemapGuardianPlistName = kRemapGuardianLabel + ".plist"') &&
		fs.existsSync(path.join(ROOT, `apps/ergoptia/src/macos/launcher/${GUARDIAN_LABEL}.plist`)),
	'the Swift service registration must name the exact packaged plist'
);
const guardianCopy = BUILD_SCRIPT.indexOf('cp "$remap_guardian_plist"');
const guardianDestination = BUILD_SCRIPT.indexOf(
	// The builder names the label through identifiers.sh, the shared single source.
	'"$APP_PATH/Contents/Library/LaunchAgents/${ERGOPTI_SERVICE_LABEL_MACOS_REMAP_GUARDIAN}.plist"',
	guardianCopy
);
const guardianLint = BUILD_SCRIPT.indexOf('plutil -lint', guardianDestination);
const mainStart = BUILD_SCRIPT.indexOf('main() {');
const mainEnd = BUILD_SCRIPT.indexOf('\nmain "$@"', mainStart);
const mainBody =
	mainStart >= 0 && mainEnd > mainStart ? BUILD_SCRIPT.slice(mainStart, mainEnd) : '';
const assembleCall = mainBody.indexOf('assemble_app ');
const codesignCall = mainBody.indexOf('codesign_app');
check(
	guardianCopy >= 0 && guardianDestination > guardianCopy,
	'the app builder must copy the exact guardian plist to Contents/Library/LaunchAgents'
);
check(
	guardianLint > guardianDestination,
	'the copied LaunchAgent must pass plutil before packaging continues'
);
check(
	assembleCall >= 0 && codesignCall > assembleCall,
	'the entrypoint must assemble and lint the LaunchAgent before calling codesign_app'
);
check(
	PACKAGE.split('.define("ERGOPTI_GUARDIAN_TEST_SUPPORT", .when(configuration: .debug))').length -
		1 ===
		2,
	'the executable and XCTest targets must both compile guardian test support in debug builds'
);
check(
	selectGates([
		'apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus/RemapLeaseGuardian.swift'
	]).has('js'),
	'a launcher-only change must select the JS structural guardian gate'
);
check(
	selectGates([
		'apps/ergoptia/src/macos/launcher/Sources/ErgoptiPlus/RemapLeaseGuardian.swift'
	]).has('swift-launcher'),
	'a launcher-only change must select native Swift compilation/XCTest'
);

const nativePlan = swiftLauncherCommandPlan();
check(
	nativePlan.length === 3,
	'the native launcher gate must have exactly lint, build, and test phases'
);
check(
	nativePlan[0][0] === 'plutil' && JSON.stringify(nativePlan[0][1].slice(0, 1)) === '["-lint"]',
	'the first native phase must plutil-lint the bundled LaunchAgent'
);
check(
	nativePlan[1][0] === 'swift' &&
		nativePlan[1][1].join(' ').includes('build -c release --product ErgoptiPlus'),
	'the second native phase must compile the shipping release product'
);
check(
	nativePlan[2][0] === 'swift' && nativePlan[2][1][0] === 'test',
	'the final native phase must execute XCTest'
);
const simulatedCalls = [];
const simulatedFailure = runSwiftLauncherGate({
	platform: 'darwin',
	spawn(command, arguments_) {
		simulatedCalls.push([command, arguments_]);
		return { status: simulatedCalls.length === 2 ? 23 : 0 };
	},
	log() {},
	error() {}
});
check(
	simulatedFailure === 23 && simulatedCalls.length === 2,
	'the native launcher gate must stop immediately and propagate a failing phase status'
);
let deferredSpawnCalls = 0;
check(
	runSwiftLauncherGate({
		platform: 'win32',
		spawn() {
			deferredSpawnCalls += 1;
			return { status: 0 };
		},
		log() {},
		error() {}
	}) === 0 && deferredSpawnCalls === 0,
	'non-macOS verification must report deferral without pretending to spawn native tools'
);

for (const required of [
	'LeaseGuardianRecord',
	'LeaseGuardianRegistration',
	'beginLiveTransport()',
	'endLiveTransport()',
	'--karabiner-lease-guardian',
	'dispatchMain()',
	'ergoptiFlock(',
	'fsync(',
	'ARMED'
]) {
	check(SWIFT.includes(required), `native guardian contract is missing ${required}`);
}

const outerRun = SWIFT.indexOf('final class KarabinerLeaseOuterRuntime');
const arm = indexAfter(
	SWIFT,
	'guardianRegistration.arm',
	outerRun,
	'outer runtime must arm the independent guardian'
);
const spawn = indexAfter(
	SWIFT,
	'spawner.spawn(identity: identity)',
	outerRun,
	'outer runtime inner spawn must remain locatable'
);
check(
	outerRun >= 0 && arm >= 0 && spawn >= 0 && arm < spawn,
	'the guardian must durably return ARMED before any inner can be spawned or activated'
);

const singletonStartup = SWIFT.indexOf('private func acquireSingletonLock()');
const sharedProbe = indexAfter(
	SWIFT,
	'probeSingletonWithoutOwnership()',
	singletonStartup,
	'guardian startup must first perform a non-owning singleton probe'
);
const activationDrain = indexAfter(
	SWIFT,
	'ergoptiFlock(activationGateDescriptor, LOCK_EX)',
	sharedProbe,
	'guardian startup must drain the activation gate'
);
const singletonOwnership = indexAfter(
	SWIFT,
	'acquireSingletonExclusive()',
	activationDrain,
	'guardian startup must acquire singleton ownership only after activation drain'
);
const activePublication = indexAfter(
	SWIFT,
	'state: .active',
	singletonOwnership,
	'guardian startup ACTIVE publication must remain locatable'
);
check(
	singletonStartup >= 0 &&
		sharedProbe < activationDrain &&
		activationDrain < singletonOwnership &&
		singletonOwnership < activePublication,
	'replacement startup must drain prior live writes before any exclusive singleton ownership'
);
const probeDefinition = SWIFT.indexOf('private func probeSingletonWithoutOwnership()');
const probeSharedLock = indexAfter(
	SWIFT,
	'LOCK_SH | LOCK_NB',
	probeDefinition,
	'singleton preflight must use a compatible shared lock'
);
const probeEnd = SWIFT.indexOf('\n\t}', probeDefinition);
check(
	probeDefinition >= 0 && probeSharedLock > probeDefinition && probeSharedLock < probeEnd,
	'the preflight probe must never impersonate an exclusive guardian generation'
);

const atomicGuardianWrite = SWIFT.indexOf('func writeGuardianFileAtomically(');
const acknowledgementWriterLock = indexAfter(
	SWIFT,
	'ergoptiFlock(descriptor, LOCK_EX | LOCK_NB)',
	atomicGuardianWrite,
	'atomic ACK publication must exclusively lock its inode'
);
const acknowledgementReader = SWIFT.indexOf('private func readGuardianAcknowledgement(');
const acknowledgementReaderLock = indexAfter(
	SWIFT,
	'ergoptiFlock(descriptor, LOCK_SH | LOCK_NB)',
	acknowledgementReader,
	'ACK readers must reject a publication whose inode is still locked'
);
check(
	atomicGuardianWrite >= 0 &&
		acknowledgementWriterLock > atomicGuardianWrite &&
		acknowledgementReader >= 0 &&
		acknowledgementReaderLock > acknowledgementReader,
	'a visible ACK must remain unreadable until fsync succeeds or rollback removes it'
);
const guardianTermination = SWIFT.indexOf('private func beginTermination(reason: String)');
const terminationGate = indexAfter(
	SWIFT,
	'activationGateLocker(activationGateDescriptor)',
	guardianTermination,
	'guardian termination activation drain must remain locatable'
);
const drainingPublication = indexAfter(
	SWIFT,
	'state: .draining',
	guardianTermination,
	'guardian DRAINING publication must remain locatable'
);
check(
	guardianTermination >= 0 && terminationGate < drainingPublication,
	'DRAINING must linearize after every previously authorized shared transport'
);

// The switch lives in the driver's config, so only the driver can read it
// before a registration: the GUI launcher must never register the guardian.
const appDelegate = SWIFT.indexOf('final class AppDelegate');
const appDelegateEnd = appDelegate >= 0 ? SWIFT.indexOf('\n}\n', appDelegate) : -1;
const appDelegateSource =
	appDelegateEnd > appDelegate ? SWIFT.slice(appDelegate, appDelegateEnd) : '';
check(appDelegateSource.length > 1000, 'the GUI launcher delegate must remain locatable');
for (const registration of [
	'guardianRegistrar',
	'remapGuardianRegistrationStatus',
	'remapGuardianRegistrationOutcome',
	'ensureLegacyRemapGuardianRegistered(',
	'ensureRemapGuardianRegistered(',
	'.register()'
]) {
	check(
		!appDelegateSource.includes(registration),
		`the GUI launcher must not register the guardian (${registration}); ` +
			'the driver does, only while Ergopti uses Karabiner'
	);
}
check(
	appDelegateSource.includes('launchHammerspoon(at: hsBinary, remapGuardianStatus: .notRequested)'),
	'the GUI launcher must tell the driver that guardian registration is left to it'
);
const LEASE_CONTROLLER = fs.readFileSync(
	path.join(
		ROOT,
		'apps',
		'ergoptia',
		'src',
		'macos',
		'keyboard',
		'adapters',
		'karabiner',
		'lease_controller.lua'
	),
	'utf8'
);
check(
	LEASE_CONTROLLER.includes('local GUARDIAN_REGISTER_FLAG = "--register-remap-guardian"') &&
		LEASE_CONTROLLER.includes('function M.register_guardian(on_done)'),
	'the driver must own guardian registration through the headless registration role'
);
check(
	!SWIFT.includes('handleEmbeddedHammerspoonExit(status: 0)'),
	'production child termination must never synthesize a successful zero status'
);
check(
	SWIFT.includes('ergoptiOpenProcessExitMonitor(') &&
		SWIFT.includes('ergoptiReadProcessExitMonitor('),
	'the launcher must obtain the embedded process wait status through the native kernel seam'
);
const childTracker = SWIFT.indexOf('func trackEmbeddedHammerspoon(');
const statusMonitor = indexAfter(
	SWIFT,
	'beginEmbeddedHammerspoonExitMonitoring(',
	childTracker,
	'the production child tracker must attach the exit-status owner'
);
const trackerEnd = SWIFT.indexOf('\n\t}', statusMonitor);
check(
	childTracker >= 0 && statusMonitor > childTracker && trackerEnd > statusMonitor,
	'the production child tracker must route termination through the kernel status owner'
);
check(
	!SWIFT.includes('NSWorkspace.didTerminateApplicationNotification'),
	'the status-free AppKit notification must not own embedded child termination'
);
check(
	/test\w*Production\w*Exit\w*Monitoring\w*Routes\w*Crash\w*To\w*Fatal\w*Launcher\w*UI/i.test(
		XCTEST
	),
	'XCTest must drive the production exit-monitor callback from a crash into fatal UI'
);
check(
	/test\w*Unexpected\w*Exit\w*Diagnostic\w*Reflects\w*Actual\w*Guardian\w*Status/i.test(XCTEST),
	'XCTest must prove fatal diagnostics match every exported guardian status'
);

for (const forbidden of [
	'Karabiner-Core-Service',
	'karabiner_grabber',
	'karabiner_console_user_server',
	'Karabiner-Menu',
	'VirtualHID'
]) {
	check(
		!PLIST.includes(forbidden),
		`the ErgoptiPlus LaunchAgent must never target shared process family ${forbidden}`
	);
}

check(
	/test\w*Guardian\w*Refuses\w*Activation\w*Before\w*Armed/i.test(XCTEST),
	'XCTest must behaviorally prove pre-ARM failure performs no activation'
);
check(
	/test\w*Guardian\w*Fences\w*Abandoned\w*Record/i.test(XCTEST),
	'XCTest must behaviorally prove exact abandoned-record fencing'
);
check(
	/test\w*Guardian\w*Leaves\w*Personal\w*Karabiner\w*Processes/i.test(XCTEST),
	'XCTest must prove the guardian never signals personal/shared Karabiner processes'
);
check(
	/test\w*Guardian\w*Process\w*Remains\w*Alive/i.test(XCTEST),
	'XCTest must prove the real guardian process remains alive after startup'
);
check(
	/test\w*Guardian\w*Presence\w*Probes\w*DoNot\w*Impersonate\w*Guardian/i.test(XCTEST),
	'XCTest must prove concurrent outer probes cannot impersonate the guardian lock'
);
check(
	/test\w*Modern\w*Guardian\w*Registration\w*Never\w*Bypasses\w*User\w*Denial/i.test(XCTEST),
	'XCTest must prove modern registration errors cannot bypass a disabled background item'
);
check(
	/test\w*Managed\w*Hammerspoon\w*Starts\w*Without\w*Registering\w*The\w*Guardian/i.test(XCTEST),
	'XCTest must behaviorally prove composed startup leaves guardian registration to the driver'
);
check(
	/test\w*Guardian\w*Fences\w*Externally\w*Unlinked\w*Live\w*Record/i.test(XCTEST),
	'XCTest must prove pathname deletion cannot impersonate graceful retirement'
);
check(
	/test\w*Guardian\w*Skips\w*Explicitly\w*Retired\w*Record/i.test(XCTEST),
	'XCTest must prove only the durable RETIRED state suppresses duplicate fencing'
);
check(
	/test\w*Guardian\w*Fences\w*Retirement\w*From\w*Different\w*Record\w*Nonce/i.test(XCTEST),
	'XCTest must prove a foreign canonical RETIRED payload cannot suppress fencing'
);
check(
	/test\w*Guardian\w*Restart\w*Recovers\w*Stale\w*Acknowledgement\w*Temporary/i.test(XCTEST),
	'XCTest must prove a stale ACK temporary cannot block crash recovery'
);
check(
	/test\w*Guardian\w*Drains\w*Replaced\w*Records\w*Directory\w*Before\w*Restart/i.test(XCTEST),
	'XCTest must prove namespace replacement fences before the old guardian exits'
);
check(
	/test\w*Guardian\w*Loss\w*Does\w*Not\w*Outrank\w*Stop\w*Same\w*Parent\w*Batch/i.test(XCTEST),
	'XCTest must prove STOP remains terminal when guardian loss shares its input batch'
);
check(
	/test\w*Guardian\w*Restart\w*Prioritizes\w*Acknowledged\w*Records\w*Beyond\w*Unarmed\w*Cap/i.test(
		XCTEST
	),
	'XCTest must prove unarmed records cannot evict active acknowledged leases after restart'
);
check(
	/test\w*Guardian\w*Termination\w*Fences\w*Locked\w*Active\w*Record\w*Before\w*Exit/i.test(XCTEST),
	'XCTest must prove disabling the guardian fences active locked records before exit'
);
check(
	/test\w*Guardian\w*Termination\w*Cannot\w*Fence\w*Before\w*Armed\w*Activation\w*Completes/i.test(
		XCTEST
	),
	'XCTest must prove termination cannot race ahead of an accepted activation'
);
check(
	/test\w*Guardian\w*Termination\w*Waits\w*For\w*Post\w*Ready\w*Live\w*Transport\w*Acknowledgement/i.test(
		XCTEST
	),
	'XCTest must prove termination cannot overtake a post-READY live transport'
);
check(
	/test\w*Guardian\w*Cannot\w*Publish\w*Draining\w*Between\w*Revalidation\w*And\w*Live\w*Acknowledgement/i.test(
		XCTEST
	),
	'XCTest must linearize public live ACKs before DRAINING under the shared gate'
);
check(
	/test\w*Outer\w*Revalidates\w*Guardian\w*After\w*Live\w*Transport\w*Before\w*Publishing\w*Ready/i.test(
		XCTEST
	),
	'XCTest must suppress live ACKs after their authorizing guardian generation is lost'
);
check(
	/test\w*Outer\w*Retires\w*Live\w*Writer\w*Before\w*Releasing\w*Guardian\w*Drain\w*Gate/i.test(
		XCTEST
	),
	'XCTest must retire the exact writer group before guardian drain can fence and exit'
);
check(
	/test\w*Replacement\w*Guardian\w*Waits\w*For\w*Prior\w*Generation\w*Transport\w*Gate/i.test(
		XCTEST
	),
	'XCTest must drain prior-generation live writes before replacement ACTIVE publication'
);
check(
	/test\w*Guardian\w*Permanent\w*Drain\w*Error\w*Fences\w*Until\w*Exact\w*Gate\w*Can\w*Be\w*Taken/i.test(
		XCTEST
	),
	'XCTest must prove a persistent gate error fences without authorizing guardian exit'
);
check(
	/test\w*Guardian\w*Acknowledgement\w*Rolls\w*Back\w*After\w*Post\w*Rename\w*Directory\w*Sync\w*Failure/i.test(
		XCTEST
	),
	'XCTest must remove a visible ACK after post-rename directory sync failure'
);
check(
	/test\w*Registration\w*Cannot\w*Arm\w*From\w*Post\w*Rename\w*Directory\w*Sync\w*Failure/i.test(
		XCTEST
	),
	'XCTest must prove ARM rejects an ACK whose durable publication failed'
);
check(
	/test\w*Guardian\w*Acknowledgement\w*Durability\w*Lock\w*Is\w*Token\w*Local/i.test(XCTEST),
	'XCTest must prove one ACK fsync cannot block another token live transport'
);
check(
	/test\w*Guardian\w*Fences\w*Live\w*Owner\w*After\w*SIGKILL/i.test(XCTEST),
	'XCTest must reproduce a real LIVE-owner SIGKILL and exact repeated fence'
);
check(
	/test\w*Guardian\w*Restart\w*Fences\w*Orphaned\w*Acknowledgement\w*After\w*Record\w*Loss/i.test(
		XCTEST
	),
	'XCTest must recover a detached token from its durable ACK after guardian restart'
);
check(
	/test\w*Guardian\w*Registration\w*Collision\w*Preserves\w*Existing\w*Record\w*And\w*Acknowledgement/i.test(
		XCTEST
	),
	'XCTest must preserve an existing owner record and ACK on token collision'
);
check(
	/test\w*Legacy\w*Registration\w*Preserves\w*Already\w*Running\w*Guardian/i.test(XCTEST),
	'XCTest must prove legacy registration never bootouts a healthy existing guardian'
);
check(
	/test\w*Legacy\w*Registration\w*Replaces\w*Stale\w*Executable\w*Path\w*Before\w*Ready/i.test(
		XCTEST
	),
	'XCTest must replace a loaded legacy job whose executable path is stale'
);
check(
	/test\w*Fence\w*Transport\w*Bounds\w*Permanent\w*Spawn\w*Failures\w*And\w*Reports\w*First\w*Failure\w*Once/i.test(
		XCTEST
	),
	'XCTest must bound permanent CLI spawn failure and report only the first fence failure'
);
check(
	/test\w*Detached\w*Worker\w*Stops\w*After\w*Bounded\w*Direct\w*Fence\w*Spawn\w*Failures/i.test(
		XCTEST
	),
	'XCTest must prove detached recovery relinquishes permanent CLI spawn failure'
);
check(
	SWIFT.includes('maximumConsecutiveSpawnFailures: Int? = nil'),
	'the shared fence transport must expose a finite worker budget while guardian retries remain unbounded'
);
check(
	SWIFT.includes('guard recoverFenceWithinWorkerBudget() else'),
	'the outer worker must surface exhausted recovery instead of retaining its durable record forever'
);

// A second build directory must not cause the helper to package a stale product.
const launcherStart = BUILD_SCRIPT.indexOf('build_launcher() {');
const launcherEnd = BUILD_SCRIPT.indexOf('\n}\n', launcherStart);
check(
	launcherStart >= 0 && launcherEnd > launcherStart,
	'native launcher build function must exist'
);
const launcherBody = BUILD_SCRIPT.slice(launcherStart, launcherEnd + 2);
// The function consumes the script-level architecture declaration; replay it
// verbatim so the fixture exercises the real flags instead of an empty list.
const archStart = BUILD_SCRIPT.indexOf('LAUNCHER_ARCHS=(');
const archEnd = BUILD_SCRIPT.indexOf('\ndone\n', archStart);
check(archStart >= 0 && archEnd > archStart, 'native launcher architecture declaration must exist');
const archDeclaration = BUILD_SCRIPT.slice(archStart, archEnd + 6);
const temporaryBuild = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-native-product-'));
try {
	fs.mkdirSync(path.join(temporaryBuild, 'selected'));
	fs.writeFileSync(path.join(temporaryBuild, 'selected', 'ErgoptiPlus'), 'current product');
	fs.writeFileSync(path.join(temporaryBuild, 'stale'), 'stale product');
	const buildSelection = spawnSync(
		bashExecutable(),
		[
			'-c',
			`
set -e
LAUNCHER_DIR="$1"
log() { :; }
fail() { exit 1; }
swift() { if [[ "$*" == *--show-bin-path* ]]; then printf '%s/selected\n' "$LAUNCHER_DIR"; fi; }
find() { printf '%s/stale\n' "$LAUNCHER_DIR"; }
lipo() { printf 'x86_64 arm64\n'; }
${archDeclaration}
${launcherBody}
build_launcher
`,
			'fixture',
			bashPath(temporaryBuild)
		],
		{ encoding: 'utf8', timeout: HANG_BOUND_MS }
	);
	check(
		!buildSelection.error &&
			buildSelection.status === 0 &&
			buildSelection.stdout.trim().endsWith('/selected/ErgoptiPlus'),
		'native helper must use the exact SwiftPM-selected product instead of the first cached executable'
	);
} finally {
	fs.rmSync(temporaryBuild, { recursive: true, force: true });
}

// Running the real dispatcher with inert dependencies proves that helper mode
// cannot fall through to downloading or rebuilding the complete application.
const helperDispatch = spawnSync(
	bashExecutable(),
	[
		'-c',
		`
set -e
log() { :; }
fail() { exit 1; }
require_cmd() { :; }
clean_build_dir() { :; }
download_hammerspoon() { printf 'unexpected full application download'; return 97; }
build_native_helper() { printf 'native helper only'; }
${mainBody}
main --native-helper-only
`
	],
	{ encoding: 'utf8', timeout: HANG_BOUND_MS }
);
check(
	!helperDispatch.error &&
		helperDispatch.status === 0 &&
		helperDispatch.stdout === 'native helper only',
	'native helper dispatch must skip the full application download/build pipeline'
);

const artifactVerification = spawnSync(
	process.platform === 'win32' ? 'python' : 'python3',
	['tools/diagnostics/hs274/target/hs274_helper_environment_test.py'],
	{ cwd: ROOT, encoding: 'utf8', timeout: HANG_BOUND_MS }
);
check(
	!artifactVerification.error && artifactVerification.status === 0,
	`native helper artifact authentication must reject altered or stale inputs: ${artifactVerification.stderr || artifactVerification.error || ''}`
);

const registrationJudge = spawnSync(
	process.platform === 'win32' ? 'python' : 'python3',
	['tools/diagnostics/macos/launch/tests/macos_helper_registration_test.py'],
	{ cwd: ROOT, encoding: 'utf8', timeout: HANG_BOUND_MS }
);
check(
	!registrationJudge.error && registrationJudge.status === 0,
	`native guardian acceptance must reject missing receipts and retain primary/cleanup failures: ${registrationJudge.stderr || registrationJudge.error || ''}`
);

if (failures.length > 0) {
	console.error('[FAIL] macOS independent remap LaunchAgent:');
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exit(1);
}

console.log('[OK] macOS remapping is guarded by an exact-token LaunchAgent before activation.');
