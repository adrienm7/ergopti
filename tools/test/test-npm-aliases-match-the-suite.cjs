// tools/test/test-npm-aliases-match-the-suite.cjs

/**
 * ==============================================================================
 * MODULE: npm Alias ⇄ Suite Entry Parity
 * DESCRIPTION:
 * The JS validation suite invokes every gate by PATH (`{tools.test}/test-*.cjs`),
 * and package.json separately declares a named alias for some of them so one
 * check can be run by hand. Nothing kept the two lists in step, and the two
 * directions turned out to matter very differently.
 *
 * ONE DIRECTION IS A BUG, THE OTHER IS A CONVENTION NOBODY HELD.
 *
 * An alias naming a gate the suite does NOT run is a check nobody runs and
 * everybody believes in. Measured on 2026-08-03, there were three:
 * `test:port-compliance`, `test:priority-parity` and `test:manifest-parity` —
 * all three passing, all three run by nothing at all. Port compliance is the gate
 * that validates the 21 ports against contracts.json and every AutoHotkey
 * ADAPTER_ map; it had been dark. They are in the suite now, and this direction
 * is an ASSERTION so no gate can go dark again.
 *
 * The reverse — every suite gate having an alias — was never true: 78 of them had
 * none, and it was held as a ratchet on the grounds that writing the 78 lines
 * would be churn. That reasoning had one flaw: the churn was a one-off and the
 * cost was recurring. A gate with no alias cannot be run alone, so the first
 * thing anyone does when it fails is re-run all 141 — which is how a two-second
 * check turns into a two-minute one, every time, forever.
 *
 * The 78 were written on 2026-08-03 and the baseline is now ZERO, which makes
 * this half an ASSERTION as well. Adding a gate means adding its alias in the
 * same commit; the name is not a judgement call, it is `test-foo.cjs` →
 * `test:foo`. A naming decision is precisely what got skipped 78 times.
 *
 * The parses are floored: a regex that stopped matching would report zero and
 * pass over nothing.
 * ==============================================================================
 */

'use strict';

const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { matching } = require('../lib/path_pattern.cjs');

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const PKG = path.join(ROOT, 'package.json');

