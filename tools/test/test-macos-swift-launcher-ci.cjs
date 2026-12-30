// tools/test/test-macos-swift-launcher-ci.cjs

/**
 * ==============================================================================
 * MODULE: macOS Swift Launcher CI Guard
 * DESCRIPTION:
 * Proves that the native ErgoptiPlus launcher is built and its XCTest target is
 * executed to an explicit XCTest verdict on a real macOS runner, and that this
 * result participates in the required macOS aggregate gate.
 *
 * ROOT CAUSE ENCODED:
 * The Hammerspoon unit and virtual-keyboard jobs both run on Ubuntu. The native
 * Swift lease guardian could therefore fail to compile, or every process-level
 * XCTest could go red, while the macOS aggregate job still reported success. It
 * also treated `skipped` as green and repeated dependency names outside `needs`,
 * so adding a job at only one of those sites created another false green.
 * Later, `swift test` began running XCTest followed by an empty swift-testing
 * runner. A dead XCTest process omitted its suite summary, but the second runner
 * supplied exit 0. XCTest-created guardian runtimes also inherited the production
 * `Darwin.exit` boundary, so asynchronous cleanup could kill the whole runner.
 * The workflow needs an independent verdict and tests need explicit termination.
 * Since the pipeline became one reusable workflow per OS, the macOS lane's own
 * result replaces that aggregate job: it fails as soon as any of its jobs fails,
 * and Release runs only when every lane succeeded. The launcher XCTest on
 * macOS 26 then moved out of the package job into its own E2E cell on the
 * build host (role launcher-native), so Build only builds, packages and signs
 * and packages nothing until it passed. The tests append to the real
 * ~/Library/Logs/<app folder>/launcher.log, which the release smoke refuses to
 * launch over: on a runner of their own that log never reaches the build host.
 *
 * FEATURES & RATIONALE:
 * 1. Requires release compilation in the package job and XCTest execution on
 *    `macos-*` in the launcher cell of E2E, before Build; an Ubuntu source grep
 *    cannot substitute for Darwin process and signal semantics. The package
 *    job runs no XCTest, and both build in a scratch path of their own, the
 *    only SwiftPM tree the cache restores.
 * 2. Requires every job of an OS lane to gate its lane: only exact pinned
 *    verdict/diagnostic conditions and no `continue-on-error`, the release
 *    job waiting on the three lanes through its implicit `success()` (no status
 *    function), and ci.yml calling the lane that holds the Swift steps. No step
 *    of the pipeline may set `continue-on-error` beyond the report-only AHK
 *    annotator, and the launch verdict step must run the gate script.
 * 3. Requires the test step to capture line-buffered XCTest output and reject a
 *    missing successful suite summary, even when `swift test` itself exits 0.
 * 4. Reads the workflows through tools/test/ci-pipeline.cjs, which throws on a
 *    missing job, and checks Package.swift's test target, which prevents a
 *    syntactically present but vacuous `swift test` step.
 * 5. Pins the launch profile and runners exactly per run kind, and keeps the
 *    private Sparkle key in the signing step alone. That no gating step of
 *    the box can be skipped is pinned pipeline-wide by
 *    tools/test/test-ci-pipeline-wiring.cjs.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const fs = require('fs');
const path = require('path');
const pipeline = require('./ci-full-default.cjs');
const macRole = require('./fixtures/macos-stage-source.cjs');
const macPlans = require('../ci/verdicts/macos-stage-roles.cjs');
const { canRunSymlinkCase } = require('./lib/host-capabilities.cjs');
const appDirs = require('./lib/app-dirs.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { isBeside } = require('./lib/ci-beside-jobs.cjs');
const { PACKAGE_RULES } = require('./lib/ci-release-jobs.cjs');

const ROOT = require('../lib/repo-paths.cjs').REPO_ROOT;
const MACOS_BOX = `${repoPaths.rel('github.workflows')}/ci-macos.yml`;
const PIPELINE = pipeline.text();
const PACKAGE = fs.readFileSync(
	path.join(ROOT, repoPaths.rel('ergoptia', 'src'), 'macos', 'launcher', 'Package.swift'),
	'utf8'
);
const SWIFT_ROOT = path.join(ROOT, repoPaths.rel('ergoptia', 'src'), 'macos', 'launcher');
// The default logs folder that holds launcher.log (app_dirs.toml).
const MACOS_LOGS_FOLDER = appDirs.segments('logs.macos', 'macos').join('/');
const MAIN_SWIFT = fs.readFileSync(
	path.join(SWIFT_ROOT, 'Sources', 'ErgoptiPlus', 'main.swift'),
	'utf8'
);
const LEASE_WORKER_TESTS = fs.readFileSync(
	path.join(SWIFT_ROOT, 'Tests', 'ErgoptiPlusTests', 'RemapLeaseWorkerTests.swift'),
	'utf8'
);
const POSIX_SHIM = fs.readFileSync(
	path.join(SWIFT_ROOT, 'Sources', 'CPOSIXCompatibility', 'CPOSIXCompatibility.c'),
	'utf8'
);

function readSwiftTree(directory) {
	return fs
		.readdirSync(directory, { withFileTypes: true })
		.flatMap((entry) => {
			const entryPath = path.join(directory, entry.name);
			if (entry.isDirectory()) return readSwiftTree(entryPath);
			return entry.isFile() && entry.name.endsWith('.swift')
				? [fs.readFileSync(entryPath, 'utf8')]
				: [];
		})
		.join('\n');
}

const SWIFT_SOURCES = readSwiftTree(SWIFT_ROOT);

const sparklePackagePin =
	/\.package\(\s*url:\s*"https:\/\/github\.com\/sparkle-project\/Sparkle",\s*exact:\s*"([^"]+)"\s*\)/.exec(
		PACKAGE
	);
const sparkleSigningToolPin = /^\s*SPARKLE_VERSION:\s*'([^']+)'\s*$/m.exec(PIPELINE);

const failures = [];

function check(condition, message) {
	if (!condition) failures.push(message);
}

function escapeRegExp(value) {
	return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function withoutFullLineComments(source) {
	return source.replace(/^\s*#.*$/gm, '');
}

check(
	PIPELINE.length > 10000,
	'the CI pipeline is missing or truncated; refusing to inspect an empty workflow'
);
// locate() throws unless exactly one job of each name exists.
check(
	pipeline.locate('package-macos').file === MACOS_BOX,
	`the \`package-macos\` job, which builds the launcher, must live in the macOS lane, ${MACOS_BOX}`
);
check(
	pipeline.locate('e2e-hs').file === MACOS_BOX,
	`the E2E job, whose launcher cell runs the XCTest, must live in the macOS lane, ${MACOS_BOX}`
);
check(
	!/^ {2}test-swift-launcher:/m.test(pipeline.file(MACOS_BOX)),
	'the launcher XCTest is a cell of the E2E matrix; a separate macOS job for it would add a second lane entry'
);

const swiftJob = withoutFullLineComments(pipeline.job('package-macos'));
check(swiftJob.length > 100, '`package-macos` is absent or empty');
check(
	/^\s+runs-on:\s*macos-26-intel\s*$/m.test(swiftJob),
	'`package-macos` must build the launcher on a real macOS runner'
);
// The launcher is tested on Apple silicon macOS 26, beside the stages, whose Build
// runs on Intel.
for (const release of [true, false]) {
	const context = {
		source_sha: 'a'.repeat(40),
		run_id: '1',
		event_name: 'push',
		release,
		complete: false
	};
	const runners = ['e2e', 'build']
		.flatMap((stage) =>
			['plan', 'applePlan'].flatMap((plan) =>
				macPlans[plan](stage, { ...context, scenarios: ['clean', 'upgraded'] })
			)
		)
		.filter(({ role }) => ['launcher-native', 'package-macos'].includes(role))
		.map(({ runner }) => runner);
	check(
		runners.join() === 'macos-latest,macos-26-intel',
		`the launcher cell and Build run on their own machine (release: ${release})`
	);
}
// The launcher cell is one E2E cell on macOS 26, the macOS Build uses.
const LAUNCHER_CELLS = macPlans
	.applePlan('e2e', {
		source_sha: 'a'.repeat(40),
		run_id: '1',
		event_name: 'push',
		release: false,
		complete: false,
		scenarios: ['clean']
	})
	.filter((cell) => cell.role === 'launcher-native');
check(
	LAUNCHER_CELLS.length === 1 &&
		/^macos-/.test(LAUNCHER_CELLS[0].runner) &&
		LAUNCHER_CELLS[0].architecture === 'host',
	'the launcher XCTest must run in exactly one E2E cell, on a real Apple silicon Mac of the newest macOS'
);
const launcherJob = withoutFullLineComments(
	macRole.body(pipeline.file(MACOS_BOX), 'launcher-native')
);
const launcherStepNames = pipeline.steps(launcherJob).map((candidate) => candidate.name);
check(
	!/\bswift test\b/.test(swiftJob),
	`the package job builds, ${repoPaths.rel('packages')} and signs; the launcher XCTest belongs to its E2E cell`
);
check(
	!/^\s+continue-on-error:\s*true\s*$/m.test(swiftJob),
	'`package-macos` must be gating, not continue-on-error'
);
// Fail fast: a red Hammerspoon Unit, Integration or E2E suite spends no macOS
// packaging minutes. The stages are strictly sequential, so Build needs E2E,
// which needs Integration, which needs every Unit cell. E2E is two jobs: the
// managed Ollama builds, then the cells that receive them.
check(
	JSON.stringify(pipeline.needsOf(pipeline.job('package-macos'))) ===
		JSON.stringify(['e2e-ollama-build', 'e2e-hs']),
	`package-macos must need exactly the E2E suite it admits, got [${pipeline.needsOf(pipeline.job('package-macos')).join(', ')}]`
);

// The launcher build precedes the app build, which precedes its smoke test.
// LauncherLogTests append to the real ~/Library/Logs/<app folder>/launcher.log,
// and the crash-on-launch guard refuses a launcher log it did not start fresh: the
// tests run on the launcher cell's own runner, so the build host never has one.
const PACKAGE_ORDER = [
	'Build release launcher',
	'Build Ergoptia.app',
	'Smoke test built Ergoptia.app (crash-on-launch guard)'
];
const packageStepNames = pipeline
	.steps(pipeline.job('package-macos'))
	.map((candidate) => candidate.name);
const packageOrder = PACKAGE_ORDER.map((name) => packageStepNames.indexOf(name));
check(
	!packageOrder.some((at, index) => at < 0 || (index > 0 && at <= packageOrder[index - 1])),
	`package-macos must run ${PACKAGE_ORDER.join(' < ')}; got: ${packageStepNames.join(' | ')}`
);
check(
	!swiftJob.includes(MACOS_LOGS_FOLDER) &&
		/kMacOSLogsHomeRelativePath|LauncherLog/.test(readSwiftTree(path.join(SWIFT_ROOT, 'Tests'))),
	'no package step may touch the launcher log; the launcher cell writes it on a runner of its own'
);
check(
	/if launcher_log\.exists\(\):\s*\n\s*raise RuntimeError\("Release launch requires a fresh launcher log"\)/.test(
		fs.readFileSync(path.join(ROOT, 'tools', 'diagnostics', 'macos-release-launch.py'), 'utf8')
	),
	'the release smoke no longer refuses a stale launcher log; re-derive why the launcher XCTest leaves the build host'
);

// The tests build in a scratch path of their own, the only SwiftPM tree the
// cache restores, so the app build resolves its dependencies into a clean
// .build as it did on a runner of its own: no cached tree reaches a shipped app.
const SWIFT_SCRATCH = '--scratch-path "$RUNNER_TEMP/swift-launcher-ci"';
for (const owner of [pipeline.job('package-macos'), launcherJob]) {
	const swiftCache = pipeline.step(owner, 'Cache SwiftPM dependencies');
	const cacheLines = swiftCache.split('\n');
	const pathAt = cacheLines.indexOf('          path: |');
	const pathEnd = cacheLines.findIndex((line, index) => index > pathAt && !/^ {12}\S/.test(line));
	const cachedPaths =
		pathAt < 0
			? []
			: cacheLines.slice(pathAt + 1, pathEnd < 0 ? undefined : pathEnd).map((line) => line.trim());
	check(
		cachedPaths.length === 3 &&
			cachedPaths.every((line) =>
				/^\$\{\{ runner\.temp \}\}\/swift-launcher-ci\/(?:artifacts|checkouts|repositories)$/.test(
					line
				)
			),
		`the SwiftPM cache must restore only the launcher scratch path, got: ${cachedPaths.join(', ')}`
	);
}

const plistLintLine =
	launcherJob.split(/\r?\n/).find((line) => /\brun:\s*plutil\s+-lint\b/.test(line)) || '';
check(
	plistLintLine.includes(
		`${repoPaths.rel('ergoptia.macos')}/launcher/fr.ergopti.ergoptia.remap-guardian.plist`
	),
	'the launcher cell must plutil-lint the exact bundled guardian LaunchAgent'
);
check(
	!plistLintLine.includes('|| true'),
	'the guardian plist lint step must not swallow malformed XML'
);

// Read the exact package step, independently of native bootstrap jobs and
// whether YAML represents its run as one line or a literal block. A piped build
// is admitted only with the exact original errexit/pipefail owner and log sink.
function releaseBuildInvocation(step) {
	const lines = (pipeline.runOf(step) || []).map((line) => line.trim()).filter(Boolean);
	const commands = lines.filter((line) => /^swift build\b/.test(line));
	if (commands.length !== 1) return '';
	const command = commands[0];
	const capture = ' 2>&1 | tee "$RUNNER_TEMP/macos-release-launcher-build.log"';
	if (command.endsWith(capture)) {
		if (lines.length !== 2 || lines[0] !== 'set -euo pipefail') return '';
		return command.slice(0, -capture.length);
	}
	return lines.length === 1 ? command : '';
}
const releaseBuildStep = pipeline.step(swiftJob, 'Build release launcher');
const buildLine = releaseBuildInvocation(releaseBuildStep);
check(
	buildLine.includes(`--package-path ${repoPaths.rel('ergoptia.macos')}/launcher`),
	'the Swift build step must compile the packaged launcher directory'
);
check(
	buildLine.endsWith(SWIFT_SCRATCH),
	`the Swift build step must build in the tests' own scratch path, ${SWIFT_SCRATCH}`
);
check(
	/(?:^|\s)(?:-c|--configuration)\s+release(?:\s|$)/.test(buildLine),
	'the Swift build step must compile the release configuration that ships'
);
check(
	/(?:^|\s)--product\s+ErgoptiPlus(?:\s|$)/.test(buildLine),
	'the Swift build step must compile the ErgoptiPlus executable product'
);
check(!buildLine.includes('|| true'), 'the Swift build step must not swallow compilation failure');

const literalBuild = `swift build -c release --product ErgoptiPlus --package-path ${repoPaths.rel('ergoptia.macos')}/launcher --scratch-path "$RUNNER_TEMP/swift-launcher-ci"`;
const literalCapture = ' 2>&1 | tee "$RUNNER_TEMP/macos-release-launcher-build.log"';
const inlineBuildFixture = [
	'      - name: Build release launcher',
	`        run: ${literalBuild}`
].join('\n');
const blockBuildFixture = [
	'      - name: Build release launcher',
	'        shell: bash',
	'        run: |',
	'          set -euo pipefail',
	`          ${literalBuild}${literalCapture}`
].join('\n');
check(
	releaseBuildInvocation(inlineBuildFixture) === literalBuild &&
		releaseBuildInvocation(blockBuildFixture) === literalBuild,
	'the exact package build receiver must admit both inline and captured literal scripts'
);
for (const refusedBuild of [
	blockBuildFixture.replace('set -euo pipefail', 'set -eu'),
	blockBuildFixture.replace('set -euo pipefail', 'set +e'),
	blockBuildFixture.replace('set -euo pipefail', 'set -euo pipefail\n          set +e'),
	blockBuildFixture.replace(literalCapture, ' || true'),
	blockBuildFixture.replace(literalCapture, literalCapture + ' || true'),
	blockBuildFixture + `\n          ${literalBuild}`
]) {
	check(
		releaseBuildInvocation(refusedBuild) === '',
		'the literal package build receiver must reject swallowed pipeline failure or duplicate compilation'
	);
}
const independentBuildFixture = [
	'    steps:',
	'      - name: Build the actual launcher native transport roles',
	'        run: swift build -c debug --product ForeignProduct --package-path unrelated',
	blockBuildFixture
].join('\n');
check(
	releaseBuildInvocation(pipeline.step(independentBuildFixture, 'Build release launcher')) ===
		literalBuild,
	'a preceding independent native build must not replace the exact package launcher build'
);

const testStep = pipeline.step(launcherJob, 'Run Swift launcher tests on macOS 26');
check(
	testStep.length > 100,
	'`Run Swift launcher tests on macOS 26` is absent or too small to enforce a trustworthy XCTest verdict'
);
check(
	/script -q \/dev\/null swift test\b/.test(testStep),
	'the Swift test step must use a pseudo-terminal so the last completed XCTest is visible'
);
check(
	testStep.includes(`--package-path ${repoPaths.rel('ergoptia.macos')}/launcher`),
	'the Swift test step must execute the packaged launcher test target'
);
check(
	testStep.includes(
		`swift test --package-path ${repoPaths.rel('ergoptia.macos')}/launcher ${SWIFT_SCRATCH} `
	),
	`the Swift test step must build in the tests' own scratch path, ${SWIFT_SCRATCH}`
);
check(!testStep.includes('|| true'), 'the Swift test step must not swallow XCTest failure');
check(
	/set -euo pipefail/.test(testStep),
	'the Swift test step must propagate failures through its log-capture pipeline'
);
const logVariable =
	/\b([A-Za-z_][A-Za-z0-9_]*)="\$\(mktemp "\$RUNNER_TEMP\/swift-launcher-evidence\/xctest\.log\.XXXXXX"\)"/.exec(
		testStep
	)?.[1] || '';
check(
	logVariable.length > 0,
	'the Swift test step must allocate its exact uploaded private transcript with mktemp'
);
check(
	logVariable.length > 0 &&
		new RegExp(`\\btee\\s+["']?\\$${escapeRegExp(logVariable)}\\b`).test(testStep),
	'the Swift test step must capture the complete pseudo-terminal transcript'
);
check(
	logVariable.length > 0 &&
		new RegExp(
			`grep\\s+-Fq\\s+["']Test Suite 'All tests' passed["']\\s+["']?\\$${escapeRegExp(logVariable)}\\b`
		).test(testStep),
	'(macos-xctest-summary-required-2026-08-27) the Swift test step must require the successful summary from that transcript'
);
check(
	/::error::[^\n]*XCTest[^\n]*summary/.test(testStep) && /\bexit 1\b/.test(testStep),
	'(macos-xctest-summary-required-2026-08-27) a missing XCTest summary must fail the job explicitly'
);
const nodeSetup = pipeline.step(
	launcherJob,
	'Prepare Node for native policy fixtures and XCTest evidence'
);
check(
	/uses:\s*actions\/setup-node@v4/.test(nodeSetup) &&
		/node-version-file:\s*'\.node-version'/.test(nodeSetup) &&
		launcherStepNames.indexOf('Prepare Node for native policy fixtures and XCTest evidence') <
			launcherStepNames.indexOf('Run Swift launcher tests on macOS 26'),
	'native generated-policy probes and XCTest evidence require the repository-owned Node version before XCTest'
);
check(
	testStep.includes('swift_pipeline_status=("${PIPESTATUS[@]}")') &&
		/set \+e\s*\n\s*script -q/.test(testStep) &&
		/swift_pipeline_status=\([^\n]+\)\s*\n\s*node tools\/diagnostics\/swift_xctest_evidence\.cjs/.test(
			testStep
		) &&
		/xctest_evidence_status=\$\?\s*\n\s*node tools\/diagnostics\/owned_program_xctest_notice\.cjs "\$RUNNER_TEMP\/swift-launcher-evidence\/verdict\.json" "\$xctest_log" "\$\(git rev-parse HEAD\)"\s*\n\s*owned_program_evidence_status=\$\?\s*\n\s*node tools\/diagnostics\/tis_evidence_transport\.cjs[^\n]+\n\s*tis_evidence_status=\$\?\s*\n\s*set -e/.test(
			testStep
		) &&
		testStep.includes(
			'if [ "$xctest_evidence_status" -ne 0 ]; then exit "$xctest_evidence_status"; fi'
		) &&
		testStep.includes(
			'if [ "$tis_evidence_status" -ne 0 ]; then exit "$tis_evidence_status"; fi'
		) &&
		testStep.includes(
			'if [ "$owned_program_evidence_status" -ne 0 ]; then exit "$owned_program_evidence_status"; fi'
		) &&
		testStep.indexOf('if [ "$xctest_evidence_status" -ne 0 ]') <
			testStep.indexOf('if [ "$tis_evidence_status" -ne 0 ]') &&
		testStep.indexOf('if [ "$tis_evidence_status" -ne 0 ]') <
			testStep.indexOf('if [ "$owned_program_evidence_status" -ne 0 ]') &&
		testStep.indexOf('if [ "$owned_program_evidence_status" -ne 0 ]') <
			testStep.indexOf('if ! grep -Fq') &&
		testStep.includes('"${swift_pipeline_status[0]}" "${swift_pipeline_status[1]}"') &&
		!/trap[^\n]*rm[^\n]*xctest_log/.test(testStep),
	'the XCTest evidence owner receives both real pipeline statuses before errexit, and retains the transcript on failure'
);
const ownedPolicyStep = pipeline.step(
	launcherJob,
	'Run owned program XCTest notice constructed-policy controls'
);
check(
	pipeline.stepField(ownedPolicyStep, 'run') ===
		`node ${repoPaths.rel('tools.test')}/test-owned-program-xctest-notice.cjs` &&
		pipeline.stepField(ownedPolicyStep, 'if') === macRole.condition('launcher-native') &&
		pipeline.stepField(ownedPolicyStep, 'continue-on-error') === null &&
		launcherStepNames.indexOf('Run owned program XCTest notice constructed-policy controls') >
			launcherStepNames.indexOf('Prepare Node for native policy fixtures and XCTest evidence') &&
		launcherStepNames.indexOf('Run owned program XCTest notice constructed-policy controls') <
			launcherStepNames.indexOf('Run Swift launcher tests on macOS 26'),
	'the independently authored owned-program policy corpus runs unconditionally before native XCTest'
);
const transcriptUpload = pipeline.step(launcherJob, 'Upload Swift launcher failure transcript');
check(
	/uses:\s*actions\/upload-artifact@v4/.test(transcriptUpload) &&
		pipeline.stepField(transcriptUpload, 'if') ===
			macRole.condition(
				'launcher-native',
				"${{ failure() && steps.swift-launcher-tests.outcome == 'failure' }}"
			) &&
		/path:\s*\$\{\{ runner\.temp \}\}\/swift-launcher-evidence/.test(transcriptUpload) &&
		/if-no-files-found:\s*error/.test(transcriptUpload) &&
		launcherStepNames.indexOf('Upload Swift launcher failure transcript') >
			launcherStepNames.indexOf('Run Swift launcher tests on macOS 26'),
	'a failed native XCTest step must upload the retained transcript and exact verdict'
);
check(
	/\.testTarget\s*\(\s*name:\s*"ErgoptiPlusTests"/s.test(PACKAGE),
	'Package.swift must register the ErgoptiPlusTests target that CI claims to run'
);
check(
	!/\bDarwin\.flock\s*\(/.test(SWIFT_SOURCES),
	'Swift 6.3 resolves `Darwin.flock(...)` as the struct; use ergoptiFlock instead'
);
check(
	!/\b_NSGetEnviron\s*\(/.test(SWIFT_SOURCES),
	'the current macOS SDK does not expose `_NSGetEnviron`; use duplicateProcessEnvironment'
);
check(
	!/\bDarwin\.fork\s*\(/.test(SWIFT_SOURCES),
	'Swift 6.3 marks `Darwin.fork()` unavailable; use the posix_spawn test helper'
);
check(
	/ergopti_flock_compat\s*\(/.test(SWIFT_SOURCES),
	'the Swift launcher must retain its C ABI flock compatibility shim'
);
check(
	/return flock\s*\(descriptor, operation\)/.test(POSIX_SHIM),
	'the C compatibility target must call the real BSD flock function'
);
check(
	/"CPOSIXCompatibility"/.test(PACKAGE),
	'Package.swift must link the explicit C POSIX compatibility target'
);
check(
	sparklePackagePin !== null,
	'Package.swift must pin Sparkle with `exact:` so clean builds cannot float to a new release'
);
check(
	sparklePackagePin !== null &&
		sparkleSigningToolPin !== null &&
		sparklePackagePin[1] === sparkleSigningToolPin[1],
	'the launcher and release signing tool must use the same exact Sparkle version'
);
check(
	!/hashFiles\([^\r\n)]*Package\.resolved/.test(PIPELINE),
	'the SwiftPM cache key must not pretend an ignored Package.resolved is tracked input'
);
check(
	/SWIFT_BACKTRACE:\s*enable=yes/.test(testStep),
	'the Swift XCTest step must emit an actionable backtrace after a native crash'
);
check(
	/func duplicateProcessEnvironment\s*\(/.test(SWIFT_SOURCES),
	'the Swift launcher must retain its owned posix_spawn environment builder'
);
check(
	/let kPOSIXTestHelperFlag\s*=\s*"--posix-test-helper"/.test(SWIFT_SOURCES),
	'the cross-process POSIX tests must retain their debug-only helper role'
);
check(
	/func runPOSIXTestHelper\s*\(/.test(SWIFT_SOURCES),
	'the real launcher must implement the cross-process POSIX test helper'
);
check(
	!/^let k[A-Za-z0-9_]*\s*(?::[^=]+)?=/m.test(MAIN_SWIFT),
	'shared constants must not live in executable main.swift globals'
);
check(
	!/terminateProcess:\s*@escaping\s*\(Int32\)\s*->\s*Void\s*=\s*\{\s*Darwin\.exit/s.test(
		SWIFT_SOURCES
	),
	'(macos-xctest-explicit-termination-2026-08-27) guardian runtimes must choose process termination explicitly'
);
const guardianRuntimeTestCalls = (LEASE_WORKER_TESTS.match(/RemapLeaseGuardianRuntime\s*\(/g) || [])
	.length;
const explicitTestTerminations = (LEASE_WORKER_TESTS.match(/terminateProcess\s*:/g) || []).length;
check(
	guardianRuntimeTestCalls >= 25,
	'the guardian-runtime termination guard must cover the complete XCTest call-site class'
);
check(
	explicitTestTerminations === guardianRuntimeTestCalls,
	'(macos-xctest-explicit-termination-2026-08-27) every XCTest guardian runtime must replace process exit'
);

// The lane result is the aggregate gate. A job-level `if:` or `continue-on-error`
// is how a job becomes skipped or ignored while its lane still reports success,
// which is what the old aggregate's "skipped counts as green" bug did. Only
// exact verdict conditions and scoped manual qualification jobs are allowed.
// The latter retains ordinary admission and adds diagnostic receiving after a
// manual E2E failure; every mandatory failure still rejects the lane verdict.
function isManualLeaseSilenceQualification(rel, jobId, condition) {
	return (
		rel === MACOS_BOX &&
		jobId === 'lease-silence-native' &&
		condition === macRole.condition('lease-silence-native')
	);
}

// Fixed scope cases were frozen before the new admission helper.
const LEASE_SILENCE_MANUAL_SCOPE_CASES = [
	[
		'exact_manual_macos_lease',
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'lease-silence-native',
		"${{ github.event_name == 'workflow_dispatch' && !inputs.release }}",
		true
	],
	[
		'windows_lane_refuses',
		`${repoPaths.rel('github.workflows')}/ci-windows.yml`,
		'lease-silence-native',
		"${{ github.event_name == 'workflow_dispatch' && !inputs.release }}",
		false
	],
	[
		'path_alias_refuses',
		`./${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'lease-silence-native',
		"${{ github.event_name == 'workflow_dispatch' && !inputs.release }}",
		false
	],
	[
		'archive_is_separate_contract',
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'item36-native',
		"${{ github.event_name == 'workflow_dispatch' && !inputs.release }}",
		false
	],
	[
		'job_suffix_refuses',
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'lease-silence-native-extra',
		"${{ github.event_name == 'workflow_dispatch' && !inputs.release }}",
		false
	],
	[
		'missing_condition_refuses',
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'lease-silence-native',
		null,
		false
	],
	[
		'always_refuses',
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'lease-silence-native',
		'always()',
		false
	],
	[
		'release_predicate_refuses',
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'lease-silence-native',
		"${{ github.event_name == 'workflow_dispatch' && inputs.release }}",
		false
	],
	[
		'push_predicate_refuses',
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'lease-silence-native',
		"${{ github.event_name == 'push' && !inputs.release }}",
		false
	],
	[
		'changed_literal_refuses',
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
		'lease-silence-native',
		"${{ github.event_name == 'workflow_dispatch' && !inputs.release && !cancelled() }}",
		false
	]
];
for (const [name, rel, jobId, condition, expected] of LEASE_SILENCE_MANUAL_SCOPE_CASES) {
	check(
		isManualLeaseSilenceQualification(
			rel,
			jobId,
			condition === null
				? null
				: macRole
						.condition('lease-silence-native')
						.replace(
							"github.event_name == 'workflow_dispatch' && !inputs.release",
							condition.replace(/^\$\{\{\s*/, '').replace(/\s*\}\}$/, '')
						)
		) === expected,
		`(lease-silence-manual-scope) ${name} must retain its exact frozen admission`
	);
}

