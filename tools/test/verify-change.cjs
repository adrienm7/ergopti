// tools/test/verify-change.cjs

/**
 * ==============================================================================
 * MODULE: Change-Scoped Verification Gate
 * DESCRIPTION:
 * Looks at what actually changed in the working tree (or in a commit range) and
 * runs exactly the gates that can catch a regression in those files, instead of
 * leaving the choice to whoever is in a hurry.
 *
 * FEATURES & RATIONALE:
 * 1. The AHK runner and the JS gate cover DISJOINT ground. A fully green
 *    3380/3380 AHK suite shipped a broken cross-driver port map, because port
 *    compliance lives in the JS gate and the AHK runner knows nothing about it.
 *    Mapping file -> gate is what removes that guesswork.
 * 2. Two static pre-checks run first because they are instant and because the
 *    failures they catch are SILENT: an unregistered test file never runs, and a
 *    source-scanning test that names a function which does not exist asserts
 *    nothing while still reporting "ok".
 * 3. Advisory by default about scope, strict about outcome: it prints the plan
 *    it derived, then exits non-zero if any selected gate fails.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const {
	rel: repoRel,
	expand: repoExpand,
	ids: REPO_IDS,
	MANIFEST_REL,
	resolveIds
} = require('#paths');

const { execFileSync, spawn, spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { requireCiEquivalentHost } = require('./lib/host-toolchain.cjs');
const { ADDRESS_VARIABLE, hostJobs, startSlotServer } = require('./lib/job-slots.cjs');
const { moduleOf, redModulesOfLog, runLuaShards } = require('./lib/lua-shards.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const { validateAhkSuiteManifest } = require('./validate-ahk-suite-manifest.cjs');
// The shared tree's tests folder, spelled once for the gate selectors below.
const SHARED_TESTS = repoExpand('{ergoptia}/_shared/tests/');
const { validateAhkE2eManifest } = require('./validate-ahk-e2e-manifest.cjs');
const { includeClosure } = require('./test-ahk-test-coverage.cjs');
const { PRETTIER_EXTENSIONS } = require('../lint/format.cjs');
const Features = require('./lib/change-features.cjs');
const Verdict = require('./lib/change-verdict.cjs');
const Impact = require('../ci/change-impact.cjs');
const { missingPrerequisites } = require('./lib/host-prerequisites.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
const commitScopes = require('../lib/commit-scopes.cjs');

const REPO_ROOT = path.resolve(__dirname, '..', '..');

// Candidate install locations for the AHK v2 interpreter, in preference order.
// Absent on CI and on non-Windows checkouts, where the AHK gates are skipped
// rather than failed — a missing interpreter is not a regression.
const AHK_CANDIDATES = [
	'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey64.exe',
	'C:\\Program Files\\AutoHotkey\\AutoHotkey64.exe',
	'C:\\Program Files (x86)\\AutoHotkey\\v2\\AutoHotkey64.exe'
];

// ==================================================
// ==================================================
// ======= 1/ Discovering the changed files =========
// ==================================================
// ==================================================

/**
 * Returns the repo-relative paths this run should reason about.
 * With no argument: everything uncommitted (staged, unstaged and untracked).
 * With a range like "origin/dev..HEAD": every file that range touches.
 * @param {string|null} range - Optional git range.
 * @param {string} repoRoot - Checkout root, injectable for isolated fixtures.
 * @returns {string[]} Repo-relative POSIX-style paths.
 */
function changedFiles(range, repoRoot = REPO_ROOT) {
	// Disabling rename detection in a diff retains the removed driver's path
	// as well as the destination. Porcelain status reports both as NUL records.
	const args = range
		? ['diff', '--name-only', '--no-renames', '-z', '--end-of-options', range, '--']
		: ['status', '--porcelain=v1', '-z', '--untracked-files=all'];
	// A folder move lists thousands of paths, past child_process's stdout
	// ceiling: the inventory reader streams them through a private file.
	const records = gitPaths(repoRoot, args);
	return parseChangedPaths(records.length ? `${records.join('\0')}\0` : '', !range);
}

/**
 * Decodes Git's machine format without trimming or unquoting real filenames.
 * @param {string} output - NUL-delimited Git output.
 * @param {boolean} status - Whether records contain porcelain status fields.
 * @returns {string[]} Exact repo-relative paths, including both rename endpoints.
 */
function parseChangedPaths(output, status) {
	if (output === '') return [];
	if (!output.endsWith('\0'))
		throw new Error('Git changed-path stream is missing its terminal NUL');
	const records = output.slice(0, -1).split('\0');
	const files = [];
	for (let index = 0; index < records.length; index += 1) {
		const record = records[index];
		if (!record) throw new Error('Git changed-path stream contains an empty path');
		if (!status) {
			files.push(record);
			continue;
		}
		if (record.length <= 3 || !/^[ MADRCU?!T]{2} /.test(record))
			throw new Error('Git status record is missing its status or path');
		files.push(record.slice(3));
		if (/[RC]/.test(record.slice(0, 2))) {
			const original = records[++index];
			if (!original) throw new Error('Git rename/copy record is missing its original path');
			files.push(original);
		}
	}
	return [...new Set(files)];
}

// ==================================================
// ==================================================
// ======= 2/ Silent-failure pre-checks =============
// ==================================================
// ==================================================

/**
 * A test file that run_all.ahk does not #Include never executes, so the suite
 * reports a pass that proves nothing about the fix it was written for.
 * @param {string[]} files - Changed repo-relative paths.
 * @param {string} repoRoot - Checkout root, injectable for isolated fixtures.
 * @returns {string[]} Human-readable problems.
 */
function checkTestsAreRegistered(files, repoRoot = REPO_ROOT) {
	const runner = path.join(repoRoot, repoExpand('{ergoptia}/windows/tests/run_all.ahk'));
	if (!fs.existsSync(runner)) return [];
	const closure = [...includeClosure(runner)];
	const reachable = new Set(closure.map((file) => file.toLowerCase()));
	// A startup/ harness runs as a child process of a reachable test, never as an
	// include (it must see the state before the runner's own includes): a code
	// line of that test naming startup\<file> registers it, a comment does not.
	let launchLines = null;
	const launched = (relative) => {
		if (!launchLines)
			launchLines = closure.flatMap((file) =>
				fs
					.readFileSync(file, 'utf8')
					.split('\n')
					.filter((line) => !/^\s*;/.test(line))
					.map((line) => line.replace(/\\/g, '/').toLowerCase())
			);
		const needle = relative.toLowerCase();
		return launchLines.some((line) => line.includes(needle));
	};
	const problems = [];
	for (const f of files) {
		const m = f.match(/^apps\/ergoptia\/windows\/tests\/((?:meta|unit|startup)\/.+\.ahk)$/i);
		if (!m) continue;
		const absolute = path.resolve(repoRoot, f).replace(/\\/g, '/');
		if (!fs.existsSync(absolute)) continue;
		if (!reachable.has(absolute.toLowerCase()) && !(/^startup\//i.test(m[1]) && launched(m[1]))) {
			problems.push(
				`${f} is not #Include'd by tests/run_all.ahk — it will never run, and the suite will pass without it`
			);
		}
	}
	return problems;
}

/**
 * Finds a braced AHK function definition without assuming that its parameter
 * list fits on one line. The scanner deliberately balances nested parentheses
 * and ignores strings/comments: defaults such as `Map("key", Value())` must not
 * truncate the signature, while a column-zero call site must not count as a
 * definition.
 * @param {string} source - One or more AHK source files.
 * @param {string} name - Exact function name to find.
 * @returns {boolean} Whether a matching definition exists.
 */
function hasAhkFunctionDefinition(source, name) {
	const escapedName = name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	const candidates = source.matchAll(new RegExp(`^[ \\t]*${escapedName}[ \\t]*\\(`, 'gm'));

	for (const candidate of candidates) {
		let lexicalIndex = 0;
		let candidateStringQuote = '';
		let candidateInLineComment = false;
		let candidateInBlockComment = false;
		while (lexicalIndex < candidate.index) {
			const char = source[lexicalIndex];
			const next = source[lexicalIndex + 1] || '';
			if (candidateInLineComment) {
				if (char === '\n') candidateInLineComment = false;
			} else if (candidateInBlockComment) {
				if (char === '*' && next === '/') {
					candidateInBlockComment = false;
					lexicalIndex += 1;
				}
			} else if (candidateStringQuote) {
				if (char === '`') lexicalIndex += 1;
				else if (char === candidateStringQuote) candidateStringQuote = '';
			} else if (char === ';') candidateInLineComment = true;
			else if (char === '/' && next === '*') {
				candidateInBlockComment = true;
				lexicalIndex += 1;
			} else if (char === '"' || char === "'") candidateStringQuote = char;
			lexicalIndex += 1;
		}
		if (candidateStringQuote || candidateInLineComment || candidateInBlockComment) continue;

		let index = candidate.index + candidate[0].lastIndexOf('(');
		let depth = 0;
		let stringQuote = '';
		let inLineComment = false;
		let inBlockComment = false;
		let closedAt = -1;

		for (; index < source.length; index += 1) {
			const char = source[index];
			const next = source[index + 1] || '';

			if (inLineComment) {
				if (char === '\n') inLineComment = false;
				continue;
			}
			if (inBlockComment) {
				if (char === '*' && next === '/') {
					inBlockComment = false;
					index += 1;
				}
				continue;
			}
			if (stringQuote) {
				if (char === '`') {
					index += 1;
					continue;
				}
				if (char === stringQuote) stringQuote = '';
				continue;
			}

			if (char === ';') {
				inLineComment = true;
				continue;
			}
			if (char === '/' && next === '*') {
				inBlockComment = true;
				index += 1;
				continue;
			}
			if (char === '"' || char === "'") {
				stringQuote = char;
				continue;
			}
			if (char === '(') depth += 1;
			else if (char === ')') {
				depth -= 1;
				if (depth === 0) {
					closedAt = index;
					break;
				}
			}
		}

		if (closedAt < 0) continue;
		index = closedAt + 1;
		while (index < source.length) {
			if (/\s/.test(source[index])) {
				index += 1;
				continue;
			}
			if (source[index] === ';') {
				const newline = source.indexOf('\n', index + 1);
				index = newline < 0 ? source.length : newline + 1;
				continue;
			}
			if (source[index] === '/' && source[index + 1] === '*') {
				const end = source.indexOf('*/', index + 2);
				index = end < 0 ? source.length : end + 2;
				continue;
			}
			break;
		}
		if (source[index] === '{') return true;
	}

	return false;
}

/**
 * _DriverFuncBody returns "" for a name it cannot find, which makes every
 * ABSENCE assertion built on it pass vacuously. AHK v2 makes this worse: a call
 * to a function that does not exist is not a load-time error, so a typo or a
 * half-finished rename produces a green test and no diagnostic anywhere.
 * @param {string[]} files - Changed repo-relative paths.
 * @returns {string[]} Human-readable problems.
 */
function checkScannedSymbolsExist(files) {
	const testFiles = files.filter(
		(f) =>
			/apps\/ergoptia\/windows\/tests\/.*\.ahk$/.test(f) && fs.existsSync(path.join(REPO_ROOT, f))
	);
	if (testFiles.length === 0) return [];

	const driverRoot = path.join(REPO_ROOT, repoRel('ergoptia'), 'windows');
	let driverSource = '';
	const walk = (dir) => {
		for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
			const p = path.join(dir, entry.name);
			const posix = p.replace(/\\/g, '/');
			if (posix.includes('/tests/') || posix.includes('/vendor/') || posix.includes('/_generated/'))
				continue;
			if (entry.isDirectory()) walk(p);
			else if (entry.name.endsWith('.ahk')) driverSource += '\n' + fs.readFileSync(p, 'utf8');
		}
	};
	walk(driverRoot);

	const problems = [];
	for (const f of testFiles) {
		const src = fs.readFileSync(path.join(REPO_ROOT, f), 'utf8');
		for (const m of src.matchAll(/_DriverFuncBody\(\s*"([A-Za-z_][\w]*)"\s*\)/g)) {
			const name = m[1];
			// Match the same definition grammar as _DriverFuncBody, including
			// multiline signatures and nested default expressions.
			const defined = hasAhkFunctionDefinition(driverSource, name);
			if (!defined) {
				problems.push(
					`${f} scans _DriverFuncBody("${name}") but no such function is defined in the driver — the body comes back empty and every absence assertion on it passes vacuously`
				);
			}
		}
	}
	return problems;
}

// ==================================================
// ==================================================
// ======= 3/ Mapping a change to its gates =========
// ==================================================
// ==================================================

/**
 * True for the two `_shared/` sub-trees ADR-006 declares binding on EVERY
 * driver: `core/` holds the port contracts, `tests/` holds the cross-driver
 * corpora the three suites replay. Editing either changes what all three
 * drivers are measured against, so all three suites have to run.
 *
 * Without this, the one file class the architecture calls mandatory everywhere
 * was the only one whose edit selected no driver suite at all — a corpus vector
 * could be changed and land fully "verified" having executed nothing.
 *
 * The layer data belongs here for the same reason: `_shared/layouts/data/` and the
 * physical-key registry are read by the AHK and Lua layer loaders and replayed
 * by every driver's corpus consumer, and no JS gate runs those loaders.
 * @param {string} f Repo-relative path.
 * @returns {boolean} Whether the path is a cross-driver contract.
 */