// Aliases that name something the suite is not expected to run: the aggregate
// runners and the developer helper. An entry here is a decision; anything else
// unlisted is a gate going dark.
const NOT_SUITE_ENTRIES = new Set([
	repoPaths.expand('{tools.test}/run-js-suite.cjs'), // the suite itself
	repoPaths.expand('{tools.test}/verify-change.cjs'), // derives which gates a change needs
	// The pre-push hook's verdict store (npm run verdict), a tool rather than a
	// check; the suite runs its own test, test-push-verdict.cjs.
	path.posix.join(repoPaths.rel('tools.test'), 'push-verdict.cjs'),
	// Observes which folders the checks read (npm run record:check-scans), a tool;
	// the suite runs its own test, test-check-scans.cjs.
	path.posix.join(repoPaths.rel('tools.test'), 'record-check-scans.cjs'),
	// Brings the recorded durations up to date from a CI run, a tool; the suite runs
	// its own test, test-unit-durations-update.cjs.
	path.posix.join(repoPaths.rel('tools.test'), 'update-unit-durations.cjs'),
	// The Windows layout-matrix shard's summary table: the CI step runs it after
	// the AHK matrix, it reports results and checks nothing on its own.
	path.posix.join(repoPaths.rel('tools.test'), 'layout-matrix-summary.cjs'),
	// The stress runner repeats whole suites for hours at will; its plan has its
	// own test, test-stress-plan.cjs.
	path.posix.join(repoPaths.rel('tools.test'), 'stress-tests.cjs'),
	// Measures what every check executes, half an hour of work asked for by hand; its
	// own test is test-coverage-measure.cjs.
	path.posix.join(repoPaths.rel('tools.test'), 'coverage', 'measure.cjs'),
	// Searches under Wine for minutes, on demand; its own test is test-find-order-culprit.cjs.
	path.posix.join(repoPaths.rel('tools.test'), 'find-order-culprit.cjs'),
	// Gates of verify-change that take minutes: the build and the walk of the site, and the
	// move of every root. The Common jobs and the drill's workflow run the same checks.
	path.posix.join(repoPaths.rel('tools.test'), 'run-site-gate.cjs'),
	path.posix.join(repoPaths.rel('tools.test'), 'run-rename-drill.cjs'),
	repoPaths.expand('{tools.test}/test-properties.cjs'), // property + mutation pass, run under --full
	// Python suites: verify-change's xkb-python gate and linux-layout.yml run
	// them; the JS suite stays free of a Python dependency.
	repoPaths.expand('{tools.test}/run-xkb-python-tests.cjs'),
	// The resumable parallel AHK suite runner needs AutoHotkey on Windows; the PC
	// agent and the Windows CI lane run it, its own tool test is in the suite.
	repoPaths.expand('{tools.test}/ahk-parallel.cjs'),
	// Native X11/XKB qualification requires its own display and headers;
	// verify-change and the Linux CI lane own that separate native gate.
	repoPaths.expand('{tools.test}/run-linux-xkb-source.cjs'),
	// Actual libuv/curl loopback receipts run under verify-change and Linux CI,
	// independently of the Node-only static registration contract.
	repoPaths.expand('{tools.test}/run-linux-http-stream-receipts.cjs'),
	// Actual GIO/runtime admission has its own planner gate and mandatory Linux lane.
	repoPaths.expand('{tools.test}/run-linux-network-runtime.cjs'),
	// Genuine Nix store/build/runtime has its own mandatory hosted native gate.
	repoPaths.expand('{tools.test}/run-linux-nix-native.cjs'),
	// Native output/public fixtures retain their own mandatory Linux ownership gate.
	repoPaths.expand('{tools.test}/run-linux-managed-http-native.cjs'),
	// Actual archive and source controls have mandatory separate Linux planner/CI gates.
	// Genuine temporary updater fixtures run both ABIs under the existing native owner.
	repoPaths.expand('{tools.test}/run-linux-updater-temp-native.cjs'),
	repoPaths.expand('{tools.test}/run-linux-updater-archive-native.cjs'),
	repoPaths.expand('{tools.test}/run-linux-archive-source-controls.cjs'),
	// Actual owned X11/RandR focus and cleanup run under the native gate.
	repoPaths.expand('{tools.test}/run-linux-window-switch-receipts.cjs'),
	// Real process/file probes run under verify-change and mandatory Linux CI.
	repoPaths.expand('{tools.test}/run-linux-runtime-native.cjs'),
	// The Go twin needs an installed Go toolchain; the Linux network-ai CI shard
	// and verify-change run it, and the suite runs its vacuity gate
	// (test-go-route-plan-gate.cjs) instead.
	repoPaths.expand('{tools.test}/run-go-route-plan.cjs'),
	// The Go relay needs Go with cgo; the Linux network-ai CI shard and
	// verify-change run it, and the suite runs test-go-proxy-relay-gate.cjs.
	repoPaths.expand('{tools.test}/run-go-proxy-relay.cjs'),
	// Actual staged package/kernel admission is mandatory in its planner and CI lane.
	repoPaths.expand('{tools.test}/run-linux-portable-network-native.cjs'),
	// Retained descriptor hashing has its own mandatory actual Linux qualification.
	repoPaths.expand('{tools.test}/run-linux-fd-sha256-native.cjs'),
	// Complete pure Python canvas controls have their own planner and Mac CI gate.
	repoPaths.expand('{tools.test}/run-macos-tooltip-canvas-tests.cjs'),
	// Real-browser render runs separately from the Node-only suite;
	// test-changelog-release-install.cjs runs the same page scripts against
	// a recording DOM inside the suite.
	repoPaths.expand('{tools.test}/browser/changelog-release-install.playwright.cjs'),
	// Real rendering checks literal newlines in the hotstring editor.
	repoPaths.expand('{tools.test}/browser/hotstring-editor-whitespace.playwright.cjs'),
	// Real Chromium and WebKit decline the hotstring editor's confirmations in
	// every way; the shared UI browser lane of Core / js runs it as its own step.
	repoPaths.expand('{tools.test}/browser/hotstring-editor-confirm-cancel.playwright.cjs'),
	// Real Chromium and WebKit use the import dialog with the keyboard; the same
	// browser lane runs it as its own step.
	repoPaths.rel('tools.test', 'browser', 'hotstring-import-dialog.playwright.cjs'),
	// Real Chromium and WebKit check the editor's trigger verdicts, suggestions
	// and conflicts filter in their own step of Core / js.
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-trigger-insight.playwright.cjs'),
	// Real Chromium and WebKit preview and import other expanders' libraries in
	// their own step of Core / js.
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-import.playwright.cjs'),
	// Real Chromium and WebKit fill a new hotstring from the clipboard in their
	// own step of Core / js.
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-clipboard.playwright.cjs'),
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-selection.playwright.cjs'),
	// Real Chromium and WebKit export hotstrings and read the file back in
	// their own step of Core / js.
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-export.playwright.cjs'),
	// Real Chromium and WebKit ask for a backup and read every refusal in their
	// own step of Core / js.
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-backup.playwright.cjs'),
	// Real Chromium and WebKit keep drafts and earlier versions and move through
	// the library in their own step of Core / js.
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-store.playwright.cjs'),
	// Real Chromium and WebKit fire the test zone, mark the non-breaking spaces
	// and drive the list keyboard in their own step of Core / js.
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-test-zone.playwright.cjs'),
	// Real Chromium and WebKit save a conflict turned off or turn the other entry
	// off in their own step of Core / js.
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-turned-off.playwright.cjs'),
	// Real Chromium and WebKit undo and redo library edits in their own step of
	// Core / js.
	repoPaths.rel('tools.test', 'browser', 'hotstring-editor-history.playwright.cjs'),
	// Real rendering checks model drafts during download progress updates.
	repoPaths.expand('{tools.test}/browser/model-browser-draft.playwright.cjs'),
	// Real Chromium drives the unified layout editor page separately in Core / js;
	// test-ci-pipeline-wiring.cjs rejects a missing or redirected browser step.
	repoPaths.expand('{tools.test}/browser/layout-editor.playwright.cjs'),
	// Real Chromium drives the Optimiser tab (workers, an inlined host, storage)
	// in its own step of Core / js; test-ci-pipeline-wiring.cjs pins that step.
	repoPaths.expand('{tools.test}/browser/layout-optimizer.playwright.cjs'),
	// Real Chromium walks the Studio pages with Tab and Shift+Tab in its own step
	// of Core / js; test-ci-pipeline-wiring.cjs pins that step.
	repoPaths.expand('{tools.test}/browser/studio-keyboard.playwright.cjs'),
	// Real Chromium drives the Studio's undo and redo (buttons, keys, names) in
	// its own step of Core / js; test-ci-pipeline-wiring.cjs pins that step.
	repoPaths.expand('{tools.test}/browser/studio-history.playwright.cjs'),
	// Real Chromium types in the Studio's « Essayer » tab (keys, dead keys, AltGr,
	// layout=) in its own step of Core / js; test-ci-pipeline-wiring.cjs pins it.
	repoPaths.expand('{tools.test}/browser/studio-try.playwright.cjs'),
	// Real Chromium types in the typing trainer (emulated keys, strict errors,
	// results) in its own step of Core / js; test-ci-pipeline-wiring.cjs pins it.
	path.posix.join(repoPaths.rel('ergotype'), 'tests', 'web', 'e2e', 'ergotype.playwright.cjs'),
	// Real Chromium scans and walks the app's own WebView windows with a fake host
	// in its own step of Core / js; test-ci-pipeline-wiring.cjs pins that step.
	repoPaths.expand('{tools.test}/browser/app-windows-accessibility.playwright.cjs'),
	// Real Chromium renders the app windows in each reading font and spacing in
	// its own step of Core / js; test-ci-pipeline-wiring.cjs pins that step.
	repoPaths.expand('{tools.test}/browser/app-windows-reading.playwright.cjs'),
	// Real Chromium narrows, zooms and spaces every app window and fixture state
	// (WCAG 1.4.4, 1.4.10, 1.4.12) in its own step of Core / js.
	repoPaths.expand('{tools.test}/browser/app-windows-zoom.playwright.cjs'),
	// Real Chromium measures where things stand in every app window (a step of
	// the shared UI browser lane) and site page (a job per language).
	repoPaths.rel('tools.test', 'browser', 'visual-geometry.playwright.cjs'),
	// Real screen readers (NVDA, VoiceOver, Orca) read the site, the Studio and
	// the app windows in their own workflow, accessibility.yml; its tree reader
	// runs there first, and the phrase judge is in the suite.
	repoPaths.expand('{tools.test}/screen-reader/run.cjs'),
	// Real Chromium checks delayed host initialization of the prompt editor; the
	// shared UI browser lane of Core / js runs it as its own step.
	repoPaths.expand('{tools.test}/browser/prompt-editor-initialization.playwright.cjs'),
	// Real Chromium drives the anti-sleep library page's « Ajouter » and its
	// failure lines; the shared UI browser lane of Core / js runs it as its own step.
	repoPaths.expand('{tools.test}/browser/keep-awake-library-add.playwright.cjs'),
	// Real Chromium checks multiline values in the personal information editor;
	// the shared UI browser lane of Core / js runs it as its own step.
	repoPaths.expand('{tools.test}/browser/personal-info-editor.playwright.cjs'),
	// Real Chromium records and composes shortcuts in the sequence editor; the
	// shared UI browser lane of Core / js runs it as its own step.
	path.posix.join(
		repoPaths.rel('tools.test'),
		'browser',
		'shortcut-sequences-editor.playwright.cjs'
	),
	// Real Chromium sets and tries the home row modifiers in their window; the
	// shared UI browser lane of Core / js runs it as its own step.
	path.posix.join(repoPaths.rel('tools.test'), 'browser', 'home-row.playwright.cjs'),
	// Real Chromium chooses, presses and changes keys in the keyboards editor; the
	// shared UI browser lane of Core / js runs it as its own step.
	path.posix.join(repoPaths.rel('tools.test'), 'browser', 'keyboards-editor.playwright.cjs'),
	// Real Chromium searches, moves and picks in the emoji picker; the shared UI
	// browser lane of Core / js runs it as its own step.
	repoPaths.rel('tools.test', 'browser', 'emoji-picker.playwright.cjs'),
	// Real Chromium drives the field report window's progress, end of run and
	// actions; the shared UI browser lane of Core / js runs it as its own step.
	repoPaths.expand('{tools.test}/browser/field-report-window.playwright.cjs'),
	// Real Chromium drives the user workflows editor's reorder, save check, run
	// highlight, import stamp and delete; the shared UI browser lane of Core / js
	// runs it as its own step.
	repoPaths.expand('{tools.test}/browser/user-workflows-window.playwright.cjs'),
	// Real Chromium reads the typing metrics cards' painted colours; the shared
	// UI browser lane of Core / js runs it as its own step.
	repoPaths.expand('{tools.test}/browser/metrics-card-colours.playwright.cjs'),
	repoPaths.rel('tools.test', 'browser', 'metrics-live-appearance.playwright.cjs'),
	repoPaths.rel('tools.test', 'browser', 'social-preview.playwright.cjs'),
	// A manual launcher that serves the fake corporate network until stdin
	// closes; test-fake-network.cjs runs the library it starts inside the suite.
	repoPaths.expand('{tools.test}/fake-network.cjs')
]);