const leaseBody = macRole.body(pipeline.file(MACOS_BOX), 'lease-silence-native');
check(
	isManualLeaseSilenceQualification(
		MACOS_BOX,
		'lease-silence-native',
		pipeline.stepField(
			pipeline.step(leaseBody, 'Execute the actual paired native silence control'),
			'if'
		)
	),
	'actual lease role retains its closed manual nonrelease admission'
);

const BOX_FILES = {
	macos: MACOS_BOX,
	windows: `${repoPaths.rel('github.workflows')}/ci-windows.yml`,
	linux: `${repoPaths.rel('github.workflows')}/ci-linux.yml`
};
// The stages after Unit run unless the persisted change impact plan left them
// out. Exactly one of a lane's two verdicts then runs, whatever failed: the one
// of the whole chain, or the one of the Unit rows, which admits that plan.
const ALLOWED_JOB_IFS = {
	'windows-ok': 'always() && inputs.tail',
	'macos-ok': 'always() && inputs.tail',
	'linux-ok': 'always() && inputs.tail',
	'windows-rows-ok': 'always() && !inputs.tail',
	'macos-rows-ok': 'always() && !inputs.tail',
	// Build and Install and launch run outside a release whatever the tests said.
	...require('./fixtures/lane-start-conditions.cjs'),
	// Its cells wait for the native builds to end.
	'e2e-hs': require('./fixtures/macos-stage-source.cjs').E2E_CONDITION,
	// The Apple silicon cells of a run that publishes nothing, and their verdict.
	...require('./fixtures/macos-stage-source.cjs').APPLE_CONDITIONS,
	'linux-rows-ok': 'always() && !inputs.tail',
	'integration-ahk': 'inputs.tail',
	'integration-hs': 'inputs.tail',
	'integration-linux': 'inputs.tail'
};
for (const rel of Object.values(BOX_FILES)) {
	for (const boxJob of pipeline.jobs(rel)) {
		const condition = pipeline.field(boxJob.body, 'if');
		const manualArchiveQualification =
			rel === MACOS_BOX &&
			boxJob.id === 'item36-native' &&
			condition === "${{ github.event_name == 'workflow_dispatch' && !inputs.release }}";
		check(
			condition === null ||
				ALLOWED_JOB_IFS[boxJob.id] === condition ||
				manualArchiveQualification ||
				isManualLeaseSilenceQualification(rel, boxJob.id, condition),
			`${rel}: job \`${boxJob.id}\` has job-level \`if: ${condition}\`; only ` +
				`${Object.entries(ALLOWED_JOB_IFS)
					.map(([id, value]) => `${id} (${value})`)
					.join(' and ')} may`
		);
		check(
			pipeline.field(boxJob.body, 'continue-on-error') ===
				require('./fixtures/macos-stage-source.cjs').toleranceOf(boxJob.id),
			`${rel}: job \`${boxJob.id}\` must not set continue-on-error; its failure must fail the box`
		);
	}
}
for (const [id, condition] of Object.entries(ALLOWED_JOB_IFS)) {
	check(
		pipeline.field(pipeline.job(id), 'if') === condition,
		`the allow-listed job \`${id}\` must keep exactly \`if: ${condition}\``
	);
}
// The same holds one level down: a gating step with continue-on-error turns its
// own failure green, and its job then gates nothing. The report-only AHK annotator
// may set it, the step before it remains the gate; and Wine's install, which gates
// nothing: without Wine the Windows lane loads the driver itself. A prerelease goes on without
// the packages of the phones, a stable release does not (test-android-app.cjs, test-ios-app.cjs).
const ALLOWED_STEP_CONTINUE_ON_ERROR = {
	'Annotate AHK results': 'true',
	'Install the Wine archives and AutoHotkey': 'true',
	'Test the Android keyboard and sign its APK': PACKAGE_RULES.goesOn,
	'Build and check the iOS packages': PACKAGE_RULES.goesOn,
	'Make the word files of the computers': PACKAGE_RULES.goesOn
};
// Nor does a try of an upload that GitHub may refuse, as long as a later step of the
// same shared action reads its outcome and fails the job (test-managed-ollama-handoff.cjs
// holds that action to its four steps).
const judgedLater = (steps, index) => {
	const id = pipeline.stepField(steps[index].body, 'id');
	return (
		pipeline.stepField(steps[index].body, 'uses') === 'actions/upload-artifact@v4' &&
		id !== null &&
		steps
			.slice(index + 1, index + 4)
			.some(
				({ body }) =>
					pipeline.stepField(body, 'continue-on-error') === null &&
					(pipeline.stepField(body, 'if') ?? '').includes(`steps.${id}.outcome`) &&
					/^ +exit 1$/m.test(body)
			)
	);
};
for (const entry of pipeline.files()) {
	for (const pipelineJob of pipeline.jobs(entry.rel)) {
		const jobSteps = pipeline.steps(pipelineJob.body);
		for (const [index, pipelineStep] of jobSteps.entries()) {
			const value = pipeline.stepField(pipelineStep.body, 'continue-on-error');
			check(
				value === null ||
					ALLOWED_STEP_CONTINUE_ON_ERROR[pipelineStep.name] === value ||
					judgedLater(jobSteps, index),
				`${entry.rel}: step "${pipelineStep.name}" of job \`${pipelineJob.id}\` sets continue-on-error: ${value}; ` +
					`only ${Object.keys(ALLOWED_STEP_CONTINUE_ON_ERROR).join(' and ')} may`
			);
		}
	}
}
for (const [name, value] of Object.entries(ALLOWED_STEP_CONTINUE_ON_ERROR)) {
	check(
		pipeline.stepField(pipeline.findStep(name).body, 'continue-on-error') === value,
		`the allow-listed step "${name}" must keep exactly continue-on-error: ${value}`
	);
}