function isCrossDriverContract(f) {
	return (
		f === repoExpand('{ergoptia}/_shared/core/features.json') ||
		f.startsWith(repoExpand('{ergoptia}/_shared/core/ports/')) ||
		f.startsWith(repoExpand('{ergoptia}/_shared/core/text/data/domain/')) ||
		f.startsWith(repoExpand('{ergoptia}/_shared/settings/data/config_schema/')) ||
		f.startsWith(SHARED_TESTS) ||
		f.startsWith(repoExpand('{ergoptia}/_shared/layouts/data/')) ||
		f === repoExpand('{ergoptia}/_shared/layouts/data/keycodes/physical_keys.json')
	);
}

/**
 * Identifies runtime Lua shared by the macOS and Linux drivers.
 * @param {string} f Repo-relative path, including deleted sources.
 * @returns {boolean} Whether both Lua consumers require verification.
 */
function isSharedLuaSource(f) {
	return f.startsWith(repoExpand('{ergoptia}/_shared/')) && f.endsWith('.lua');
}

/**
 * Shared Lua the drivers execute at run time, as opposed to the shared test
 * harness under _shared/tests/, which no end-to-end run loads.
 * @param {string} f Repo-relative path.
 * @returns {boolean} Whether an end-to-end run exercises it.
 */
function isSharedLuaRuntime(f) {
	return isSharedLuaSource(f) && !f.startsWith(SHARED_TESTS);
}

/**
 * Performance audit prose is historical evidence, not a runtime contract.
 * Driver docs, audit manifests, skills and routed memory stay on their existing gates.
 * @param {string} f Repo-relative path.
 * @returns {boolean} Whether only report conventions apply.
 */
function isPerformanceReport(f) {
	return f.startsWith(repoExpand('{docs}/audits/performance/')) && f.endsWith('.md');
}

/**
 * Every rule states WHY the gate is required, because the non-obvious pairings
 * are the whole point of this file.
 */
/** Identifies portable AHK policy parsed and executed by the Windows driver. */
function isSharedAhkSource(f) {
	return f.startsWith(repoExpand('{ergoptia}/_shared/')) && f.endsWith('.ahk');
}