// Gates the suite runs with no npm alias. Zero since 2026-08-03, when the last
// 78 were written — so this is an assertion, not a ratchet, and it must stay at
// zero. Never raise it to make a change pass: add the alias.
const BASELINE_ALIASLESS = 0;

const errors = [];

const inventory = loadInventory(ROOT);
const scripts = JSON.parse(fs.readFileSync(PKG, 'utf8')).scripts || {};

// Canonical inventory includes the platform-specific entries hosted CI executes.
const suitePaths = new Set(
	inventory.checks
		.filter((check) => ['node', '$NODE_EXECUTABLE'].includes(check.cmd))
		.map((check) => check.args[0])
		.filter((file) => matching`^{tools.test}/[^']+\.cjs$`.test(file))
);
if (suitePaths.size < 50) {
	errors.push(
		`parsed ${suitePaths.size} gate path(s) out of the canonical feature inventory — expected at least 50. ` +
			'The parser drifted, and a parity check over nothing passes forever.'
	);
}

// Every npm script whose command is a single node invocation of a {tools.test} file.
const aliasPaths = new Map();
for (const [name, cmd] of Object.entries(scripts)) {
	const m = String(cmd).match(matching`^node \./({tools.test}/[^\s]+\.cjs)$`);
	if (m) aliasPaths.set(m[1], name);
}
if (aliasPaths.size < 20) {
	errors.push(
		`parsed ${aliasPaths.size} single-gate npm alias(es) — expected at least 20; the parser drifted`
	);
}