/** Keeps the Common caller separate from native OS qualification owners. */
function rootCallersMatch(callers) {
	return (
		JSON.stringify(callers.map((call) => [call.id, call.uses]).sort()) ===
		JSON.stringify(
			Object.entries({ core: `${repoPaths.rel('github.workflows')}/ci-common.yml`, ...BOX_FILES })
				.map(([id, rel]) => [id, `./${rel}`])
				.sort()
		)
	);
}

// Release requires all four lanes and the root's canonical publication plan.
// ci.yml calls Release (ci-release.yml) apart from the four lanes.
const RELEASE_REL = `${repoPaths.rel('github.workflows')}/ci-release.yml`;
const publicationCalls = pipeline.calls().filter((call) => call.id === 'publication');
check(
	JSON.stringify(publicationCalls) ===
		JSON.stringify([{ id: 'publication', uses: `./${RELEASE_REL}` }]),
	`ci.yml must call Release once, as publication, got ${JSON.stringify(publicationCalls)}`
);
const callers = pipeline.calls().filter((call) => call.id !== 'publication' && !isBeside(call.id));
check(
	rootCallersMatch(callers),
	`ci.yml must call exactly Common and the three OS lanes, got ${JSON.stringify(callers)}`
);
for (const mutated of [
	callers.filter((call) => call.id !== 'core'),
	[...callers, { id: 'extra', uses: `./${repoPaths.rel('github.workflows')}/ci-common.yml` }],
	callers.map((call) => (call.id === 'core' ? { ...call, id: 'unknown' } : call)),
	callers.map((call) =>
		call.id === 'core'
			? { ...call, uses: `./${repoPaths.rel('github.workflows')}/ci-linux.yml` }
			: call
	)
]) {
	check(
		!rootCallersMatch(mutated),
		'the root lane inventory must reject missing or forged callers'
	);
}
const release = pipeline.job('release');
const releaseNeeds = pipeline.needsOf(release);
check(
	JSON.stringify(releaseNeeds) ===
		JSON.stringify([
			'publication-plan',
			'promo-film',
			'computer-words',
			'macos-update',
			'language-files',
			'emoji-fonts',
			'android-apk',
			'ios-packages'
		]),
	'release waits only on its complete publication admission and the film it publishes'
);
check(
	JSON.stringify(pipeline.needsOf(pipeline.job('publication')).sort()) ===
		JSON.stringify(['core', 'macos', 'windows', 'linux', 'complete'].sort()),
	'publication admission requires the four actual lane results and the complete checks'
);
check(
	pipeline
		.step(pipeline.job('publication-plan'), 'Assert every required lane and the original plan')
		.includes('publication-plan.cjs receive'),
	'publication admission must consume the retained original plan'
);
for (const needed of ['publication-plan']) {
	check(
		releaseNeeds.includes(needed),
		`release must need \`${needed}\`, got [${releaseNeeds.join(', ')}]`
	);
	// locate() throws when the needed job no longer exists under that id.
	check(
		pipeline.locate(needed).file === RELEASE_REL,
		`release's need \`${needed}\` must be a job of ${RELEASE_REL}`
	);
}
// No status function: implicit success() requires Common and all three OSes.
// The event test keeps a regression in the plan script alone
// from publishing a pull request or a dispatch run, where PAT_ERGOPTI is read.
const releaseIf = pipeline.field(release, 'if');
check(
	!/\b(?:always|success|failure|cancelled)\s*\(/.test(releaseIf || ''),
	`release.if must hold no status function, got: ${releaseIf}`
);
check(
	releaseIf === "github.event_name == 'push' && needs.publication-plan.outputs.release == 'true'",
	`release.if must be exactly github.event_name == 'push' && needs.publication-plan.outputs.release == 'true', got: ${releaseIf}`
);

// Forks receive no secrets: without a stand-in key their package opens a
// Sparkle error and the launch gate fails every outside contribution. A
// release refuses that fallback before it is reached: a throwaway public key
// matches no private key, so installed copies could never update again.
const packageJob = pipeline.job('package-macos');
const packageBuild = withoutFullLineComments(pipeline.step(packageJob, 'Build Ergoptia.app'));
check(
	/^\s+ERGOPTI_RELEASE:\s*\$\{\{\s*inputs\.release\s*\}\}\s*$/m.test(packageBuild),
	'(fork-sparkle-key) the package build must know whether it builds the release'
);
check(
	/if \[ -z "\$SPARKLE_PUBLIC_KEY" \]; then[\s\S]*?\/dev\/urandom[\s\S]*?fi[\s\S]*?build_macos_app\.sh/.test(
		packageBuild
	),
	'(fork-sparkle-key) the unreleased package must substitute a throwaway Sparkle key when the secret is absent'
);
check(
	/if \[ -z "\$SPARKLE_PUBLIC_KEY" \]; then\s*if \[ "\$ERGOPTI_RELEASE" = true \]; then[^\n]*\n\s*echo "::error::[^\n]*\n\s*exit 1\s*\n\s*fi[\s\S]*?\/dev\/urandom/.test(
		packageBuild
	),
	'(fork-sparkle-key) a release build must fail with ::error:: before the throwaway Sparkle key is generated'
);
check(
	!/\/dev\/urandom/.test(pipeline.textWithout('package-macos')),
	'(fork-sparkle-key) only the package-macos build may generate a throwaway Sparkle key'
);

