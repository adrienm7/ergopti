// tools/test/test-no-pinned-source-reads.cjs

/**
 * ==============================================================================
 * MODULE: Location-Pinned Source-Read Ratchet (AHK tests)
 * DESCRIPTION:
 * Freezes the count of AHK test files that read a driver SOURCE file by a
 * hardcoded path (e.g. FileRead of "metrics/engine/capture/av_state.ahk")
 * instead of the move-resilient framework helpers (_DriverSourceConcat /
 * _DriverFuncBody / _DriverDirConcat). These location-pinned introspection tests
 * are the #1 refactor pain: they break on a simple file move (a path I/O error,
 * never a behaviour signal) and so discourage the very structural splits the
 * project wants. They cannot all be converted at once, but their number must
 * never GROW — every new test must either assert behaviour or use a helper that
 * survives a move.
 *
 * TWO COUNTS, BECAUSE ONE WAS MEASURING THE WRONG THING:
 * The file count (16) says how many test files pin a path. The literal count
 * (326) says how many pins exist. The gap is the hole: a file already on the
 * list could add pins for free, and the helper exemption is per file, so one
 * _DriverFuncBody call — which takes a SYMBOL, not a path — exempted every raw
 * path beside it. A `git mv` breaks the pin, not the file, so the pin is the
 * unit that gets ratcheted.
 *
 * ROOT CAUSE ENCODED:
 * A test that FileReads a quoted "(modules|lib|ui|core|platform|settings|menu|tray|ai|apps|diagnostics|gestures|hotstrings|onboarding|keyboard|layouts|metrics|shortcuts|tap_hold|updater)/…*.ahk" path and does not use
 * a _Driver* helper is location-pinned. This ratchet compares them with the
 * named lists of pinned-source-reads-ledger.json and fails on a pin the ledger
 * does not name and on an entry whose pin is gone. Drop entries (never add one)
 * as tests migrate to _DriverFuncBody("Fn") / _DriverSourceConcat(). It is the test
 * twin of the OS-purity ratchets (test_ahk_os_purity_ratchet.ahk /
 * test_port_adapter_coverage.lua): no new instances of a tolerated-but-deprecated
 * pattern.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { enforcePinnedLedger } = require('./lib/pinned-source-ledger.cjs');
const { withOrdinals } = require('./lib/known-debt.cjs');

const repoPaths = require('../lib/repo-paths.cjs');
const TESTS_DIR = repoPaths.abs('ergoptia.windows', 'tests');
// The app folder's repository path, in either separator: a test that rebuilds
// the app tree under a fixture root spells it, and its first segment (apps)
// must not read as the driver's apps/ feature folder.
const APP_PREFIX_RE = new RegExp(
	repoPaths
		.rel('ergoptia')
		.split('/')
		.map((segment) => segment.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'))
		.join('[\\\\/]') + '[\\\\/]',
	'gi'
);

// Location-pinned source-reading test files, once a frozen count. Drive toward
// zero by migrating each to a _Driver* helper; NEVER add an entry to make a new
// test pass.
// History: 19 → 20 (session 2026-07-10: test_hse_suppress_release_bounded.ahk
//                     added a raw FileRead of a driver source. This is an .ahk-only
//                     ratchet, so only .ahk tests count here — the .lua source-scan
//                     tests from the same session are tracked by the sibling
//                     test-no-pinned-source-reads-lua.cjs, not here.)
//          20 → 16 (three tap-hold / metrics / menu_llm tests moved to
//                     _DriverDirConcat, and the scan stopped counting PROSE — see
//                     stripComments below.)
//          16 → 31 (2026-08-02: the same blind spot the macOS twin had, found by
//                     porting its lesson back. The alternation said
//                     `modules|lib|ui`: `lib` has matched nothing since e97ddbd08
//                     renamed every driver's lib/ to infra/, `adapters/` was never
//                     listed although all three drivers have one, and the driver
//                     entry point Ergoptia.ahk is in no sub-tree at all so no
//                     directory arm could reach it — exactly as init.lua was
//                     invisible on macOS. 24 files and 145 literals had been
//                     pinned the whole time. `platform` is listed ahead of Lot 3
//                     so the extraction cannot land unseen.
//                     The baseline ALSO carried 9 files of slack: the measured
//                     count was 7 against a frozen 16, and a ratchet frozen above
//                     its own measurement lets the next regression land free.)
// The residue pins on purpose: run_all.ahk itself, a _generated/ file (which
// _DriverSourceConcat deliberately excludes), a runner script, or a single file
// carrying an ABSENCE assertion that a directory-wide scan would weaken. That
// was said of 16 files while the honest count was 7 — it describes a shape, not
// this number, and the 24 newly visible ones have not been triaged.
// 2026-10-30: 31 → 23, local read helpers moved to _DriverFileSource.
// 2026-11-11: 23 → 22, the keep-awake pause gate reads through _DriverFuncBody.
// 2026-11-22: the count had drifted two below its baseline again (20 files,
// 170 literals); both counts became the named lists of
// pinned-source-reads-ledger.json, which fail on a new pin and on a fixed one.

// Second list, once a frozen count — the individual pinned path literals, not
// files. Counting files alone left two holes: a file already on the list could
// grow from one pinned path to ten without moving the number, and the helper
// exemption is per FILE, so one _DriverFuncBody call made every raw path beside
// it invisible. A `git mv` breaks the path, not the file, so the path is what
// gets frozen. This count deliberately ignores HELPER_RE.
//
// The number is 326, not 16. That gap is the whole point: the per-file count
// said this ratchet was nearly solved, and it was measuring the wrong thing.
// _DriverFuncBody(Name) takes a SYMBOL, not a path, so a file can call it once,
// earn the exemption, and go on reading twenty driver sources by hardcoded path
// through a local FileRead wrapper of its own — test_webview2_temp_leak.ahk's
// _TWTL_ReadSource("ai/engine/ollama/webview.ahk") is the shape. None of that
// was counted. Do not read 326 as a regression; read 16 as an illusion.
// History: 326 (first honest measurement, 2026-07-31 — but see below: it was not)
//      326 → 380 (2026-08-02: 326 was frozen 91 above the measured 235, and the
//              widened alternation then surfaced 145 more. The two errors ran in
//              opposite directions, which is why neither showed up as a failure.)
//      380 → 173 (2026-10-30: 208 single-file reads moved to _DriverFileSource, which
//              takes a base name and survives a move; the count had drifted to 382.)
//      174 → 171 (2026-11-11: the keep-awake and health-probe pause guards became
//              behaviour tests; the count had drifted one above the baseline.)
//      173 → 170 (2026-11-18: the bundled-app entry points and the layout registry
//              watch module are found by name; the count had drifted two above.)

const HELPER_RE = /_DriverSourceConcat|_DriverFuncBody|_DriverDirs?Concat/;
// A quoted relative path into a driver SOURCE tree ending in .ahk, e.g.
// "modules/keystats/x.ahk" or "..\\lib\\layout\\layout_altgr.ahk", plus the
// driver entry point, which belongs to no sub-tree. `lib` is dead since the
// rename to infra/ and is kept only so a stray lib/ path cannot slip back in
// unseen; `platform` is listed before it exists so Lot 3 cannot land unseen.
const SOURCE_PATH_RE =
	/["'][^"'\n]*(?:modules|lib|infra|ui|adapters|platform|core|settings|menu|tray|ai|apps|clipboard|diagnostics|gestures|hotstrings|onboarding|keyboard|layouts|metrics|shortcuts|tap_hold|updater)[\\/][^"'\n]*\.ahk["']|["'][.\\/]*Ergoptia\.ahk["']/i;
const SOURCE_PATH_RE_G = new RegExp(SOURCE_PATH_RE.source, 'gi');
// A layout package carries its shortcut menu at shortcuts/menu.ahk, relative to
// the package. Tests build such packages in temporary directories; the driver
// tree never holds that file, so the path is a fixture, not a source read.
const PACKAGE_MENU_RE = /[\\/]shortcuts[\\/]menu\.ahk["']$/i;
// The test fixtures and support files live in tests/fixtures/<feature>/ and
// tests/support/<feature>/ since S36 and S38; a feature segment there names a
// file of the test tree, not a driver source.
const TEST_FIXTURE_RE = /(?:^["']|[\\/])(?:fixtures|support)[\\/]/i;

/**
 * Lists the driver source path literals of one line, without package or test fixtures.
 * @param {string} line - One comment-stripped source line.
 * @returns {string[]} The quoted source path literals the line resolves.
 */