// ==================================================
// ==================================================
// ======= 1/ No Alias May Name A Dark Gate =========
// ==================================================
// ==================================================

const dark = [];
for (const [p, name] of aliasPaths) {
	if (suitePaths.has(p) || NOT_SUITE_ENTRIES.has(p)) continue;
	dark.push(
		fs.existsSync(path.join(ROOT, p))
			? `${name} → ${p} (the file exists and passes, and nothing runs it)`
			: `${name} → ${p} (the file does not exist)`
	);
}
if (dark.length > 0) {
	errors.push(
		`${dark.length} npm alias(es) name a gate the suite does not run — a check nobody runs and ` +
			'everybody believes in. Add it to its feature inventory, or to NOT_SUITE_ENTRIES with a reason:\n' +
			dark.map((s) => `      · ${s}`).join('\n')
	);
}

// ==================================================
// ==================================================
// ======= 2/ Every Suite Gate Has An Alias =========
// ==================================================
// ==================================================

const aliasless = [...suitePaths].filter((p) => !aliasPaths.has(p));
if (aliasless.length > BASELINE_ALIASLESS) {
	errors.push(
		`${aliasless.length} gate(s) the suite runs have no npm alias (allowed: ${BASELINE_ALIASLESS}). ` +
			'A gate with no alias cannot be run alone, so the first thing anyone does when it fails is ' +
			're-run all ' +
			suitePaths.size +
			' — a two-second check becomes a two-minute one, every ' +
			repoPaths.expand(
				'time. The name is mechanical, not a decision: {tools.test}/test-foo.cjs → "test:foo": '
			) +
			repoPaths.expand('"node ./{tools.test}/test-foo.cjs".\n') +
			aliasless
				.map((p) => `      · ${p} → "test:${path.basename(p, '.cjs').replace(/^test-/, '')}"`)
				.join('\n')
	);
}

// ==================================================
// ==================================================
// ======= 3/ Report ================================
// ==================================================
// ==================================================

if (errors.length > 0) {
	console.error('\x1b[31m[FAIL] npm aliases and the JS suite disagree:\x1b[0m');
	for (const e of errors) console.error(`  - ${e}`);
	process.exit(1);
}

console.log(
	`\x1b[32m[OK] no npm alias names a gate the suite skips; ${aliasless.length}/${suitePaths.size} suite ` +
		`gate(s) still have no alias (baseline ${BASELINE_ALIASLESS}).\x1b[0m`
);