const RULES = [
	{
		gate: 'format',
		why: 'CI checks actual Prettier/Ruff formatting before suites; formatter self-tests do not validate source files',
		match: (f) => PRETTIER_EXTENSIONS.has(path.extname(f)) || f.endsWith('.py')
	},
	{
		gate: 'ahk-encoding',
		why: 'every .ahk must stay UTF-8 BOM + LF; a stray CRLF or a lost BOM breaks the parser in ways that are hard to read',
		match: (f) => f.endsWith('.ahk')
	},
	{
		gate: 'ahk-loop-capture',
		why: 'AHK loop closures can throw UnsetError that AssertThrows accepts, so a green native suite cannot qualify these callbacks',
		match: (f) => f.endsWith('.ahk')
	},
	{
		gate: 'ahk-suite',
		why: 'the AHK unit + meta suite covers the Windows driver — and replays the shared corpora and port contracts',
		match: (f) =>
			(f.startsWith(repoExpand('{ergoptia}/windows/')) && f.endsWith('.ahk')) ||
			isSharedAhkSource(f) ||
			isCrossDriverContract(f)
	},
	{
		gate: 'ahk-parse',
		// run_all.ahk deliberately excludes the production files that register
		// hotkeys or build menus at top level, so a syntax error in one of them
		// was caught only by the CI compile job. The AHK suite's brace-balance
		// meta test catches the subset that happens to unbalance a brace, and
		// nothing at all catches the rest.
		why: 'a compile parses the WHOLE #Include graph, including the files run_all.ahk cannot include',
		match: (f) =>
			((f.startsWith(repoExpand('{ergoptia}/windows/')) && f.endsWith('.ahk')) ||
				isSharedAhkSource(f)) &&
			!f.includes('/tests/')
	},
	{
		gate: 'ahk-e2e',
		why: 'driver behaviour changed, and the e2e runner exercises the expansion pipeline end to end',
		match: (f) =>
			((f.startsWith(repoExpand('{ergoptia}/windows/')) && f.endsWith('.ahk')) ||
				isSharedAhkSource(f)) &&
			!f.includes('/tests/')
	},
	{
		gate: 'windows-exe-surface',
		// f5a46db32f changed key_state.ahk alone, selected only the AHK gates, and
		// turned this check red in CI: it scans the Windows sources the compiled
		// executable embeds, and the JS suite was not run.
		why: 'the compiled Windows executable embeds these sources; its antivirus surface is held at ceilings',
		match: (f) =>
			f.startsWith(`${Features.APP_ROOT}/windows/`) &&
			!f.includes('/tests/') &&
			/\.(ahk|ps1)$/.test(f)
	},
	{
		gate: 'report-style',
		why: 'historical performance reports require conventions; driver-doc path guards do not inspect this archive',
		match: isPerformanceReport
	},
	{
		gate: 'js',
		why: 'port compliance, single-source, parity and document-consumer checks live here; doc-paths rejects obsolete roots in driver docs only',
		match: (f) =>
			!isPerformanceReport(f) &&
			// Every workflow's contract tests (pipeline wiring, receipts, release) run in test:js.
			(f.startsWith(repoExpand('{github}/workflows/')) ||
				f.includes('/adapters/') ||
				f.includes('_shared/') ||
				f.startsWith(repoExpand('{ergoptia}/macos/launcher/')) ||
				// A .keylayout edit alone changes the registry checksums the drivers verify.
				f.startsWith(repoExpand('{layouts.registry}/')) ||
				f.startsWith(repoExpand('{tools}/')) ||
				f.includes('/locales/') ||
				f.endsWith('.json') ||
				f.endsWith('.toml') ||
				f.endsWith('.js') ||
				f.endsWith('.cjs') ||
				f.endsWith('.svelte') ||
				f.endsWith('.md'))
	},
	{
		gate: 'macos-tooltip-canvas',
		why: 'native canvas and WebView diagnostic ownership and observer controls require their complete pure Python and Lua observer suites',
		match: (f) =>
			f.startsWith(repoExpand('{tools}/diagnostics/macos_tooltip_canvas')) ||
			f.startsWith(repoExpand('{tools}/diagnostics/macos_webview_binding')) ||
			f.startsWith(repoExpand('{tools}/diagnostics/macos_action_picker_pool')) ||
			f.startsWith(repoExpand('{tools}/diagnostics/macos_layout_manager_pool')) ||
			f.startsWith(repoExpand('{tools}/diagnostics/macos_permission_dialog_pool')) ||
			f.startsWith(repoExpand('{tools}/diagnostics/macos_metrics_apps_page')) ||
			// macos_metrics_apps_page.py pins this page's ordered script census and
			// its caller's readiness query; a new script tag must re-run its controls.
			f === repoExpand('{ergoptia}/_shared/ui/metrics_apps/index.html') ||
			f === repoExpand('{ergoptia}/macos/metrics/ui/metrics_apps/init.lua') ||
			f.startsWith(repoExpand('{tools}/diagnostics/macos_webview_raw_delete')) ||
			f === repoExpand('{tools}/diagnostics/macos_owned_process.py') ||
			f === repoExpand('{tools}/test/run-macos-tooltip-canvas-tests.cjs')
	},
	{
		gate: 'xkb-python',
		// The shipped XKB files, the Linux installers and every registry layout's
		// conversion are checked by Python suites no JS or Lua gate runs.
		why: 'the .keylayout to XKB converter, the Linux installers, the layout registry or the shared keycode table changed',
		match: (f) =>
			f.startsWith(repoExpand('{ergopti.linux}/')) ||
			f.startsWith(repoExpand('{ergopti.linux.xkb_generation}/')) ||
			f.startsWith(repoExpand('{ergopti.linux.xkb_installation}/')) ||
			f.startsWith(repoExpand('{layouts.registry}/')) ||
			f.startsWith(repoExpand('{ergoptia}/_shared/layouts/data/'))
	},
	{
		gate: 'swift-launcher',
		why: 'native launcher code must compile and its process-level XCTest must run on macOS; other hosts report the CI deferral explicitly',
		match: (f) => f.startsWith(repoExpand('{ergoptia}/macos/launcher/'))
	},
	{
		gate: 'hs-e2e',
		// The driver-local branch mirrors ahk-e2e. Its absence is how a keymap
		// change shipped that left the macOS e2e harness red while the unit suite
		// stayed fully green: the two tiers are disjoint, and only CI ran the
		// second one. Excluding tests/ mirrors ahk-e2e — editing the harness
		// itself does not need a behaviour re-run.
		why: 'driver behaviour changed, and the e2e runner exercises the expansion pipeline end to end',
		match: (f) =>
			isSharedLuaRuntime(f) ||
			(f.startsWith(repoExpand('{ergoptia}/macos/')) &&
				f.endsWith('.lua') &&
				!f.includes('/tests/'))
	},
	{
		gate: 'hs',
		why: 'the macOS driver, its shared Lua runtime, or a shared corpus/port contract changed',
		// Markdown under a driver tree is documentation, not driver code: it cannot
		// break a Lua suite, and running one for a README edit trains people to
		// ignore the tool's answer.
		match: (f) =>
			f === repoExpand('{tools}/diagnostics/macos_action_picker_pool_observer.lua') ||
			(f.startsWith(repoExpand('{ergoptia}/macos/')) && !f.endsWith('.md')) ||
			isCrossDriverContract(f) ||
			isSharedLuaSource(f)
	},
	{
		gate: 'linux-e2e',
		// Found by tools/test/test-e2e-gate-symmetry.cjs, not by a bug report: the
		// Linux driver ships tests/e2e/run_e2e.lua and a CI job for it, and had the
		// same missing rule macOS did. Widening the guard to the whole class is
		// what surfaced it.
		why: 'driver behaviour changed, and the e2e runner exercises the expansion pipeline end to end',
		match: (f) =>
			isSharedLuaRuntime(f) ||
			(f.startsWith(repoExpand('{ergoptia}/linux/')) &&
				f.endsWith('.lua') &&
				!f.includes('/tests/'))
	},
	{
		gate: 'linux-xkb-source',
		why: 'physical contextual shortcuts require actual X11 group/keymap receipts; the owned native fixture also guards honest Wayland refusal',
		match: (f) =>
			[
				repoExpand('{ergoptia}/linux/layouts/adapters/xkb_capture.lua'),
				repoExpand('{ergoptia}/linux/layouts/adapters/xkb_source_probe.lua'),
				repoExpand('{ergoptia}/linux/platform/input/keyboard_hook.lua'),
				repoExpand('{ergoptia}/linux/hotstrings/engine/device_finder.lua'),
				repoExpand('{ergoptia}/linux/hotstrings/engine/magic_key_source.lua'),
				repoExpand('{ergoptia}/linux/shortcuts/engine/keyboard_shortcuts.lua'),
				repoExpand('{ergoptia}/linux/ergopti_hotstrings.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/layouts/run_xkb_source_qualification.lua'),
				repoExpand('{ergoptia}/_shared/shortcuts/engine/magic_editor_core.lua'),
				repoExpand('{tools}/test/run-linux-xkb-source.cjs'),
				repoExpand('{github}/workflows/ci-linux.yml')
			].includes(f) || f.startsWith(repoExpand('{ergoptia}/_shared/layouts/data/'))
	},
	{
		gate: 'linux-window-switch',
		why: 'scoped window switching requires actual owned X11/RandR, input-focus, source-fence and cleanup receipts through the real dispatcher',
		match: (f) =>
			[
				repoExpand('{ergoptia}/linux/shortcuts/adapters/window_switch.lua'),
				repoExpand('{ergoptia}/linux/shortcuts/adapters/window_switch_worker.lua'),
				repoExpand('{ergoptia}/linux/core/process/adapters/program_runner.lua'),
				repoExpand('{ergoptia}/linux/core/lifecycle/engine/libuv_process_group.lua'),
				repoExpand('{ergoptia}/linux/core/lifecycle/engine/shutdown/libuv_exit.lua'),
				repoExpand('{ergoptia}/linux/gestures/engine/manager.lua'),
				repoExpand('{ergoptia}/linux/ergopti_hotstrings.lua'),
				repoExpand('{ergoptia}/_shared/core/lifecycle/engine/native_worker_owner.lua'),
				repoExpand('{ergoptia}/_shared/core/ui/engine/cursor_window_policy.lua'),
				repoExpand('{ergoptia}/_shared/shortcuts/data/actions/actions.toml'),
				repoExpand('{ergoptia}/linux/_generated/action_catalogue.lua'),
				repoExpand('{ergoptia}/_shared/shortcuts/engine/actions/catalogue.lua'),
				repoExpand('{ergoptia}/_shared/shortcuts/engine/actions/catalogue_data.lua'),
				repoExpand('{ergoptia}/linux/_generated/action_emit.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_window_switch_receipts.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_window_switch_operation.lua'),
				repoExpand('{tools}/test/run-linux-window-switch-receipts.cjs'),
				repoExpand('{github}/workflows/ci-linux.yml'),
				repoExpand('{github}/linux-ci-coverage.json'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/native_fixture_family.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_native_fixture_family_receipts.py')
			].includes(f)
	},
	{
		gate: 'linux-http-stream',
		why: 'streaming HTTP receipts require actual libuv/curl status, complete error bodies and native owner settlement',
		match: (f) =>
			[
				repoExpand('{ergoptia}/_shared/core/network/engine/proxy_policy_core.lua'),
				repoExpand('{ergoptia}/_shared/core/network/data/proxy_policy.json'),
				repoExpand('{ergoptia}/linux/core/network/adapters/curl_http_client.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/system_proxy.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/curl_identity.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/http_body_pipe.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/managed_http.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/managed_http_deadline.lua'),
				repoExpand('{ergoptia}/linux/core/timing/engine/native_timer.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/proxy_policy.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/system_proxy_probe.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/native_proxy_runtime.lua'),
				repoExpand('{ergoptia}/linux/_generated/native_runtime.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/http_client.lua'),
				repoExpand('{ergoptia}/linux/ai/engine/api/api_ollama.lua'),
				repoExpand('{ergoptia}/linux/ai/engine/ollama/local_model_probe.lua'),
				repoExpand('{ergoptia}/linux/ai/engine/ollama/local_model_offer.lua'),
				repoExpand('{ergoptia}/linux/tests/support/core/network/http_client_curl_fixture.lua'),
				repoExpand(
					'{ergoptia}/linux/tests/unit/core/network/adapters/test_http_client_curl_captured_owned_source.lua'
				),
				repoExpand(
					'{ergoptia}/linux/tests/unit/core/network/adapters/test_http_client_curl_file_digest_asynchronous.lua'
				),
				repoExpand(
					'{ergoptia}/linux/tests/unit/core/network/adapters/test_http_client_curl_native_post_redirect.lua'
				),
				repoExpand(
					'{ergoptia}/linux/tests/unit/core/network/adapters/test_http_client_curl_native_private_managed.lua'
				),
				repoExpand(
					'{ergoptia}/linux/tests/unit/core/network/adapters/test_http_client_curl_asynchronous_ownership.lua'
				),
				repoExpand('{ergoptia}/linux/tests/hardware/run_http_stream_receipts.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_local_api_auth.lua'),
				repoExpand('{ergoptia}/linux/ai/engine/api/api_remote.lua'),
				repoExpand('{ergoptia}/linux/ai/engine/settings/api_entries.lua'),
				repoExpand('{ergoptia}/linux/ai/engine/local_servers/catalogue.lua'),
				repoExpand('{ergoptia}/_shared/ai/engine/local_servers/auth.lua'),
				repoExpand('{ergoptia}/_shared/ai/data/local_servers.json'),
				repoExpand('{ergoptia}/_shared/ai/engine/ollama/local_model_policy.lua'),
				repoExpand('{tools}/test/run-linux-http-stream-receipts.cjs'),
				repoExpand('{github}/workflows/ci-linux.yml'),
				repoExpand('{github}/linux-ci-coverage.json')
			].includes(f)
	},
	{
		gate: 'linux-updater-temp-native',
		why: 'actual temporary updater ownership and allocation require the compiled helper and both original native ABI fixtures',
		match: (f) =>
			[
				repoExpand('{tools}/test/run-linux-updater-temp-native.cjs'),
				repoExpand('{tools}/test/prepare-linux-lua54-native-provider.cjs'),
				repoExpand('{tools}/test/fixtures/lua54-provider-entry.c'),
				repoExpand('{tools}/test/test-linux-updater-temp-native.cjs'),
				repoExpand('{tools}/test/test-linux-updater-temp-registration.cjs'),
				repoExpand('{tools}/test/prepare-linux-updater-archive-snapshot.py'),
				repoExpand('{tools}/test/run-linux-managed-http-native.cjs'),
				repoExpand('{tools}/test/run-linux-managed-http-phase.py'),
				repoExpand('{tools}/test/run-linux-updater-archive-native.cjs'),
				repoExpand('{tools}/build/stage-linux-network-runtime.py'),
				repoExpand('{tools}/build/build-linux-native-output.sh'),
				repoExpand('{tools}/lib/git-bash.cjs'),
				repoExpand('{tools}/lib/git_bash.py'),
				repoExpand('{tools}/__init__.py'),
				repoExpand('{ergoptia}/linux/core/network/engine/managed_http_deadline.lua'),
				repoExpand('{ergoptia}/linux/core/timing/engine/native_timer.lua'),
				repoExpand('{ergoptia}/linux/core/logger/engine/monotonic.lua'),
				repoExpand('{ergoptia}/linux/core/fs/engine/paths.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_native_artifact_cleanup_retry.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_native_artifact_capture_completion.c'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_openssl_byte_input_native.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/openssl_digest.lua'),
				repoExpand(
					'{ergoptia}/linux/tests/hardware/updater/run_updater_temp_ownership_receipts.py'
				),
				repoExpand(
					'{ergoptia}/linux/tests/hardware/updater/run_updater_temp_allocation_receipts.py'
				),
				repoExpand('{ergoptia}/linux/updater/engine/manager.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_transfer.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_output.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_tar_feeder.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/fd_sha256.lua'),
				repoExpand('{ergoptia}/linux/shortcuts/engine/script_actions.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/http_output_target.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/curl_http_client.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/http_client.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/managed_http.lua'),
				repoExpand('{ergoptia}/linux/updater/native/archive_publication.c'),
				repoExpand('{ergoptia}/linux/updater/native/archive_publication.h'),
				repoExpand('{ergoptia}/_shared/updater/engine/transfer_budget.lua'),
				repoExpand('{ergoptia}/_shared/updater/data/defaults.json'),
				repoExpand('{ergoptia}/_shared/core/network/data/linux_native_runtime.json'),
				repoExpand('{github}/workflows/ci-linux.yml'),
				repoExpand('{github}/linux-ci-coverage.json')
			].includes(f)
	},
	{
		gate: 'linux-updater-archive-native',
		why: 'actual installed updater archive requires checksum, retained FD digest, tar, installation and physical cleanup',
		match: (f) =>
			[
				repoExpand('{tools}/test/run-linux-updater-archive-native.cjs'),
				repoExpand('{tools}/test/prepare-linux-updater-archive-snapshot.py'),
				repoExpand('{tools}/test/run-linux-managed-http-native.cjs'),
				repoExpand('{tools}/test/run-linux-managed-http-phase.py'),
				repoExpand('{tools}/test/linux-updater-archive-evidence.cjs'),
				repoExpand('{tools}/test/test-linux-updater-archive-receipt.cjs'),
				repoExpand('{tools}/test/test-linux-updater-archive-registration.cjs'),
				repoExpand('{tools}/build/build-linux-driver.sh'),
				repoExpand('{tools}/build/build-linux-native-output.sh'),
				repoExpand('{tools}/build/stage-linux-network-runtime.py'),
				repoExpand('{tools}/lib/git_bash.py'),
				repoExpand('{tools}/__init__.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/updater/run_updater_archive_pipeline.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/updater/run_archive_pipeline.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_native_subreaper.py'),
				repoExpand('{ergoptia}/linux/updater/engine/manager.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_transfer.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/installer.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_output.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_tar_feeder.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/fd_sha256.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/http_output_target.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/curl_http_client.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/http_client.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/managed_http.lua'),
				repoExpand('{ergoptia}/linux/updater/native/archive_publication.c'),
				repoExpand('{ergoptia}/linux/updater/native/archive_publication.h'),
				repoExpand('{ergoptia}/linux/install.sh'),
				repoExpand('{ergoptia}/linux/install/ownership.sh'),
				repoExpand('{ergoptia}/linux/install/standalone_launcher.sh'),
				repoExpand('{ergoptia}/_shared/core/network/data/linux_native_runtime.json'),
				repoExpand('{ergoptia}/_shared/updater/data/defaults.json'),
				repoExpand('{ergoptia}/_shared/updater/engine/transfer_budget.lua'),
				repoExpand('{github}/workflows/ci-linux.yml'),
				repoExpand('{github}/linux-ci-coverage.json')
			].includes(f)
	},
	{
		gate: 'linux-archive-source-controls',
		why: 'crypto metadata, bin parent, private Git snapshot and modeled CONNECT guards require their independent controls',
		match: (f) =>
			[
				repoExpand('{tools}/test/run-linux-archive-source-controls.cjs'),
				repoExpand('{tools}/test/test-linux-updater-archive-snapshot.py'),
				repoExpand('{tools}/test/prepare-linux-updater-archive-snapshot.py'),
				repoExpand('{tools}/test/fixtures/linux-connect-terminal-protocol.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_managed_http_native.py'),
				repoExpand('{tools}/test/fixtures/linux-explicit-crypto-staging.py'),
				repoExpand('{tools}/test/fixtures/linux-native-bin-parents.py'),
				repoExpand('{tools}/test/linux-updater-archive-evidence.cjs'),
				repoExpand('{tools}/test/test-linux-updater-archive-registration.cjs'),
				repoExpand('{tools}/test/run-linux-managed-http-native.cjs'),
				repoExpand('{tools}/test/run-linux-managed-http-phase.py'),
				repoExpand('{tools}/build/stage-linux-network-runtime.py'),
				repoExpand('{ergoptia}/linux/install.sh'),
				repoExpand('{ergoptia}/_shared/core/network/data/linux_native_runtime.json'),
				repoExpand('{tools}/codegen/codegen-linux-native-runtime.cjs'),
				repoExpand('{github}/workflows/ci-linux.yml'),
				repoExpand('{github}/linux-ci-coverage.json')
			].includes(f)
	},
	{
		gate: 'linux-managed-http-native',
		why: 'managed HTTP requires actual retained output, per-hop GIO/curl routing and original sole-owner cleanup receipts',
		match: (f) =>
			[
				repoExpand('{tools}/test/prepare-linux-managed-http-snapshot.py'),
				repoExpand('{tools}/test/run-linux-managed-http-native.cjs'),
				repoExpand('{tools}/test/linux-managed-http-evidence.cjs'),
				repoExpand('{tools}/test/test-linux-managed-http-ci-registration.cjs'),
				repoExpand('{tools}/test/fixtures/validation-curl/setup_validation_curl.py'),
				repoExpand('{tools}/test/fixtures/validation-curl/prepare_validation_keyring.py'),
				repoExpand('{tools}/test/test_validation_keyring_preparation.py'),
				repoExpand('{tools}/test/fixtures/validation-curl/PINS.json'),
				repoExpand('{tools}/test/run-linux-managed-http-phase.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/managed_http_gio_error.c'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_http_output_target_native.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_http_output_target_native_entry.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_managed_http_native.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_managed_http_native.py'),
				repoExpand('{tools}/test/fixtures/linux-managed-http-phase-protocol.cjs'),
				repoExpand('{tools}/test/test-linux-managed-http-phase-protocol.cjs'),
				repoExpand('{ergoptia}/linux/core/network/adapters/http_client.lua'),
				repoExpand('{ergoptia}/_shared/core/network/engine/http_redirect.lua'),
				repoExpand('{ergoptia}/_shared/core/network/data/http/redirect_policy.json'),
				repoExpand('{ergoptia}/linux/core/network/engine/http_redirect_policy.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/http_redirect_receipt.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/managed_redirect_policy.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/http_header_policy.lua'),
				repoExpand('{ergoptia}/_shared/core/network/data/http/header_policy.json'),
				repoExpand('{ergoptia}/_shared/core/network/engine/http_headers.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/http_transport_policy.lua'),
				repoExpand('{ergoptia}/_shared/core/network/data/http/transport_policy.json'),
				repoExpand('{ergoptia}/linux/core/network/engine/http_body_pipe.lua'),
				repoExpand('{ergoptia}/linux/core/lifecycle/engine/libuv_process_group.lua'),
				repoExpand('{ergoptia}/linux/core/lifecycle/engine/shutdown/libuv_exit.lua'),
				repoExpand('{ergoptia}/linux/core/logger/engine/monotonic.lua'),
				repoExpand('{ergoptia}/linux/core/process/adapters/shell_runner.lua'),
				repoExpand('{ergoptia}/linux/_generated/native_runtime.lua'),
				repoExpand('{ergoptia}/_shared/core/network/data/linux_native_runtime.json'),
				repoExpand('{ergoptia}/linux/core/network/adapters/runtime_probe.lua'),
				repoExpand('{ergoptia}/linux/core/timing/engine/timings.lua'),
				repoExpand('{ergoptia}/_shared/core/timing/data/constants.toml'),
				repoExpand('{ergoptia}/linux/core/network/adapters/curl_http_client.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/system_proxy.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/managed_http.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/managed_http_deadline.lua'),
				repoExpand('{ergoptia}/linux/core/timing/engine/native_timer.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_output.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_tar_feeder.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/http_output_target.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/curl_identity.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/proxy_policy.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/system_proxy_probe.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/native_proxy_runtime.lua'),
				repoExpand('{ergoptia}/_shared/core/network/engine/proxy_policy_core.lua'),
				repoExpand('{ergoptia}/_shared/core/network/data/proxy_policy.json'),
				repoExpand('{tools}/build/stage-linux-network-runtime.py'),
				repoExpand('{tools}/lib/git_bash.py'),
				repoExpand('{tools}/__init__.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_native_subreaper.py'),
				repoExpand('{github}/workflows/ci-linux.yml'),
				repoExpand('{github}/linux-ci-coverage.json')
			].includes(f)
	},
	{
		gate: 'linux-nix-native',
		why: 'Nix package runtime changes require a genuine derivation and installed wrapper/native admission',
		match: (f) =>
			[
				repoExpand('{tools}/build/nix/flake.nix'),
				repoExpand('{ergoptia}/linux/ergopti_hotstrings.lua'),
				repoExpand('{tools}/test/run-linux-managed-http-native.cjs'),
				repoExpand('{tools}/build/stage-linux-network-runtime.py'),
				repoExpand('{tools}/build/build-linux-native-output.sh'),
				repoExpand('{tools}/lib/git_bash.py'),
				repoExpand('{tools}/__init__.py'),
				repoExpand('{ergoptia}/linux/updater/native/archive_publication.c'),
				repoExpand('{ergoptia}/linux/updater/native/archive_publication.h'),
				repoExpand('{ergoptia}/linux/core/fs/engine/paths.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/openssl_digest.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/native_proxy_runtime.lua'),
				repoExpand('{ergoptia}/linux/_generated/native_runtime.lua'),
				repoExpand('{ergoptia}/_shared/core/network/data/linux_native_runtime.json'),
				repoExpand('{tools}/codegen/codegen-linux-native-runtime.cjs'),
				repoExpand('{tools}/test/run-linux-nix-native.cjs'),
				repoExpand('{tools}/test/fixtures/linux-nix-installed-runtime.lua'),
				repoExpand('{tools}/test/test-linux-nix-native.cjs'),
				repoExpand('{tools}/test/run-linux-managed-http-phase.py'),
				repoExpand('{github}/linux-ci-coverage.json'),
				repoExpand('{github}/workflows/ci-linux.yml')
			].includes(f)
	},
	{
		gate: 'go-route-plan',
		why: 'the Go twin of the shared route plan answers route_plan_vectors.json only under go test',
		match: (f) =>
			f.startsWith(repoExpand('{ergoptia}/_shared/core/network/native/go/route_plan/')) ||
			[
				repoExpand('{ergoptia}/_shared/tests/corpus/network/route_plan_vectors.json'),
				repoExpand('{ergoptia}/_shared/core/network/data/route_origins.json'),
				repoExpand('{tools}/test/run-go-route-plan.cjs')
			].includes(f)
	},
	{
		gate: 'go-proxy-relay',
		why: 'the local NTLM/Negotiate relay ({ergoptia.docs}/design/proxy-auth-relay.md) is proven only under go test',
		match: (f) =>
			f.startsWith(
				repoExpand('{ergoptia}/_shared/core/network/native/go/native_http/proxyrelay/')
			) ||
			f.startsWith(
				repoExpand('{ergoptia}/_shared/core/network/native/go/native_http/cmd/ergopti-proxy-relay/')
			) ||
			[
				repoExpand('{ergoptia}/_shared/core/network/data/proxy_auth_relay.json'),
				repoExpand('{ergoptia}/_shared/tests/corpus/network/proxy_auth_relay_probe_vectors.json'),
				repoExpand('{tools}/test/run-go-proxy-relay.cjs')
			].includes(f)
	},
	{
		gate: 'windows-proxy-relay-e2e',
		why: 'only the real launcher, relay and SSPI through the fake network show a managed start and pull work on Windows',
		match: (f) =>
			f.startsWith(
				repoExpand('{ergoptia}/_shared/core/network/native/go/native_http/proxyrelay/')
			) ||
			f.startsWith(
				repoExpand('{ergoptia}/_shared/core/network/native/go/native_http/cmd/ergopti-proxy-relay/')
			) ||
			f.startsWith(repoExpand('{tools}/test/fixtures/ollama-stub/')) ||
			[
				repoExpand('{ergoptia}/_shared/core/network/data/proxy_auth_relay.json'),
				repoExpand('{ergoptia}/windows/ai/engine/ollama/ollama-runtime-launch.ps1'),
				repoExpand('{ergoptia}/windows/ai/engine/ollama/ollama-model-pull.ps1'),
				repoExpand('{ergoptia}/windows/ai/engine/ollama/ollama_managed_files.ps1'),
				repoExpand('{ergoptia}/windows/ai/engine/ollama/runtime_owner.ahk'),
				repoExpand('{ergoptia}/windows/tests/live/managed_relay_owner.ahk'),
				repoExpand('{ergoptia}/windows/vendor/ergopti_network_routes.ps1'),
				repoExpand('{ergoptia}/windows/vendor/ergopti_route_plan.ps1'),
				repoExpand('{ergoptia}/windows/vendor/ergopti-proxy-relay.exe'),
				repoExpand('{ergoptia}/windows/vendor/ergopti-proxy-relay.json'),
				repoExpand('{tools}/test/lib/fake-network.cjs'),
				repoExpand('{tools}/test/lib/windows-job-host.ps1'),
				repoExpand('{tools}/test/lib/windows-owned-runtime.cjs'),
				repoExpand('{tools}/test/test-windows-proxy-relay-e2e.cjs')
			].includes(f)
	},
	{
		gate: 'windows-proxy-override-e2e',
		why: 'only the real adapter, managed worker and staging worker through the fake network show every download honours the override',
		match: (f) =>
			[
				repoExpand('{ergoptia}/_shared/core/network/data/proxy_override.json'),
				repoExpand('{ergoptia}/windows/core/network/adapters/http_client.ahk'),
				repoExpand('{ergoptia}/windows/core/network/adapters/proxy_override.ahk'),
				repoExpand('{ergoptia}/windows/tests/live/proxy_override_owner.ahk'),
				repoExpand('{ergoptia}/windows/core/network/proxy_override.ahk'),
				repoExpand('{ergoptia}/windows/vendor/ergopti_managed_http_worker.ps1'),
				repoExpand('{ergoptia}/windows/vendor/ergopti_network_routes.ps1'),
				repoExpand('{ergoptia}/windows/vendor/ergopti_updater_staging.ps1'),
				repoExpand('{tools}/test/lib/fake-network.cjs'),
				repoExpand('{tools}/test/test-windows-proxy-override-e2e.cjs')
			].includes(f)
	},
	{
		gate: 'perplexity-agent-e2e',
		why: 'only the real transport against the fake Agent API shows the drivers speak its documented shape',
		match: (f) =>
			[
				repoExpand('{ergoptia}/_shared/ai/engine/api/remote_formats.lua'),
				repoExpand('{ergoptia}/_shared/ai/engine/policy/remote_response_classifier.lua'),
				repoExpand('{ergoptia}/windows/ai/engine/api/remote_formats.ahk'),
				repoExpand('{ergoptia}/windows/tests/live/perplexity_agent_owner.ahk'),
				repoExpand('{tools}/test/fixtures/perplexity-agent-client.lua'),
				repoExpand('{tools}/test/lib/fake-network.cjs'),
				repoExpand('{tools}/test/test-perplexity-agent-e2e.cjs')
			].includes(f)
	},
	{
		gate: 'linux-network-runtime',
		why: 'managed networking requires actual LuaJIT luv, GIO modules, compiled schemas and installed helper paths',
		match: (f) =>
			[
				repoExpand('{ergoptia}/_shared/core/network/data/linux_native_runtime.json'),
				repoExpand('{ergoptia}/linux/_generated/native_runtime.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/native_proxy_runtime.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/runtime_probe.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/system_proxy_probe.lua'),
				repoExpand('{ergoptia}/linux/install.sh'),
				repoExpand('{tools}/codegen/codegen-linux-native-runtime.cjs'),
				repoExpand('{tools}/build/nix/flake.nix'),
				repoExpand('{tools}/test/run-linux-network-runtime.cjs'),
				repoExpand('{tools}/test/test-linux-network-runtime.cjs'),
				repoExpand('{tools}/test/test-linux-network-runtime-registration.cjs'),
				repoExpand('{tools}/test/linux-network-runtime-evidence.cjs'),
				repoExpand('{tools}/test/fixtures/linux-network-runtime-factory.lua'),
				repoExpand('{github}/linux-ci-coverage.json'),
				repoExpand('{github}/workflows/ci-linux.yml')
			].includes(f)
	},
	{
		gate: 'linux-fd-sha256-native',
		why: 'retained archive hashing requires actual LuaJIT, libuv, OpenSSL and descriptor retirement',
		match: (f) =>
			[
				repoExpand('{tools}/test/run-linux-fd-sha256-native.cjs'),
				repoExpand('{tools}/test/test-linux-fd-sha256-native-gate.cjs'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_fd_sha256_native.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/fd_sha256.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_output.lua'),
				repoExpand('{ergoptia}/linux/updater/engine/archive_tar_feeder.lua'),
				repoExpand('{ergoptia}/linux/core/network/engine/managed_http_deadline.lua'),
				repoExpand('{ergoptia}/linux/core/timing/engine/native_timer.lua'),
				repoExpand('{ergoptia}/linux/core/logger/engine/monotonic.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_native_subreaper.py'),
				repoExpand('{github}/workflows/ci-linux.yml'),
				repoExpand('{github}/linux-ci-coverage.json')
			].includes(f)
	},
	{
		gate: 'linux-portable-network-native',
		why: 'portable network packages require actual installed ELF, GIO, schema and owned timeout retirement',
		match: (f) =>
			[
				repoExpand('{ergoptia}/_shared/core/network/data/linux_native_runtime.json'),
				repoExpand('{tools}/build/build-linux-appimage.sh'),
				repoExpand('{tools}/build/build-linux-flatpak.sh'),
				repoExpand('{tools}/build/stage-linux-network-runtime.py'),
				repoExpand('{tools}/build/templates/linux-portable-runtime-env.sh'),
				repoExpand('{tools}/codegen/codegen-linux-native-runtime.cjs'),
				repoExpand('{tools}/test/test-linux-portable-network-runtime.cjs'),
				repoExpand('{tools}/test/run-linux-portable-network-native.cjs'),
				repoExpand('{tools}/test/test-linux-portable-network-registration.cjs'),
				repoExpand('{github}/workflows/ci-linux.yml')
			].includes(f)
	},
	{
		gate: 'linux-runtime-native',
		why: 'runtime prerequisites require actual process/file receipts on both Linux ABIs and physical wrapper teardown',
		match: (f) =>
			[
				repoExpand('{ergoptia}/_shared/core/lifecycle/engine/native_worker_owner.lua'),
				repoExpand('{ergoptia}/_shared/ai/engine/policy/process_port.lua'),
				repoExpand('{ergoptia}/_shared/ai/engine/policy/finite_process_port.lua'),
				repoExpand('{ergoptia}/_shared/ai/engine/policy/process_limits.lua'),
				repoExpand('{ergoptia}/_shared/ai/engine/ollama/archive_installer.lua'),
				repoExpand('{ergoptia}/linux/core/process/adapters/owned_process.lua'),
				repoExpand('{ergoptia}/linux/ai/engine/ollama/install_files.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_owned_process_native.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_finite_process_port_native.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_service_process_port_native.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_service_running_native.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/ai/run_ollama_install_files_native.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/ai/run_ollama_install_files_native.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_native_subreaper.py'),
				repoExpand('{ergoptia}/linux/tests/hardware/core/run_native_subreaper_teardown.py'),
				repoExpand('{ergoptia}/linux/core/network/adapters/http_client.lua'),
				repoExpand('{ergoptia}/linux/core/network/adapters/curl_http_client.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_http_owned_post_native.lua'),
				repoExpand('{ergoptia}/linux/tests/hardware/run_http_owned_post_native.py'),
				repoExpand('{tools}/test/run-linux-runtime-native.cjs'),
				repoExpand('{github}/workflows/ci-linux.yml')
			].includes(f)
	},
	{
		gate: 'linux',
		why: 'the Linux driver, its shared Lua runtime, or a shared corpus/port contract changed',
		match: (f) =>
			(f.startsWith(repoExpand('{ergoptia}/linux/')) && !f.endsWith('.md')) ||
			isCrossDriverContract(f) ||
			isSharedLuaSource(f)
	}
];

// The driver unit suites a feature change re-runs on every OS: a tap-hold edit
// on one driver can break the parity the other two drivers' tests pin.
const FEATURE_DRIVER_GATES = ['ahk-suite', 'hs', 'linux'];
// The driver tree each driver gate runs the tests of.
const DRIVER_OF_GATE = { 'ahk-suite': 'windows', hs: 'macos', linux: 'linux' };
const DRIVERS = Object.values(DRIVER_OF_GATE);

let featureContext = null;
/**
 * Loads the feature domains and the JS inventory once per process.
 * @returns {{domains: string[], inventory: object}} Shared feature context.
 */
function loadFeatureContext() {
	if (featureContext === null)
		featureContext = {
			domains: Features.featureDomains(REPO_ROOT),
			inventory: Features.loadInventory(REPO_ROOT)
		};
	return featureContext;
}

/**
 * Names the feature domains a change touches. Shared AutoHotkey and shared Lua
 * are executed by their own language's drivers only, which their file rules
 * already select; the feature's JS checks still run through feature-js only
 * when a driver-tree source or shared data names the feature.
 * @param {string[]} files Changed repo-relative paths.
 * @param {(file: string) => string|null} changedText Changed lines of a file, when known.
 * @returns {string[]} Sorted feature domains.
 */
function changedFeatures(files, changedText) {
	const { domains } = loadFeatureContext();
	const found = new Set();
	for (const file of files) {
		if (isSharedAhkSource(file) || isSharedLuaSource(file)) continue;
		for (const domain of Features.domainsOfFile(file, domains)) found.add(domain);
		if (Features.isMultiFeatureData(file) && changedText) {
			const text = changedText(file);
			if (text) for (const domain of Features.domainsInText(text, domains)) found.add(domain);
		}
	}
	return [...found].sort();
}

// The trees whose files the scoped selection reasons about: the application
// (driver tests and feature sources) and the tooling whose names JS checks spell.
const SCOPE_TREES = [Features.APP_ROOT, 'tools', '.github'];
// Folders no selection reads.
const SCOPE_SKIPPED = new Set(['node_modules', '.git', '__pycache__']);
let trackedCache = null;
/**
 * Lists the files of SCOPE_TREES once per process, from the filesystem rather
 * than git: the planner also runs in fixture copies of the tools that are no
 * repository, where a missing tree simply contributes nothing.
 * @returns {string[]} Repo-relative POSIX paths, sorted.
 */
function trackedFiles() {
	if (trackedCache !== null) return trackedCache;
	const files = [];
	const walk = (relative) => {
		for (const entry of fs.readdirSync(path.join(REPO_ROOT, relative), { withFileTypes: true })) {
			if (SCOPE_SKIPPED.has(entry.name)) continue;
			const child = `${relative}/${entry.name}`;
			if (entry.isDirectory()) walk(child);
			else if (entry.isFile()) files.push(child);
		}
	};
	for (const tree of SCOPE_TREES) if (fs.existsSync(path.join(REPO_ROOT, tree))) walk(tree);
	trackedCache = files.sort();
	return trackedCache;
}

// Layer folders that do not tell two same-named files apart.
const LAYER_FOLDER_NAMES = new Set([
	'engine',
	'adapters',
	'data',
	'ui',
	'native',
	'ports',
	'tests'
]);
// How far before a shared basename its distinguishing folder may be spelled.
const FOLDER_PROXIMITY = 80;
let basenameCache = null;
/**
 * Counts the tracked files of each basename.
 * @returns {Map<string, number>} Basename to tracked-file count.
 */
function basenameCounts() {
	if (basenameCache === null) {
		basenameCache = new Map();
		for (const file of trackedFiles()) {
			const base = path.posix.basename(file);
			basenameCache.set(base, (basenameCache.get(base) || 0) + 1);
		}
	}
	return basenameCache;
}

const textCache = new Map();
/**
 * Reads a checkout file once per process; a deleted file reads as empty.
 * @param {string} file Repo-relative path.
 * @returns {string} File text.
 */
function readTracked(file) {
	if (!textCache.has(file)) {
		const absolute = path.join(REPO_ROOT, file);
		textCache.set(file, fs.existsSync(absolute) ? fs.readFileSync(absolute, 'utf8') : '');
	}
	return textCache.get(file);
}

/**
 * Whether a text names a file: its basename, or its stem as a whole word when
 * the stem is a compound identifier no prose word spells (a Lua require names
 * only the stem).
 * @param {string} text Source text.
 * @param {string} file Repo-relative path.
 * @returns {boolean} Whether the text refers to the file.
 */
function namesFile(text, file) {
	const base = path.posix.basename(file);
	if (text.includes(base)) {
		// A basename many folders share (defaults.toml, init.lua) names this file
		// only beside the nearest folder that tells it apart, spelled just before it
		// (a path literal or a path.join argument list).
		if (!basenameCounts().has(base) || basenameCounts().get(base) < 2) return true;
		const folder = path.posix
			.dirname(file)
			.split('/')
			.reverse()
			.find((name) => !LAYER_FOLDER_NAMES.has(name));
		if (folder === undefined) return false;
		for (let at = text.indexOf(base); at >= 0; at = text.indexOf(base, at + 1))
			if (text.slice(Math.max(0, at - FOLDER_PROXIMITY), at).includes(folder)) return true;
		return false;
	}
	const stem = base.replace(/\.[^.]+$/, '');
	if (stem.length < 8 || !/[_-]/.test(stem)) return false;
	const escaped = stem.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	return new RegExp(`(?:^|[^A-Za-z0-9_])${escaped}(?:[^A-Za-z0-9_]|$)`).test(text);
}

/**
 * The drivers that execute a changed file: shared AutoHotkey only Windows,
 * shared Lua macOS and Linux, a driver tree its own driver, anything else all.
 * @param {string} file Repo-relative path.
 * @returns {string[]} Driver tree names.
 */
function driversOfFile(file) {
	// The CI change impact planner owns the rule, so the local suites and the
	// CI lanes of a change never disagree.
	return Impact.lanesOfAppFile(file);
}

/**
 * Selects, per driver, the test files a change needs instead of the complete
 * suite: the tests of each touched feature on every OS, each changed test, and
 * the tests that name a changed source no feature owns. The complete suites stay
 * in CI and in --all; a source no test names is reported as unscoped.
 * @param {string[]} files Changed repo-relative paths.
 * @param {(file: string) => string|null} [changedText] Changed lines of a file.
 * @returns {{tests: Map<string, Set<string>>, unscoped: Map<string, string[]>}}
 */
function driverTestScope(files, changedText) {
	const { domains } = loadFeatureContext();
	const tracked = trackedFiles();
	const tests = new Map(DRIVERS.map((driver) => [driver, new Set()]));
	const unscoped = new Map(DRIVERS.map((driver) => [driver, []]));
	if (runnableCache === null)
		runnableCache = new Map(
			DRIVERS.map((driver) => [
				driver,
				tracked.filter((file) => Features.isRunnableTest(file, driver))
			])
		);
	const runnable = runnableCache;
	for (const file of files) {
		if (file.endsWith('.md')) continue;
		const ownDriver = DRIVERS.find((driver) => Features.isRunnableTest(file, driver));
		if (ownDriver) {
			if (fs.existsSync(path.join(REPO_ROOT, file))) tests.get(ownDriver).add(file);
			continue;
		}
		// A multi-feature data file (menu.toml) belongs to the features its changed
		// lines name; only lines naming none fall back to its own folder.
		let fileDomains = new Set(Features.domainsOfFile(file, domains));
		if (Features.isMultiFeatureData(file) && changedText) {
			const named = Features.domainsInText(changedText(file) || '', domains);
			if (named.length > 0) fileDomains = new Set(named);
		}
		// A feature source runs the feature's tests on every OS; shared AHK or Lua
		// stays with the drivers of its language.
		const drivers =
			fileDomains.size > 0 && !isSharedAhkSource(file) && !isSharedLuaSource(file)
				? DRIVERS
				: driversOfFile(file);
		for (const driver of drivers) {
			const selected = tests.get(driver);
			for (const domain of fileDomains)
				for (const test of featureTestsWithSupport(
					driver,
					domain,
					Features.subAreaOf(file, domain)
				))
					selected.add(test);
			if (fileDomains.size > 0 || !file.startsWith(`${Features.APP_ROOT}/`)) continue;
			// No feature owns the file: run the tests of this driver that name it.
			const naming = runnable.get(driver).filter((test) => namesFile(readTracked(test), file));
			for (const test of naming) selected.add(test);
			if (naming.length === 0) unscoped.get(driver).push(file);
		}
	}
	return { tests, unscoped };
}

// How many relative-require levels below a check script still count as the
// check reading a file. Deeper levels reach shared build libraries that name
// most data files, and would select most of the suite for any data edit.
const CHECK_REQUIRE_DEPTH = 1;
let runnableCache = null;
const featureTestCache = new Map();
/**
 * The runnable tests of a feature on one driver, with the tests that load the
 * feature's own test helpers (tests/support/keyboard/tap_hold_file_text.lua
 * is required by tests whose names do not spell the feature).
 * @param {string} driver windows, macos or linux.
 * @param {string} domain Feature domain.
 * @param {string|null} area Sub-area of the changed source.
 * @returns {string[]} Runnable test files.
 */
function featureTestsWithSupport(driver, domain, area) {
	const key = `${driver}\0${domain}\0${area}`;
	if (featureTestCache.has(key)) return featureTestCache.get(key);
	const tracked = trackedFiles();
	const tests = new Set(Features.featureRunnableTests(tracked, driver, domain, area));
	const helpers = Features.featureDriverTests(tracked, domain)
		.get(driver)
		.filter((file) => !Features.isRunnableTest(file, driver));
	if (helpers.length > 0)
		for (const test of runnableCache.get(driver))
			if (helpers.some((helper) => namesFile(readTracked(test), helper))) tests.add(test);
	const result = [...tests];
	featureTestCache.set(key, result);
	return result;
}
const checkTextCache = new Map();
/**
 * Collects the local source a JS check executes: its file arguments and the
 * relative modules they require, transitively.
 * @param {object} check Inventory check.
 * @returns {string} Concatenated source text.
 */
function checkSourceText(check) {
	if (checkTextCache.has(check.id)) return checkTextCache.get(check.id);
	const seen = new Set();
	const queue = check.args
		.filter((argument) => /\.(c?js|mjs|py|sh|ps1)$/.test(argument))
		.map((file) => ({ file, depth: 0 }));
	let text = '';
	while (queue.length > 0) {
		const { file: raw, depth } = queue.shift();
		const file = path.posix.normalize(raw);
		if (seen.has(file)) continue;
		seen.add(file);
		const source = readTracked(file);
		text += `\n${file}\n${source}`;
		if (depth >= CHECK_REQUIRE_DEPTH) continue;
		for (const match of source.matchAll(/require\(\s*['"](\.{1,2}\/[^'"]+)['"]\s*\)/g)) {
			const target = path.posix.join(path.posix.dirname(file), match[1]);
			queue.push({ file: /\.[a-z]+$/.test(target) ? target : `${target}.js`, depth: depth + 1 });
		}
	}
	checkTextCache.set(check.id, text);
	return text;
}

/**
 * Selects the JS checks that read a changed file: a check whose own source, or
 * a local module it requires, names the file. A changed check script selects
 * itself. Repository-wide checks run apart, through the always-run set.
 * @param {object} inventory Loaded JS inventory.
 * @param {string[]} files Changed repo-relative paths.
 * @returns {string[]} Check ids in inventory order.
 */
function jsChecksForFiles(inventory, files) {
	// Only the files the js rule itself selects for: a JS check that merely
	// spells a driver test file (test_framework.ahk in a comment) is not what an
	// AHK edit asks the JS gate to verify.
	const jsRule = RULES.find((rule) => rule.gate === 'js');
	const relevant = files.filter((file) => jsRule.match(file));
	const ids = [];
	for (const check of inventory.checks) {
		if (check.always === true) continue;
		const text = checkSourceText(check);
		if (relevant.some((file) => check.args.includes(file) || namesFile(text, file)))
			ids.push(check.id);
	}
	return ids;
}

/**
 * Selects the gates a change needs: the file rules, the always-run cross-cutting
 * checks, and the tests of every feature the change touches on all three OS.
 * Unless options.full is set, the driver suites and the JS gate run only the
 * tests that cover the change (driverTestScope, jsChecksForFiles); the complete
 * suites run in CI and with --all.
 * @param {string[]} files Changed repo-relative paths.
 * @param {{changedText?: (file: string) => string|null, full?: boolean}} [options]
 * @returns {Map<string, object>} Selected gates and their explanations.
 */
function selectGates(files, options = {}) {
	const selected = new Map();
	for (const rule of RULES) {
		const hits = files.filter(rule.match);
		if (hits.length > 0) selected.set(rule.gate, { why: rule.why, sample: hits.slice(0, 3) });
	}
	if (files.length === 0) return omitCoveredGates(selected);
	const { inventory } = loadFeatureContext();
	const always = Features.alwaysCheckIds(inventory);
	selected.set('cross-cutting', {
		why: 'ratchets, alias parity, i18n keys, structure plan, generated drift and other repository-wide checks run for every change, because a change anywhere can move them',
		sample: [`${always.length} "always" checks of the JS feature inventory`]
	});
	const features = changedFeatures(files, options.changedText);
	if (features.length > 0) {
		const why = `feature ${features.join(', ')} changed; its tests run on every OS`;
		for (const gate of FEATURE_DRIVER_GATES)
			if (!selected.has(gate)) selected.set(gate, { why, sample: features });
		const ids = new Set();
		for (const domain of features)
			for (const check of Features.featureJsChecks(inventory, domain))
				if (check.always !== true) ids.add(check.id);
		if (ids.size > 0)
			selected.set('feature-js', {
				why: `the JS checks of feature ${features.join(', ')}`,
				sample: [...ids].slice(0, 3),
				checks: [...ids]
			});
	}
	return options.full
		? omitCoveredGates(selected)
		: scopeGates(selected, files, options.changedText, inventory);
}

/**
 * Narrows the selected driver suites and the JS gate to the tests that cover
 * the change. A driver gate keeps the test files of driverTestScope; the JS gate
 * keeps the feature checks and the checks that read a changed file.
 * @param {Map<string, object>} selected Gates chosen by the rules and features.
 * @param {string[]} files Changed repo-relative paths.
 * @param {(file: string) => string|null} [changedText] Changed lines of a file.
 * @param {object} inventory Loaded JS inventory.
 * @returns {Map<string, object>} The same gates, scoped.
 */
function scopeGates(selected, files, changedText, inventory) {
	const { tests, unscoped } = driverTestScope(files, changedText);
	for (const gate of FEATURE_DRIVER_GATES) {
		const info = selected.get(gate);
		if (!info) continue;
		const driver = DRIVER_OF_GATE[gate];
		info.files = [...tests.get(driver)].sort();
		info.unscoped = unscoped.get(driver);
	}
	// The whole-tree format check stays in CI; the change's own files are checked.
	if (selected.has('format')) selected.get('format').changedOnly = true;
	const js = selected.get('js');
	if (js) {
		// A selected js gate stands in for the cross-cutting gate
		// (omitCoveredGates), so its scoped list carries the always-run checks:
		// without them a change the js rule matched ran no ratchet at all.
		const ids = new Set([
			...(selected.get('feature-js')?.checks || []),
			...jsChecksForFiles(inventory, files),
			...Features.alwaysCheckIds(inventory)
		]);
		js.checks = inventory.checks.filter((check) => ids.has(check.id)).map((check) => check.id);
		js.sample = js.checks.slice(0, 3);
	}
	return omitCoveredGates(selected);
}

/**
 * Reads the changed lines of one file, for multi-feature data files.
 * @param {string|null} range Git range, or null for the working tree.
 * @returns {(file: string) => string} Reader of added and removed lines.
 */
function diffTextReader(range) {
	return (file) => {
		const args = range
			? ['diff', '-U0', '--no-color', '--end-of-options', range, '--', file]
			: ['diff', '-U0', '--no-color', 'HEAD', '--', file];
		const out = execFileSync('git', args, {
			cwd: REPO_ROOT,
			encoding: 'utf8',
			maxBuffer: 1 << 26,
			stdio: ['ignore', 'pipe', 'pipe']
		});
		return out
			.split('\n')
			.filter((line) => /^[+-]/.test(line) && !/^(\+\+\+|---) /.test(line))
			.join('\n');
	};
}

/**
 * Avoid repeating a standalone check already executed by a selected suite.
 * @param {Map} gates Selected commands and their explanations.
 * @returns {Map} The same selection with proven duplicate commands removed.
 */
function omitCoveredGates(gates) {
	for (const gate of gates.keys()) {
		const owner = GATE_COMMANDS[gate]?.coveredBy;
		if (owner && gates.has(owner)) gates.delete(gate);
	}
	return gates;
}

// ==================================================
// ==================================================
// ======= 4/ Running the selected gates ============
// ==================================================
// ==================================================

function findAhk() {
	return AHK_CANDIDATES.find((p) => fs.existsSync(p)) || null;
}

/**
 * npm is a .cmd shim on Windows, and Node 20+ refuses to spawn one without a
 * shell (the CVE-2024-27980 hardening). Without shell:true the call fails to
 * start and reports a null status, which reads as "the gate failed" even though
 * the gate never ran — a false red is as damaging here as a false green.
 */
// The change scope file of this run, passed to every npm gate it spawns.
let changeScopeFile = null;

// The checkout a gate runs in: this one, or the base of the change while a red
// gate is re-run there (runBaseline).
let gateRoot = REPO_ROOT;

function runNpm(script, extra = [], env = {}) {
	const scope = changeScopeFile ? { VERIFY_CHANGE_SCOPE: changeScopeFile } : {};
	return spawnSync('npm', ['run', script, ...(extra.length > 0 ? ['--', ...extra] : [])], {
		cwd: gateRoot,
		stdio: 'inherit',
		shell: true,
		...(changeScopeFile || Object.keys(env).length > 0
			? { env: { ...process.env, ...scope, ...env } }
			: {})
	});
}

// How each gate is actually executed. A TABLE rather than a switch so a test can
// assert that every rule above resolves to a real command without spawning any of
// them: a rule whose gate has no entry here selects silently and runs nothing,
// which is indistinguishable from "the gate passed".
// Explicit full audits use this same inventory and order: generated writers
// in the JS gate finish before any Lua driver readers execute.
// On a Windows host the Lua end-to-end runners go through WSL, which reads the
// checkout over the Windows file bridge: on 2026-12-17 the macOS one took 52 min
// and the Linux one 10 min with 25 daemon scenarios missing their SCREEN line.
// CI runs both on their own OS.
const WSL_E2E_DEFERRAL =
	'the Lua end-to-end runner needs its own OS (through WSL it took 10 to 52 min and lost daemon screen lines); CI runs it';
const GATE_COMMANDS = {
	format: { npm: 'format:check' },
	'ahk-encoding': { npm: 'test:ahk-encoding' },
	'ahk-loop-capture': { npm: 'test:ahk-loop-capture', coveredBy: 'js' },
	'report-style': { npm: 'lint:conventions:strict', coveredBy: 'js' },
	'windows-exe-surface': { npm: 'test:windows-exe-av-surface', coveredBy: 'js' },
	js: { npm: 'test:js' },
	'macos-tooltip-canvas': { npm: 'test:macos-tooltip-canvas' },
	'swift-launcher': { npm: 'test:macos-swift-launcher' },
	'xkb-python': { npm: 'test:xkb' },
	hs: { npm: 'test:hs' },
	'hs-e2e': { npm: 'test:hs:e2e', windowsDeferral: WSL_E2E_DEFERRAL },
	linux: { npm: 'test:linux' },
	'linux-e2e': { npm: 'test:linux:e2e', windowsDeferral: WSL_E2E_DEFERRAL },
	'linux-xkb-source': { npm: 'test:linux:xkb-source' },
	'linux-http-stream': { npm: 'test:linux:http-stream' },
	'linux-network-runtime': { npm: 'test:linux:network-runtime' },
	'go-route-plan': { npm: 'test:go-route-plan' },
	'go-proxy-relay': { npm: 'test:go-proxy-relay' },
	'windows-proxy-relay-e2e': { npm: 'test:windows-proxy-relay-e2e', platform: 'win32' },
	'windows-proxy-override-e2e': { npm: 'test:windows-proxy-override-e2e', platform: 'win32' },
	'perplexity-agent-e2e': { npm: 'test:perplexity-agent-e2e', platform: 'win32' },
	'linux-nix-native': { npm: 'test:linux:nix-native', platform: 'linux' },
	'linux-updater-temp-native': { npm: 'test:linux:updater-temp-native', platform: 'linux' },
	'linux-updater-archive-native': { npm: 'test:linux:updater-archive-native', platform: 'linux' },
	'linux-archive-source-controls': { npm: 'test:linux:archive-source-controls', platform: 'linux' },
	'linux-managed-http-native': { npm: 'test:linux:managed-http-native', platform: 'linux' },
	'linux-window-switch': { npm: 'test:linux:window-switch', platform: 'linux' },
	'linux-runtime-native': { npm: 'test:linux:runtime-native' },
	'linux-portable-network-native': { npm: 'test:linux:portable-network-native' },
	'linux-fd-sha256-native': { npm: 'test:linux:fd-sha256-native' },
	'ahk-parse': { npm: 'test:ahk-parse' },
	// Both run a subset of test:js, so a selected js gate makes them duplicates.
	'cross-cutting': { npm: 'test:js:always', coveredBy: 'js' },
	'feature-js': { npm: 'test:js', checks: true, coveredBy: 'js' },
	'ahk-suite': { ahk: 'run_all.ahk' },
	'ahk-e2e': { ahk: 'e2e/run_e2e.ahk' }
};

/**
 * Writes a --files list for a driver runner: one path per line, relative to
 * the runner's base folder below the application root.
 * @param {string} gate Gate name, for the file name.
 * @param {string[]} files Repo-relative test files.
 * @param {string} base Folder below the application root the paths are relative to.
 * @returns {string} The list file path.
 */
function writeTestList(gate, files, base) {
	const prefix = `${Features.APP_ROOT}/${base}/`;
	const lines = files.map((file) => {
		if (!file.startsWith(prefix)) throw new Error(`${file} is not below ${prefix}`);
		return file.slice(prefix.length);
	});
	const listFile = path.join(os.tmpdir(), `verify_change_${gate}_${process.pid}_${Date.now()}.txt`);
	fs.writeFileSync(listFile, `${lines.join('\n')}\n`, 'utf8');
	return listFile;
}

/**
 * Starts the listed test files of a Lua driver in the background, its output in
 * a log file, so that it runs while the other gates do. The shard runner
 * (run-lua-shards.cjs) reports which files are red, or why the host cannot run
 * the suite, in which case the gate is skipped with that reason and CI runs it.
 * @param {string} gate hs or linux.
 * @param {string[]} files Repo-relative test files of that driver.
 * @returns {{result: Promise<object>, log: string, child: object}}
 *   The spawnSync-like outcome, the log path and the running process.
 */
function startLuaFiles(gate, files) {
	const driver = DRIVER_OF_GATE[gate];
	const listFile = writeTestList(gate, files, driver);
	const log = path.join(os.tmpdir(), `verify_change_${gate}_${process.pid}_${Date.now()}.log`);
	const report = `${log}.json`;
	const out = fs.openSync(log, 'w');
	const child = spawn(
		process.execPath,
		[
			path.join(__dirname, 'run-lua-shards.cjs'),
			`--driver=${driver}`,
			`--files=${listFile}`,
			`--report=${report}`
		],
		{ cwd: REPO_ROOT, stdio: ['ignore', out, out], windowsHide: true }
	);
	fs.closeSync(out);
	const result = new Promise((resolve) => {
		// The close event waits for the foreground gates, which block the event
		// loop; the log's last write is when the suite actually finished.
		const finishedAt = () => fs.statSync(log).mtimeMs;
		child.on('error', (error) => resolve({ error, finishedAt: finishedAt() }));
		child.on('close', (status, signal) => {
			const outcome = fs.existsSync(report) ? JSON.parse(fs.readFileSync(report, 'utf8')) : {};
			resolve({ status, signal, finishedAt: finishedAt(), ...outcome });
		});
	}).finally(() => {
		for (const file of [listFile, report]) fs.rmSync(file, { force: true });
	});
	return { result, log, child };
}

/**
 * Runs JS checks with a private timing journal, so a red run names its red
 * checks (change-verdict.cjs reads the journals).
 * @param {string} script npm script running run-js-suite.cjs.
 * @param {string[]} [extra] Runner arguments.
 * @returns {object} spawnSync result with its journal directory.
 */
function runJsChecks(script, extra = []) {
	const journal = fs.mkdtempSync(path.join(os.tmpdir(), 'verify-change-js-'));
	return { ...runNpm(script, extra, { RUNNER_TEMP: journal }), journal };
}

function runGate(gate, info = {}) {
	const spec = GATE_COMMANDS[gate];
	// Fail loudly instead of reporting a pass for a gate nobody wired up.
	if (!spec) {
		return {
			error: new Error(`gate "${gate}" has no command in GATE_COMMANDS`)
		};
	}
	if (spec.windowsDeferral && process.platform === 'win32')
		return { skipped: spec.windowsDeferral };
	if (spec.platform && spec.platform !== process.platform)
		return {
			skipped: `${gate} requires ${spec.platform}; mandatory native CI remains unexecuted here`
		};
	if (Array.isArray(info.files)) {
		if (info.files.length === 0)
			return {
				skipped: `no ${DRIVER_OF_GATE[gate]} test covers ${info.unscoped?.length ? info.unscoped.join(', ') : 'this change'}; the complete suite runs in CI`
			};
		if (gate !== 'ahk-suite') return { error: new Error(`${gate} runs in the background`) };
	}
	if (gate === 'js' && Array.isArray(info.checks)) {
		if (info.checks.length === 0)
			return {
				skipped:
					'no JS check reads the changed files; the always-run checks ran, the complete JS suite runs in CI'
			};
		return runJsChecks(spec.npm, [`--checks=${info.checks.join(',')}`, '--jobs=auto']);
	}
	if (gate === 'format' && info.changedOnly) return runNpm('format:check:changed');
	if (spec.checks) {
		if (!Array.isArray(info.checks) || info.checks.length === 0)
			return { error: new Error(`gate "${gate}" was selected without its checks`) };
		return runJsChecks(spec.npm, [`--checks=${info.checks.join(',')}`, '--jobs=auto']);
	}
	if (gate === 'cross-cutting') return runJsChecks(spec.npm);
	if (spec.npm) return runNpm(spec.npm);
	const ahk = findAhk();
	if (!ahk) return { skipped: 'AutoHotkey v2 not installed on this machine' };
	// Parser errors occur before script-level diagnostics can run. Keep both
	// native gates noninteractive and route that failure to the inherited receipt.
	const args = ['/ErrorStdOut', spec.ahk];
	const options = {
		cwd: path.join(gateRoot, repoRel('ergoptia'), 'windows', 'tests'),
		stdio: 'inherit',
		windowsHide: true
	};
	// A scoped suite loads the whole runner (about 20 s) and runs the listed files.
	const filesList = Array.isArray(info.files)
		? writeTestList(gate, info.files, 'windows/tests')
		: null;
	if (filesList) args.push(`--files=${filesList}`);

	const resultsFile = path.join(
		os.tmpdir(),
		`ergopti_ahk_manifest_${process.pid}_${Date.now()}.tap`
	);
	const result = spawnSync(ahk, args, {
		...options,
		env: { ...process.env, ERGOPTI_AHK_RESULTS_FILE: resultsFile }
	});
	let manifest;
	try {
		const validate = gate === 'ahk-e2e' ? validateAhkE2eManifest : validateAhkSuiteManifest;
		manifest = validate(fs.readFileSync(resultsFile, 'utf8'));
	} catch (error) {
		manifest = {
			complete: false,
			planned: 0,
			executed_count: 0,
			errors: [error.message]
		};
	} finally {
		try {
			fs.rmSync(resultsFile, { force: true });
			if (filesList) fs.rmSync(filesList, { force: true });
		} catch {
			/* best-effort temp cleanup */
		}
	}
	if (manifest.complete) {
		console.log(
			`verify-change: AHK execution manifest complete (${manifest.executed_count}/${manifest.planned}).`
		);
		return result;
	}
	console.error(
		`verify-change: AHK execution manifest incomplete (${manifest.executed_count}/${manifest.planned}).`
	);
	for (const error of manifest.errors.slice(0, 20)) console.error(`  - ${error}`);
	return result.status === 0 ? { ...result, status: 1 } : result;
}

// The exit status of a run stopped by Ctrl+C or a kill, as a shell reports SIGINT.
const INTERRUPTED_EXIT = 130;
// Exit statuses of a child stopped from outside: 128 + SIGINT, SIGTERM or
// SIGKILL from a POSIX shell, and Windows' STATUS_CONTROL_C_EXIT.
const INTERRUPTED_STATUSES = new Set([130, 137, 143, 0xc000013a]);

/**
 * Whether a gate was stopped from outside rather than failing on its own; the
 * run must then end at once with a failing status, so that a pre-push hook that
 * is interrupted never lets the push through.
 * @param {object} result spawnSync-like result.
 * @returns {boolean} Whether the gate was interrupted.
 */
function wasInterrupted(result) {
	return Boolean(result.signal) || INTERRUPTED_STATUSES.has(result.status);
}

/**
 * Classifies a gate outcome without pretending a red proves causality. A gate
 * selected by the current diff is a candidate regression; an extra full-audit
 * gate is baseline/history until separately reproduced against the baseline.
 * Failure to start is environmental, not a test assertion.
 * @param {string} gate Gate name.
 * @param {object} result spawnSync-like result.
 * @param {boolean} selectedByChange Whether the current diff requires the gate.
 * @returns {{kind: string, blockingInDiagnosis: boolean, detail: string}}
 */
function classifyGateResult(gate, result, selectedByChange) {
	if (result.preExisting) {
		return { kind: 'pre-existing', blockingInDiagnosis: false, detail: result.preExisting };
	}
	if (result.skipped) {
		return {
			kind: 'environment-deferral',
			blockingInDiagnosis: false,
			detail: result.skipped
		};
	}
	if (result.error || result.status === null) {
		return {
			kind: 'environment-failure',
			blockingInDiagnosis: selectedByChange,
			detail: result.error ? result.error.message : `${gate} process did not start`
		};
	}
	if (result.status === 0) return { kind: 'pass', blockingInDiagnosis: false, detail: '' };
	if (selectedByChange) {
		return {
			kind: 'candidate-regression',
			blockingInDiagnosis: true,
			detail:
				'this gate covers the current diff; inspect the exact assertion before attributing causality'
		};
	}
	return {
		kind: 'baseline-or-history',
		blockingInDiagnosis: false,
		detail:
			'this full-audit gate is not selected by the current diff; reproduce it against the baseline before blocking a scoped change'
	};
}

// ==================================================
// ==================================================
// ======= 5/ Entry point ===========================
// ==================================================
// ==================================================

function main() {
	const args = process.argv.slice(2);
	const planOnly = args.includes('--plan');
	// A plan executes nothing, so only a run must match the CI toolchain.
	if (!planOnly) requireCiEquivalentHost('verify-change');
	const all = args.includes('--all');
	const diagnose = args.includes('--diagnose');
	const range = (args.find((a) => a.startsWith('--range=')) || '').replace('--range=', '') || null;
	// The pre-push hook reruns only part of a reused verdict (push-verdict.cjs)
	// and records the gates a passing run executed.
	const onlyArg = args.find((a) => a.startsWith('--only-gates='));
	const verdictOut = (args.find((a) => a.startsWith('--verdict-out=')) || '').slice(
		'--verdict-out='.length
	);
	const passed = (code, ran) => {
		if (code === 0 && verdictOut)
			fs.writeFileSync(verdictOut, JSON.stringify({ gates: [...ran].sort() }) + '\n', 'utf8');
		return code;
	};
	if (diagnose && !all) {
		console.error('verify-change: --diagnose is a full-audit classifier and requires --all.');
		return 2;
	}

	// A pushed range must name only scopes of the closed list: a commit rebased
	// from before the list never met the commit-msg hook, and CI would refuse it.
	if (range) {
		const refusals = commitScopes.refuseSubjects(commitScopes.rangeSubjects(range, execFileSync));
		if (refusals.length > 0) {
			console.error('verify-change: commit subjects outside the closed scope list:');
			for (const r of refusals) console.error(`   - ${r}`);
			console.error('Reword them (npm run lint:commit-scopes -- --list shows the scopes).');
			return 1;
		}
	}

	const files = changedFiles(range);
	if (!all && files.length === 0) {
		console.log('verify-change: nothing changed — nothing to verify.');
		return passed(0, []);
	}

	if (files.length > 0) {
		console.log(`verify-change: ${files.length} changed file(s).`);
		const problems = [...checkTestsAreRegistered(files), ...checkScannedSymbolsExist(files)];
		if (problems.length > 0) {
			console.error(
				'\n  SILENT-FAILURE PRE-CHECKS FAILED — these would not have shown up as a red suite:\n'
			);
			for (const p of problems) console.error(`   - ${p}`);
			console.error('');
			return 1;
		}
		console.log('verify-change: silent-failure pre-checks passed.');
	}

	const changeGates = selectGates(files, { changedText: diffTextReader(range) });
	let gates = all
		? omitCoveredGates(new Map(Object.keys(GATE_COMMANDS).map((gate) => [gate, {}])))
		: changeGates;
	if (onlyArg !== undefined) {
		const wanted = onlyArg.slice('--only-gates='.length).split(',').filter(Boolean);
		const unknown = wanted.filter((gate) => !gates.has(gate));
		if (unknown.length > 0) {
			console.error(
				`verify-change: --only-gates names gates this change does not select: ${unknown.join(', ')}.`
			);
			return 2;
		}
		gates = new Map([...gates].filter(([gate]) => wanted.includes(gate)));
		console.log(
			`verify-change: running only ${wanted.length ? wanted.join(', ') : 'no gate'} (--only-gates).`
		);
	}

	if (gates.size === 0) {
		console.log('verify-change: no gate matches these files. Run with --all if in doubt.');
		return passed(0, []);
	}

	console.log('\n  Gates required by this change:');
	for (const [gate, info] of gates) {
		console.log(`   - ${gate}${info.why ? `  (${info.why})` : ''}`);
		if (info.sample) console.log(`       e.g. ${info.sample.join(', ')}`);
		if (!all && info.files)
			console.log(
				`       ${info.files.length} test file(s) of this change; the complete suite runs in CI and with --all`
			);
		if (!all && info.unscoped?.length)
			console.log(`       no test names ${info.unscoped.join(', ')}`);
		if (!all && gate === 'js' && info.checks)
			console.log(`       ${info.checks.length} JS check(s) read the changed files`);
	}
	console.log('');
	if (range) printCiImpact(files);
	if (planOnly) return 0;

	// The literal ratchets count the changed files only; a full audit counts all.
	const scopeFile = all ? null : writeChangeScope(files);
	try {
		// Every gate that reads the scope file runs before runGates returns; only
		// the background Lua suites, which do not read it, may still be running.
		// A scoped run blocks only on the reds the change introduced.
		const baseline = all ? null : baselineContext(range ? range.split(/\.{2,3}/)[0] : 'HEAD');
		const outcome = runGates(gates, changeGates, diagnose, baseline);
		return outcome instanceof Promise
			? outcome.then((code) => passed(code, gates.keys()))
			: passed(outcome, gates.keys());
	} finally {
		if (scopeFile) {
			fs.rmSync(scopeFile, { force: true });
			changeScopeFile = null;
		}
	}
}

/**
 * Prints the native CI lanes the pushed range will run, from the planner CI
 * itself uses (a dev push measures each lane from its last green verdict, so
 * CI may run more lanes than this range alone needs, never fewer).
 * @param {string[]} files Changed repo-relative paths of the range.
 */
function printCiImpact(files) {
	const plan = Impact.planImpact(files, Impact.repositoryPorts(files));
	console.log('  CI lanes this range affects (Common always runs):');
	// No "   - " bullet: plan readers parse those lines as gates.
	for (const lane of Impact.LANES)
		console.log(`     ${lane}: ${plan.lanes[lane] ? 'runs' : 'skipped'} (${plan.reasons[lane]})`);
	if (plan.features.length) console.log(`     features: ${plan.features.join(', ')}`);
	console.log('');
}

/**
 * Writes the changed paths for the literal ratchet engine
 * for VERIFY_CHANGE_SCOPE, which every npm gate this run spawns receives.
 * @param {string[]} files Changed repo-relative paths.
 * @returns {string} The scope file path.
 */
function writeChangeScope(files) {
	const scopeFile = path.join(os.tmpdir(), `verify_change_scope_${process.pid}_${Date.now()}.txt`);
	fs.writeFileSync(scopeFile, files.map((file) => `${file}\0`).join(''), 'utf8');
	changeScopeFile = scopeFile;
	return scopeFile;
}

// The gates that run JS checks and name their red checks in timing journals.
const JS_GATES = new Set(['js', 'cross-cutting', 'feature-js']);

/** Whether a gate ran and did not pass. */
function isRed(res) {
	return !res.skipped && !res.preExisting && !(res.status === 0 && !res.signal && !res.error);
}

/**
 * Re-runs red results on the base of the change, in a temporary worktree
 * checked out on first use and removed by dispose().
 * @param {string} baseRef Base commit of the change.
 * @returns {object} The baseline runners and dispose().
 */
/**
 * Where a file of the change sits in the base, through the base's own paths
 * manifest: below the longest root or anchor holding it, at that id's base
 * value. A folder move leaves every file at another path in the base, so a red
 * test file is compared with its base self, not refused as new.
 * @param {string} file Repository-relative path in the change.
 * @param {Record<string, string>} currentIds The change's resolved path ids.
 * @param {Record<string, string>} baseIds The base's resolved path ids.
 * @returns {string} Its repository-relative path in the base.
 */
function basePath(file, currentIds, baseIds) {
	let best = null;
	for (const [id, value] of Object.entries(currentIds))
		if (
			Object.hasOwn(baseIds, id) &&
			(file === value || file.startsWith(`${value}/`)) &&
			(!best || value.length > best.value.length)
		)
			best = { id, value };
	return best ? baseIds[best.id] + file.slice(best.value.length) : file;
}

function baselineContext(baseRef) {
	let base = null;
	let baseIds = null;
	// A base that cannot be checked out proves nothing: every red then blocks.
	let unavailable = null;
	const root = () => {
		if (unavailable) throw unavailable;
		if (base === null) {
			console.log(
				`verify-change: checking ${baseRef} out to re-run the red results on the base...`
			);
			try {
				base = Verdict.createBaseWorktree(REPO_ROOT, baseRef);
			} catch (error) {
				unavailable = error;
				console.error(
					`verify-change: the base cannot be checked out (${error.message}); its reds block.`
				);
				throw error;
			}
		}
		return base.root;
	};
	/** A file of the change at its place in the base. */
	const inBase = (baseRoot, file) => {
		if (baseIds === null)
			baseIds = resolveIds(JSON.parse(fs.readFileSync(path.join(baseRoot, MANIFEST_REL), 'utf8')));
		return path.join(baseRoot, basePath(file, REPO_IDS, baseIds));
	};
	return {
		/** Runs JS checks on the base; a check the base lacks is unknown there. */
		js(ids) {
			let baseRoot;
			try {
				baseRoot = root();
			} catch {
				return { failed: [], unknown: ids };
			}
			const { loadInventory } = require(
				path.join(baseRoot, ...repoRel('tools.test', 'lib', 'js-feature-inventory.cjs').split('/'))
			);
			const known = new Set(loadInventory(baseRoot).checks.map((check) => check.id));
			const present = ids.filter((id) => known.has(id));
			const unknown = ids.filter((id) => !known.has(id));
			if (present.length === 0) return { failed: [], unknown };
			const journal = fs.mkdtempSync(path.join(os.tmpdir(), 'verify-change-base-js-'));
			spawnSync(
				process.execPath,
				[
					path.join(baseRoot, ...repoRel('tools.test', 'run-js-suite.cjs').split('/')),
					`--checks=${present.join(',')}`
				],
				{
					cwd: baseRoot,
					stdio: 'inherit',
					env: { ...isolatedGitEnv(), RUNNER_TEMP: journal }
				}
			);
			return { failed: Verdict.redChecksFromJournals(journal), unknown };
		},
		/**
		 * Runs lists of test files of a Lua gate on the base, each list in its own
		 * runner process. A list the base cannot run whole is unknown there.
		 * @param {string} gate Lua gate name.
		 * @param {string[][]} lists Repo-relative test files of the change.
		 * @returns {Promise<{red: string[], unknown: boolean}[]>} One result per list.
		 */
		async lua(gate, lists) {
			const unknown = { red: [], unknown: true };
			let baseRoot;
			try {
				baseRoot = root();
			} catch {
				return lists.map(() => unknown);
			}
			const app = inBase(baseRoot, Features.APP_ROOT);
			const runnable =
				fs.existsSync(path.join(app, '_shared', 'tests', 'lua', 'core', 'runner_files.lua')) &&
				lists.map((files) => files.every((file) => fs.existsSync(inBase(baseRoot, file))));
			if (!runnable || !runnable.includes(true)) return lists.map(() => unknown);
			const driver = DRIVER_OF_GATE[gate];
			const outcome = await runLuaShards({
				driver,
				driverRoot: path.join(app, driver),
				lists: lists.filter((_, index) => runnable[index]).map((files) => inDriver(gate, files)),
				jobs: hostJobs(),
				receipt: false
			});
			if (outcome.skipped) return lists.map(() => unknown);
			const ran = [...outcome.shards];
			return lists.map((files, index) => {
				if (!runnable[index]) return unknown;
				const shard = ran.shift();
				if (shard.status === null) return unknown;
				const named = redModulesOfLog(shard.output);
				const red = files.filter((_, at) => named.has(moduleOf(shard.files[at])));
				// A lone file's exit status is its verdict even when no line names it.
				return {
					red: files.length === 1 && shard.status !== 0 ? [...files] : red,
					unknown: false
				};
			});
		},
		/** Runs one whole gate on the base; one the base cannot run is unknown there. */
		gate(gate, info) {
			const unknown = { failed: [], unknown: [gate] };
			let baseRoot;
			try {
				baseRoot = root();
			} catch {
				return unknown;
			}
			if (
				Array.isArray(info.files) &&
				info.files.some((file) => !fs.existsSync(inBase(baseRoot, file)))
			)
				return unknown;
			const spec = GATE_COMMANDS[gate];
			const script = gate === 'format' && info.changedOnly ? 'format:check:changed' : spec.npm;
			if (script) {
				const scripts =
					JSON.parse(fs.readFileSync(path.join(baseRoot, 'package.json'), 'utf8')).scripts || {};
				if (!scripts[script]) return unknown;
			}
			if (Array.isArray(info.files)) {
				const framework = path.join(
					inBase(baseRoot, Features.APP_ROOT),
					'windows',
					'tests',
					'test_framework.ahk'
				);
				if (
					!fs.existsSync(framework) ||
					!fs.readFileSync(framework, 'utf8').includes('_AHK_FILES_LIST')
				)
					return unknown;
			}
			const saved = gateRoot;
			gateRoot = baseRoot;
			let res;
			try {
				res = runGate(gate, info);
			} finally {
				gateRoot = saved;
			}
			if (res.skipped || res.error || wasInterrupted(res)) return unknown;
			return { failed: isRed(res) ? [gate] : [], unknown: [] };
		},
		dispose() {
			if (base !== null) base.dispose();
			base = null;
		}
	};
}

/**
 * The names a Lua runner lists files under: relative to the driver folder.
 * @param {string} gate Lua gate name.
 * @param {string[]} files Repo-relative test files.
 * @returns {string[]}
 */
function inDriver(gate, files) {
	const prefix = `${Features.APP_ROOT}/${DRIVER_OF_GATE[gate]}/`;
	return files.map((file) => file.slice(prefix.length));
}

/**
 * Re-runs files of a Lua gate on the change, each alone in its own process.
 * @param {string} gate Lua gate name.
 * @param {string[]} files Repo-relative test files.
 * @returns {Promise<string[]>} The files red alone.
 */
async function luaFilesRedAlone(gate, files) {
	console.log(`verify-change: re-running ${files.length} red ${gate} test file(s) alone...`);
	const driver = DRIVER_OF_GATE[gate];
	const { shards } = await runLuaShards({
		driver,
		driverRoot: path.join(REPO_ROOT, Features.APP_ROOT, driver),
		lists: inDriver(gate, files).map((file) => [file]),
		jobs: hostJobs()
	});
	return files.filter((_, index) => shards[index].red.length > 0);
}

/**
 * Turns a red Lua gate into the verdict of change-verdict.cjs, file by file:
 * only the red files are re-run, alone and on the base.
 * @param {string} gate Lua gate name.
 * @param {object} info Its selection.
 * @param {object} res Its red result, with the shards that ran.
 * @param {object} baseline baselineContext().
 * @param {(gate: string, files: string[]) => Promise<string[]>} [redAlone]
 *   Re-runs files on the change; answers those red alone.
 * @returns {Promise<object>} A red result, or one carrying preExisting.
 */
async function judgeLuaRed(gate, info, res, baseline, redAlone = luaFilesRedAlone) {
	const prefix = `${Features.APP_ROOT}/${DRIVER_OF_GATE[gate]}/`;
	const repoPaths = (files) => files.map((file) => prefix + file);
	// A runner that died before its report leaves every file of the change red.
	const shards = res.shards
		? res.shards.map(({ files, red }) => ({ files: repoPaths(files), red: repoPaths(red) }))
		: [{ files: info.files, red: info.files }];
	// A red run whose shards are all green failed outside any file: it blocks.
	if (shards.every((shard) => shard.red.length === 0)) return res;
	return conclude(
		gate,
		res,
		await Verdict.classifyLuaFiles({
			shards,
			redAlone: (files) => redAlone(gate, files),
			baseline: (lists) => baseline.lua(gate, lists)
		})
	);
}

/** Prints a verdict; only the reds the change introduced keep the gate red. */
function conclude(gate, res, verdict) {
	const lines = Verdict.describeVerdict(verdict);
	for (const line of lines) console.log(`  ${gate}: ${line}`);
	if (verdict.blocking.length > 0) return { ...res, status: res.status || 1 };
	return { preExisting: lines.join('; ') || 'every red result was explained' };
}

/**
 * Turns a red gate into the verdict of change-verdict.cjs: JS gates per red
 * check (missing prerequisite, re-run alone, base), other gates as a whole
 * (base). Only reds the change introduced keep the gate red.
 * @param {string} gate Gate name.
 * @param {object} info Its selection.
 * @param {object} res Its red result.
 * @param {object} baseline baselineContext().
 * @returns {object} A red result, or one carrying preExisting.
 */
function judgeRed(gate, info, res, baseline) {
	let verdict;
	if (JS_GATES.has(gate) && res.journal) {
		const red = Verdict.redChecksFromJournals(res.journal);
		// A red run that names no red check failed outside any check: it blocks.
		if (red.length === 0) return res;
		const { inventory } = loadFeatureContext();
		verdict = Verdict.classifyFailures({
			failed: red,
			requiresOf: (id) => inventory.checks.find((check) => check.id === id)?.requires || [],
			missing: (names) => missingPrerequisites(names),
			retry: (ids) => {
				console.log(`verify-change: re-running ${ids.length} red JS check(s) alone...`);
				const again = runJsChecks('test:js', [`--checks=${ids.join(',')}`]);
				return again.status === 0 ? [] : Verdict.redChecksFromJournals(again.journal);
			},
			baseline: (ids) => baseline.js(ids)
		});
	} else
		verdict = Verdict.classifyFailures({
			failed: [gate],
			requiresOf: () => [],
			missing: () => [],
			retry: null,
			baseline: () => baseline.gate(gate, info)
		});
	return conclude(gate, res, verdict);
}

// Gates whose scoped run starts before the others and runs beside them.
const BACKGROUND_GATES = ['hs', 'linux'];
// Lines of a passing background log echoed; a failing one is echoed whole.
const BACKGROUND_TAIL_LINES = 12;

/**
 * Echoes a background gate's log once it has finished, and removes it.
 * @param {string} gate Gate name.
 * @param {string} log Log file.
 * @param {object} res Its outcome.
 */
function printBackgroundLog(gate, log, res) {
	const lines = fs
		.readFileSync(log, 'utf8')
		.split(/\r?\n/)
		.filter((line) => !line.startsWith('# lua_timing '));
	const passed = res.status === 0 && !res.signal;
	const shown = passed ? lines.slice(-BACKGROUND_TAIL_LINES) : lines;
	console.log(`  --- ${gate} output${passed ? ` (last ${shown.length} lines)` : ''} ---`);
	for (const line of shown) console.log(`  ${line}`);
	fs.rmSync(log, { force: true });
}

/**
 * Runs the selected gates and reports their verdict. The scoped Lua suites start
 * first and run beside the other gates; their verdicts are read last. With no
 * background suite the run stays synchronous.
 * @param {Map<string, object>} gates Gates to run.
 * @param {Map<string, object>} changeGates Gates the change itself selected.
 * @param {boolean} diagnose Whether to classify full-audit reds.
 * @param {object|null} [baseline] baselineContext() of a scoped run: a red gate
 *   then blocks only on reds the change introduced (judgeRed).
 * @returns {number|Promise<number>} Process exit status.
 */
function runGates(gates, changeGates, diagnose, baseline = null) {
	let failed = 0;
	let diagnosticBlockers = 0;
	const classifications = [];
	const runStarted = Date.now();
	const background = new Map();
	let slots = null;
	for (const gate of BACKGROUND_GATES) {
		const info = gates.get(gate);
		if (info && Array.isArray(info.files) && info.files.length > 0) {
			// Two runners or more then share the host's cores (job-slots.cjs).
			if (slots === null) {
				slots = startSlotServer();
				process.env[ADDRESS_VARIABLE] = slots.address;
			}
			background.set(gate, startLuaFiles(gate, info.files));
			console.log(
				`verify-change: ${gate} started in the background (${info.files.length} test file(s)).`
			);
		}
	}
	const stopBackground = () => {
		for (const run of background.values())
			if (run.child && run.child.exitCode === null) run.child.kill();
	};
	// Ctrl+C or a kill while a background suite runs ends every suite and fails.
	if (background.size > 0)
		for (const signal of ['SIGINT', 'SIGTERM', 'SIGHUP'])
			process.once(signal, () => {
				stopBackground();
				console.error(
					`\nverify-change: ${signal} received; no further gate runs and the change is not verified.`
				);
				process.exit(INTERRUPTED_EXIT);
			});
	/** Records one gate outcome; returns false when the run must stop. */
	const record = (gate, res, started) => {
		// A background suite's time is its own run, not the wait for it.
		const seconds = (((res.finishedAt || Date.now()) - started) / 1000).toFixed(1);
		// A full audit may run a selected standalone check through its parent
		// suite. Its failure still covers this change and cannot be exonerated.
		const coversChange =
			changeGates.has(gate) ||
			[...changeGates.keys()].some((changedGate) => GATE_COMMANDS[changedGate]?.coveredBy === gate);
		if (wasInterrupted(res)) {
			stopBackground();
			console.error(
				`\nverify-change: ${gate} was interrupted after ${seconds} s; no further gate runs and the change is not verified.`
			);
			return false;
		}
		const classification = classifyGateResult(gate, res, coversChange);
		classifications.push({ gate, seconds, ...classification });
		if (classification.kind === 'environment-deferral')
			console.log(`  skipped: ${classification.detail}`);
		else if (classification.kind === 'pre-existing')
			console.log(`  not introduced by this change: ${classification.detail}`);
		else if (classification.kind !== 'pass') {
			failed += 1;
			if (classification.blockingInDiagnosis) diagnosticBlockers += 1;
			console.error(`  ${gate} ${classification.kind.toUpperCase()}: ${classification.detail}`);
		}
		console.log(`  ${gate}: ${classification.kind} in ${seconds} s`);
		return true;
	};
	/** Prints a gate header. */
	const header = (gate, info) => {
		console.log(`\n=== ${gate} ===`);
		if (info.files) console.log(`  ${info.files.length} test file(s) of this change`);
		if (gate === 'js' && info.checks)
			console.log(`  ${info.checks.length} JS check(s) of this change`);
	};
	/** Lets a red gate block only on what the change introduced. */
	const judge = (gate, info, res) => {
		return baseline && isRed(res) && !wasInterrupted(res)
			? judgeRed(gate, info, res, baseline)
			: res;
	};
	const release = () => {
		if (slots !== null) {
			slots.stop();
			delete process.env[ADDRESS_VARIABLE];
		}
		if (baseline) baseline.dispose();
	};
	const finish = () => {
		release();
		return reportGates(classifications, failed, diagnosticBlockers, diagnose);
	};
	const interrupted = () => {
		release();
		return INTERRUPTED_EXIT;
	};
	for (const [gate, info] of gates) {
		if (background.has(gate)) continue;
		header(gate, info);
		const started = Date.now();
		const res = runGate(gate, info);
		if (!record(gate, judge(gate, info, res), started)) return interrupted();
	}
	if (background.size === 0) return finish();
	return (async () => {
		for (const [gate, run] of background) {
			header(gate, gates.get(gate));
			const res = await run.result;
			printBackgroundLog(gate, run.log, res);
			const judged =
				baseline && isRed(res) && !wasInterrupted(res)
					? await judgeLuaRed(gate, gates.get(gate), res, baseline)
					: res;
			if (!record(gate, judged, runStarted)) return interrupted();
		}
		return finish();
	})();
}

/**
 * Prints the elapsed time of each gate and the verdict.
 * @param {object[]} classifications Recorded gate outcomes.
 * @param {number} failed Failed gate count.
 * @param {number} diagnosticBlockers Gates that still block in diagnosis.
 * @param {boolean} diagnose Whether to classify full-audit reds.
 * @returns {number} Process exit status.
 */
function reportGates(classifications, failed, diagnosticBlockers, diagnose) {
	console.log('\n  Elapsed per gate:');
	for (const item of classifications)
		console.log(`   - ${item.gate}: ${item.seconds} s (${item.kind})`);

	console.log('');
	if (diagnose) {
		const nonPassing = classifications.filter((item) => item.kind !== 'pass');
		console.log('verify-change diagnosis:');
		if (nonPassing.length === 0) console.log('  every full-audit gate passed.');
		for (const item of nonPassing) {
			console.log(
				`  - ${item.gate}: ${item.kind}${item.blockingInDiagnosis ? ' (blocks this scoped change)' : ' (reported, non-blocking for this scoped change)'}`
			);
		}
		if (diagnosticBlockers === 0) {
			console.log(
				'verify-change: gates required by the current diff passed or were explicitly deferred; unrelated historical reds were not promoted to regressions.'
			);
			return 0;
		}
		console.error(
			`verify-change: ${diagnosticBlockers} current-diff gate(s) still require diagnosis.`
		);
		return 1;
	}
	if (failed > 0) {
		console.error(`verify-change: ${failed} gate(s) failed.`);
		return 1;
	}
	if (classifications.some((item) => item.kind === 'pre-existing'))
		console.log(
			"verify-change: the remaining reds are not this change's: not run on this host or also red on the base (listed above)."
		);
	console.log(
		classifications.some((item) => item.kind === 'environment-deferral')
			? 'verify-change: required gates passed or were explicitly deferred; deferred native validation remains unexecuted.'
			: classifications.some((item) => item.kind === 'pre-existing')
				? 'verify-change: every red this change could introduce passed.'
				: 'verify-change: every required gate passed.'
	);
	return 0;
}

// Exported so a regression test can assert which gates a change SELECTS, and that
// every selectable gate resolves to a real command, without spawning any suite.
// The auto-run stays guarded on require.main so `node verify-change.cjs` behaves
// exactly as before.
module.exports = {
	RULES,
	GATE_COMMANDS,
	changedFiles,
	parseChangedPaths,
	classifyGateResult,
	selectGates,
	diffTextReader,
	changedFeatures,
	FEATURE_DRIVER_GATES,
	DRIVER_OF_GATE,
	INTERRUPTED_EXIT,
	driverTestScope,
	jsChecksForFiles,
	namesFile,
	wasInterrupted,
	judgeRed,
	judgeLuaRed,
	basePath,
	hasAhkFunctionDefinition,
	checkTestsAreRegistered
};

if (require.main === module) {
	const outcome = main();
	if (outcome instanceof Promise)
		outcome.then(
			(code) => process.exit(code),
			(error) => {
				console.error(error);
				process.exit(1);
			}
		);
	else process.exit(outcome);
}