// Every push/PR launches the packaged app over user states; a release run
// launches the release archive itself on Apple silicon and Intel.
const launch = withoutFullLineComments(pipeline.job('launch'));
check(pipeline.locate('launch').file === MACOS_BOX, `the launch gate must live in ${MACOS_BOX}`);
check(
	pipeline.needsOf(launch).includes('package-macos'),
	'(symlinked-config-dir) the launch gate must wait for the package it launches'
);
check(
	/^\s+name:\s*assets-macos\s*$/m.test(
		pipeline.step(launch, 'Download the package built by this run')
	),
	'(symlinked-config-dir) the launch gate must install the assets-macos archive that release publishes'
);
check(
	launch.includes('fromJSON(needs.package-macos.outputs.testbuild_matrix)'),
	'(symlinked-config-dir) launch cells consume the Build-owned test-build plan'
);
check(
	pipeline
		.step(packageJob, 'Resolve exact test-build stage roles')
		.includes('MACOS_LAUNCH_SCENARIOS: ${{ steps.profile.outputs.scenarios }}'),
	'(symlinked-config-dir) the plan receives the original canonical scenario profile'
);
for (const release of [false, true]) {
	const scenarios = ['clean', 'karabiner_config', 'upgraded', 'source_logs'];
	const context = {
		source_sha: 'a'.repeat(40),
		run_id: '1',
		event_name: 'push',
		release,
		complete: true,
		scenarios
	};
	const cells = ['plan', 'applePlan']
		.flatMap((plan) => macPlans[plan]('testbuild', context))
		.filter((cell) => cell.role === 'launch');
	// Each processor launches every scenario exactly once, in canonical order: Intel in
	// the stage, Apple silicon beside it, its last lot on macOS 26.
	const expected = [
		['macos-15-intel', 'clean'],
		['macos-15-intel', 'karabiner_config'],
		['macos-15-intel', 'upgraded'],
		['macos-15-intel', 'source_logs'],
		['macos-15', 'clean'],
		['macos-15', 'karabiner_config'],
		['macos-latest', 'upgraded'],
		['macos-latest', 'source_logs']
	];
	check(
		JSON.stringify(
			cells.flatMap((cell) =>
				macPlans.lotScenarios(cell.scenario).map((scenario) => [cell.runner, scenario])
			)
		) === JSON.stringify(expected),
		'(symlinked-config-dir) every scenario retains the exact per-profile native runner matrix'
	);
}
// The release profile adds the release-only scenarios (source_logs,
// symlink_config_documents); a profile stuck on ci drops them from every
// release without a failure.
const profileStep = pipeline.step(packageJob, 'Resolve the launch-gate scenario profile');
check(
	profileStep.split('\n').includes("          PROFILE: ${{ inputs.release && 'release' || 'ci' }}"),
	'(symlinked-config-dir) a release run must resolve the release scenario profile, any other run the ci one'
);
check(
	pipeline.stepField(profileStep, 'run') ===
		`python3 ${repoPaths.rel('tools')}/diagnostics/macos_launch_gate.py --print-matrix "$PROFILE" >> "$GITHUB_OUTPUT"`,
	'(symlinked-config-dir) the scenario profile must come from macos_launch_gate.py, the one scenario list'
);
// The private Sparkle key reaches one step: the one that signs. Anywhere else,
// a build script or a job-level env could read or log it. The workflow hands
// it to the shared build-macos action once, and inside the action only the
// signing step reads that input.
const MACOS_BUILD_CALL = withoutFullLineComments(
	pipeline.step(packageJob, 'Build, sign and upload the application')
);
const MACOS_BUILD_ACTION = withoutFullLineComments(
	fs.readFileSync(
		path.join(ROOT, `${repoPaths.rel('github')}`, 'actions', 'build-macos', 'action.yml'),
		'utf8'
	)
);
/** Counts the reads of one secret in the workflow and of its input in the action. */
function secretReads(secret) {
	return {
		workflow:
			withoutFullLineComments(pipeline.file(MACOS_BOX)).match(
				new RegExp(`secrets\\.${secret}\\b`, 'g')
			) ?? [],
		action: MACOS_BUILD_ACTION.match(new RegExp(`inputs\\.${secret.toLowerCase()}\\b`, 'g')) ?? []
	};
}
const privateKeyReads = secretReads('SPARKLE_ED_PRIVATE_KEY');
check(
	privateKeyReads.workflow.length === 1 &&
		MACOS_BUILD_CALL.split('\n').includes(
			'          sparkle_ed_private_key: ${{ secrets.SPARKLE_ED_PRIVATE_KEY }}'
		) &&
		privateKeyReads.action.length === 1 &&
		/inputs\.sparkle_ed_private_key\b/.test(
			pipeline.step(packageJob, 'Sign declared archives with Sparkle EdDSA key')
		),
	`only "Sign declared archives with Sparkle EdDSA key" may read the Sparkle private key, found ${privateKeyReads.workflow.length} workflow and ${privateKeyReads.action.length} action read(s)`
);
// The code-signing .p12 and its password reach the one step that signs the
// bundle: the build. An ad hoc release must say so on the run, because every
// installed copy then loses its TCC and Login Items grants at the update.
for (const secret of ['MACOS_SIGNING_CERTIFICATE_BASE64', 'MACOS_SIGNING_CERTIFICATE_PASSWORD']) {
	const reads = secretReads(secret);
	const input = secret.toLowerCase();
	check(
		reads.workflow.length === 1 &&
			MACOS_BUILD_CALL.split('\n').includes(`          ${input}: \${{ secrets.${secret} }}`) &&
			reads.action.length === 1 &&
			packageBuild.split('\n').includes(`          ${secret}: \${{ inputs.${input} }}`),
		`(stable-signing-identity) only "Build Ergoptia.app" may read ${secret}, found ${reads.workflow.length} workflow and ${reads.action.length} action read(s)`
	);
}
check(
	/if \[ "\$ERGOPTI_RELEASE" = true \] && \[ -z "\$MACOS_SIGNING_CERTIFICATE_BASE64" \]; then\s*echo "::error[^\n]*\n\s*exit 1\n\s*fi[\s\S]*?build_macos_app\.sh/.test(
		packageBuild
	),
	'(stable-signing-identity) an ad hoc release build must be refused before build_macos_app.sh runs'
);
// The judge is the gate itself: it must run the verdict script on the installed
// app for this leg's scenario, and neither skip nor forgive a red verdict.
// One lot judges each of its scenarios in turn, inside one installed-app step.
const judge = pipeline.step(launch, 'Install, launch and judge every scenario of the lot');
check(
	pipeline.stepField(judge, 'if') === macRole.condition('launch') &&
		pipeline.stepField(judge, 'continue-on-error') === null,
	'(symlinked-config-dir) the launch verdict step must set neither if nor continue-on-error'
);
check(
	launch.includes(
		'MACOS_STAGE_SCENARIO: ${{ fromJSON(needs.package-macos.outputs.testbuild_metadata)[matrix.lot].scenario }}'
	),
	'the installed-app judge scenario must come from the complete adjacent Build metadata'
);
const JUDGE_RUN =
	/^ {12}python3 tools\/diagnostics\/macos_launch_gate\.py \/Applications\/Ergoptia\.app \\\n {16}"\$output" "\$scenario" --seed-tag "\$SEED_TAG"\n/m;