function sourcePathLiterals(line) {
	return (line.replace(APP_PREFIX_RE, '').match(SOURCE_PATH_RE_G) || []).filter(
		(literal) => !PACKAGE_MENU_RE.test(literal) && !TEST_FIXTURE_RE.test(literal)
	);
}

/**
 * Recursively collects every test_*.ahk file under a directory.
 * @param {string} dir - Absolute directory to walk.
 * @param {string[]} acc - Accumulator for matched file paths.
 * @returns {string[]} The accumulator, populated with absolute paths.
 */
function collectTests(dir, acc) {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			collectTests(full, acc);
		} else if (entry.isFile() && /^test_.*\.ahk$/.test(entry.name)) {
			acc.push(full);
		}
	}
	return acc;
}

/**
 * Drops every full-line `;` comment. Without this the scan counted PROSE: a
 * module docstring saying "source-introspection (FileRead + pattern match)"
 * plus an assertion message naming "core/ui/engine/webview/utils.ahk" was enough to book a
 * file as location-pinned when it never opens a file at all. A ratchet inflated
 * by its own explanatory comments cannot be driven to zero.
 * @param {string} src Full file content.
 * @returns {string} The same source with full-line comments removed.
 */
function stripComments(src) {
	return src
		.split(/\r?\n/)
		.filter((line) => !/^\s*;/.test(line))
		.join('\n');
}

const pinned = [];
const perFileReads = [];
const readIds = [];
let reads = 0;
for (const file of collectTests(TESTS_DIR, [])) {
	const src = stripComments(fs.readFileSync(file, 'utf8'));
	const rel = path.relative(TESTS_DIR, file).replace(/\\/g, '/');

	// Path-literal count first, and unconditionally: a helper elsewhere in the
	// file does not make a raw path beside it move-resilient. Files that never
	// read a source at all are still skipped — a path named only in an assertion
	// message goes stale on a move, it does not break.
	if (src.includes('FileRead')) {
		const literals = [];
		for (const line of src.split('\n')) {
			// An Assert()/Test() line naming a file is prose: on a move it goes
			// stale, it does not break. Only paths the code actually resolves count.
			if (/^\s*(Assert\w*|Test)\s*\(/.test(line)) continue;
			literals.push(...sourcePathLiterals(line));
		}
		if (literals.length > 0) {
			reads += literals.length;
			perFileReads.push({ rel, hits: literals.length });
			readIds.push(...withOrdinals(literals.map((literal) => `${rel} ${literal}`)));
		}
	}

	if (HELPER_RE.test(src)) continue; // already move-resilient
	if (!src.includes('FileRead')) continue; // not a source reader
	if (!src.split('\n').some((line) => sourcePathLiterals(line).length > 0)) continue; // reads a fixture, not a source file
	pinned.push(rel);
}

const count = pinned.length;
const measure = process.argv.includes('--measure');
if (measure) {
	console.log(`location-pinned source-reading test files: ${count}`);
	for (const f of pinned) console.log('  ' + f);
	console.log(`\npinned AHK source path literals: ${reads}`);
	for (const { rel, hits } of perFileReads.sort((a, b) => b.hits - a.hits)) {
		console.log(`  ${String(hits).padStart(3)}  ${rel}`);
	}
	process.exit(0);
}

enforcePinnedLedger({
	driver: 'windows',
	files: pinned,
	reads: readIds,
	script: 'tools/test/test-no-pinned-source-reads.cjs',
	fileAdvice:
		'  A new test reads a driver source file by a hardcoded path. Use a move-resilient\n' +
		'  helper instead — _DriverFuncBody("Fn") or _DriverSourceConcat() — so a file move\n' +
		'  does not break it, or assert behaviour directly. Do NOT add it to the ledger.',
	readAdvice:
		'  A file that already reads sources by hardcoded path gained another one — that used\n' +
		'  to be free, because only files were counted, and a single helper call exempted the\n' +
		'  whole file. Do NOT add it to the ledger.'
});

console.log(
	`\x1b[32m[OK] No new location-pinned source reads (${count} file(s), ${reads} literal(s), each in pinned-source-reads-ledger.json).\x1b[0m`
);