const LOT_SCENARIOS = /^ {10}read -r -a scenarios <<< "\$\{MACOS_STAGE_SCENARIO\/\/__\/ \}"$/m;
check(
	JUDGE_RUN.test(judge) && LOT_SCENARIOS.test(judge),
	'(symlinked-config-dir) the launch verdict step must run macos_launch_gate.py on the installed app for every scenario of its lot'
);
check(
	!fs.existsSync(
		path.join(ROOT, `${repoPaths.rel('github')}`, 'workflows', 'macos-launch-gate.yml')
	),
	'macos-launch-gate.yml was inlined as the launch job; a second copy of the gate must not come back'
);

// The independent observation runs even when the preceding archive cohort is red.
// Constructed transcripts exercise admission only; real SDK execution remains macOS-only.
{
	const assert = require('node:assert/strict');
	const os = require('node:os');
	const { execFileSync } = require('node:child_process');
	const sdk = require('../diagnostics/sdk_permission_xctest_evidence.cjs');
	const mac = pipeline.file(MACOS_BOX);
	const stepName = 'Observe the actual no-prompt SDK permission API independently';
	const method = 'testActualNoPromptPermissionAPIOnlyPublishesRetiredMetadata';
	const name = `-[ErgoptiPlusTests.OwnedAutomationQueryWorkerTests ${method}]`;
	const marker =
		'SDK_PERMISSION_OBSERVATION caller=native-test-product target=shortcuts-events' +
		' event_class=core event_id=getd ask_user=0 nonce=19 osstatus=';
	function admitted(text) {
		const jobs = [...text.matchAll(/^  e2e-hs:\n[\s\S]*?(?=^  [A-Za-z][\w-]*:|(?![\s\S]))/gm)];
		if (jobs.length !== 1) return false;
		const steps = [
			...jobs[0][0].matchAll(
				/^      - name: Observe the actual no-prompt SDK permission API independently\n[\s\S]*?(?=^      - |(?![\s\S]))/gm
			)
		];
		if (steps.length !== 1) return false;
		const step = steps[0][0],
			job = jobs[0][0];
		const required = [
			'        if: ' + macRole.condition('item36-native', '${{ !cancelled() }}'),
			'        shell: bash',
			'          set -euo pipefail',
			`          node ${repoPaths.rel('tools.test')}/test-macos-swift-launcher-ci.cjs`,
			'          transcript="$evidence/sdk-permission-xctest.log"',
			'          source_receipt="$evidence/sdk-permission-source.json"',
			`          node ${repoPaths.rel('tools')}/diagnostics/sdk_permission_xctest_evidence.cjs begin "$GITHUB_SHA" "$source_receipt"`,
			`          script -q /dev/null swift test --package-path ${repoPaths.rel('ergoptia.macos')}/launcher \\`,
			'            --scratch-path "$RUNNER_TEMP/swift-launcher-ci" \\',
			'            --filter \'OwnedAutomationQueryWorkerTests.testActualNoPromptPermissionAPIOnlyPublishesRetiredMetadata\' 2>&1 | tee "$transcript"',
			'          sdk_statuses=("${PIPESTATUS[@]}")',
			`          node ${repoPaths.rel('tools')}/diagnostics/sdk_permission_xctest_evidence.cjs judge "$transcript" "\${sdk_statuses[0]}" "\${sdk_statuses[1]}" "$GITHUB_SHA" "$source_receipt" "$evidence/sdk-permission-verdict.json"`,
			'        timeout-minutes: 3'
		];
		if (required.some((line) => step.split('\n').filter((actual) => actual === line).length !== 1))
			return false;
		if (
			/continue-on-error|XCTSkip|--skip|\|\| true|ERGOPTI_BREW_ALLOW|--permission-observation-only/.test(
				step
			)
		)
			return false;
		const prior = job.indexOf(
			'      - name: Qualify scoped item 36 native archive XCTest controls\n'
		);
		const capture = job.indexOf('      - name: Retain scoped item 36 native diagnostics\n');
		return (
			prior >= 0 &&
			prior < steps[0].index &&
			capture > steps[0].index &&
			job.includes('${{ runner.temp }}/swift-launcher-evidence/sdk-permission-*.json') &&
			job.includes('${{ runner.temp }}/swift-launcher-evidence/sdk-permission-xctest.log')
		);
	}
	check(
		admitted(mac),
		'the fixed SDK case needs independent !cancelled() enrollment, owned statuses and retained source/verdict/log'
	);
	for (const [before, after] of [
		['if: ' + macRole.condition('item36-native', '${{ !cancelled() }}'), 'if: success()'],
		['sdk_permission_xctest_evidence.cjs begin', 'sdk_permission_xctest_evidence.cjs omitted'],
		['sdk_permission_xctest_evidence.cjs judge', 'sdk_permission_xctest_evidence.cjs omitted'],
		['sdk_statuses=("${PIPESTATUS[@]}")', 'sdk_statuses=(0 0)'],
		[
			"--filter 'OwnedAutomationQueryWorkerTests.testActualNoPromptPermissionAPIOnlyPublishesRetiredMetadata'",
			"--filter 'OwnedAutomationQueryWorkerTests'"
		],
		['sdk-permission-*.json', 'omitted.json']
	]) {
		const start = mac.indexOf(`      - name: ${stepName}\n`);
		const end = mac.indexOf('      - name: Retain scoped item 36 native diagnostics\n', start);
		const owned = mac.slice(start, end);
		const mutated =
			before === 'sdk-permission-*.json'
				? mac.replace(before, after)
				: mac.slice(0, start) + owned.replace(before, after) + mac.slice(end);
		check(
			mutated !== mac,
			`SDK independent enrollment mutation must target actual source: ${before}`
		);
		check(!admitted(mutated), `SDK independent enrollment omission must refuse: ${before}`);
	}
	const summary = ' Executed 1 test, with 0 failures (0 unexpected) in 0.001 seconds';
	const transcript = (code) =>
		[
			"Test Suite 'Selected tests' started at 2026-10-09 00:00:00.",
			"Test Suite 'ErgoptiPlusPackageTests.xctest' started at 2026-10-09 00:00:00.",
			"Test Suite 'OwnedAutomationQueryWorkerTests' started at 2026-10-09 00:00:00.",
			`Test Case '${name}' started.`,
			marker + code,
			`Test Case '${name}' passed (0.001 seconds).`,
			"Test Suite 'OwnedAutomationQueryWorkerTests' passed at 2026-10-09 00:00:01.",
			summary,
			"Test Suite 'ErgoptiPlusPackageTests.xctest' passed at 2026-10-09 00:00:01.",
			summary,
			"Test Suite 'Selected tests' passed at 2026-10-09 00:00:01.",
			summary
		].join('\n') + '\n';
	const valid = transcript('-1744');
	for (const code of ['0', '-600', '-1743', '-1744', '-2147483648', '2147483647']) {
		const observed = sdk.evaluate(transcript(code), 0, 0);
		assert.equal(observed.complete, true);
		assert.equal(observed.osstatus, Number(code));
		assert.equal(observed.catalogue_qualified, false);
		assert.equal(observed.signed_application_qualified, false);
		assert.equal(observed.osascript_principal_qualified, false);
	}
	const badTranscripts = [
		'',
		valid.replace(marker + '-1744\n', ''),
		valid.replace(marker + '-1744', marker + '-1744\n' + marker + '-1744'),
		marker + '-1744\n' + valid.replace(marker + '-1744\n', ''),
		valid.replace('caller=native-test-product', 'caller=signed-application'),
		valid.replace('ask_user=0', 'ask_user=1'),
		valid.replace(`Test Case '${name}' passed`, `Test Case '${name}' skipped`),
		valid.replace(`Test Case '${name}' passed`, `Test Case '${name}' failed`),
		valid.replaceAll('Executed 1 test', 'Executed 0 tests'),
		valid.replaceAll(method, 'testConstructedPacket'),
		valid.replace("Test Suite 'Selected tests' passed at 2026-10-09 00:00:01.\n" + summary, ''),
		valid + marker + '-1744\n'
	];
	// The original native case passed, but its sole marker arrived after the suite terminal.
	// Keep that observed order refused even when neither process nor capture failed.
	badTranscripts.push(valid.replace(marker + '-1744\n', '') + marker + '-600\n');
	for (const code of ['-0', '01', '+1', '1.0', 'true', '2147483648', '-2147483649', '-1744 extra'])
		badTranscripts.push(transcript(code));
	for (const bad of badTranscripts) assert.equal(sdk.evaluate(bad, 0, 0).complete, false);
	assert.equal(sdk.evaluate(valid, 1, 0).complete, false);
	assert.equal(sdk.evaluate(valid, 0, 1).complete, false);
	for (const invalid of ['-1', '256', '00', 'SIGTERM'])
		assert.throws(() => sdk.evaluate(valid, invalid, 0));
	const testRelative = `${repoPaths.rel('ergoptia.macos')}/launcher/Tests/ErgoptiPlusTests/OwnedAutomationQueryWorkerTests.swift`;
	const workerRelative = `${repoPaths.rel('ergoptia.macos')}/launcher/Sources/ErgoptiPlus/OwnedAutomationQueryWorker.swift`;
	const test = fs.readFileSync(path.join(ROOT, testRelative), 'utf8');
	const worker = fs.readFileSync(path.join(ROOT, workerRelative), 'utf8');
	sdk.validateNativeSources(test, worker);
	for (const [before, after] of [
		['session.markers == ["Q1 HELD", data, "Q1 RETIRED 0"]', 'true'],
		['session.process.terminationReason == .exit', 'true'],
		['session.stderr.isEmpty, session.decoder.buffered.isEmpty', 'true'],
		[
			'operation: OwnedAutomationQueryWorker.permissionObservationOperation',
			'operation: "fixture"'
		],
		['guard packet["observation"] as? String == "native-returned"', 'guard true'],
		['let code = try XCTUnwrap(Int32(exactly: status.int64Value))', 'let code: Int32 = -1744'],
		[
			'try FileHandle.standardError.write(contentsOf: Data(observation.utf8))',
			'print(observation)'
		],
		['FileHandle.standardError.write', 'FileHandle.standardOutput.write'],
		['nonce=19 osstatus=\\(code)\\n"', 'nonce=19 osstatus=\\(code)"']
	])
		assert.throws(() => sdk.validateNativeSources(test.replace(before, after), worker));
	assert.throws(() =>
		sdk.validateNativeSources(
			test,
			worker.replace(
				'AEDeterminePermissionToAutomateTarget(&target, kAECoreSuite, kAEGetData, false)',
				'OSStatus(-1744)'
			)
		)
	);
	assert.throws(() =>
		sdk.validateNativeSources(
			test,
			worker.replace(
				'AEDeterminePermissionToAutomateTarget(&target, kAECoreSuite, kAEGetData, false)',
				'AEDeterminePermissionToAutomateTarget(&target, kAECoreSuite, kAEGetData, true)'
			)
		)
	);
	const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-sdk-evidence-'));
	try {
		const git = (args) =>
			execFileSync('git', args, {
				cwd: temporary,
				encoding: 'utf8',
				stdio: ['ignore', 'pipe', 'pipe']
			});
		const paths = [
			testRelative,
			workerRelative,
			`${repoPaths.rel('github.workflows')}/ci-macos.yml`,
			`${repoPaths.rel('tools.test')}/test-macos-swift-launcher-ci.cjs`,
			`${repoPaths.rel('tools.test')}/test-macos-native-selectors.cjs`,
			`${repoPaths.rel('tools')}/diagnostics/sdk_permission_xctest_evidence.cjs`,
			...[
				'ReleaseArchiveStagingTests',
				'SparkleArchiveUpdateAcceptanceTests',
				'HomebrewArchiveAcceptanceTests'
			].map(
				(suite) =>
					`${repoPaths.rel('ergoptia.macos')}/launcher/Tests/ErgoptiPlusTests/${suite}.swift`
			)
		];
		for (const relative of paths) {
			const destination = path.join(temporary, relative);
			fs.mkdirSync(path.dirname(destination), { recursive: true });
			fs.copyFileSync(path.join(ROOT, relative), destination);
		}
		git(['init', '-q']);
		git(['add', '--', ...paths]);
		git([
			'-c',
			'user.name=SDK evidence fixture',
			'-c',
			'user.email=sdk-fixture@example.invalid',
			'commit',
			'-qm',
			'Independent source receipt fixture'
		]);
		const candidate = git(['rev-parse', 'HEAD']).trim();
		const receipt = sdk.sourceReceipt(temporary, candidate);
		assert.equal(sdk.judge(temporary, candidate, receipt, valid, 0, 0).complete, true);
		const forged = JSON.parse(JSON.stringify(receipt));
		forged.scope = 'signed-application';
		assert.throws(() => sdk.judge(temporary, candidate, forged, valid, 0, 0));
		forged.scope = receipt.scope;
		forged.run = { id: '0', attempt: '0' };
		assert.throws(() => sdk.judge(temporary, candidate, forged, valid, 0, 0));
		assert.throws(() => sdk.judge(temporary, candidate, {}, valid, 0, 0));
		fs.appendFileSync(path.join(temporary, workerRelative), '\n// changed after begin\n');
		assert.throws(() => sdk.judge(temporary, candidate, receipt, valid, 0, 0));
		fs.writeFileSync(path.join(temporary, workerRelative), worker);
		fs.writeFileSync(path.join(temporary, 'capture'), valid);
		if (canRunSymlinkCase('SDK evidence reader refuses a symlinked capture')) {
			const alias = path.join(temporary, 'capture-alias');
			fs.symlinkSync('capture', alias);
			assert.throws(() => sdk.readBoundedRegular(alias, 16777216));
		}
		assert.throws(() => sdk.readBoundedRegular(path.join(temporary, 'capture'), 1));
		fs.writeFileSync(path.join(temporary, 'bad-utf8'), Buffer.from([0xff]));
		assert.throws(() => sdk.readBoundedRegular(path.join(temporary, 'bad-utf8'), 1));
	} finally {
		fs.rmSync(temporary, { recursive: true, force: true });
	}
	console.log(
		'[OK] Independent SDK enrollment, fixed metadata grammar, native-retirement source inverses and clean source receipts; no native API execution in portable controls.'
	);
}

if (failures.length > 0) {
	console.error('[FAIL] macOS Swift launcher CI coverage:');
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exit(1);
}

console.log(
	'[OK] macOS CI requires a completed XCTest summary before the app build, and every OS lane gates the release success-only.'
);
