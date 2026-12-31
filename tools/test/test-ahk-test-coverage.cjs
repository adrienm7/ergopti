// tools/test/test-ahk-test-coverage.cjs

/**
 * ==============================================================================
 * MODULE: AHK Test Coverage Drift Gate
 * DESCRIPTION:
 * Fails if any test_*.ahk on disk under windows/tests/ (top-level or meta/) is
 * NOT reachable through the #Include closure rooted at run_all.ahk. AHK resolves
 * #Include at compile time, so a test file that nobody includes is silently
 * skipped — it never registers its Test() cases and never runs in CI.
 *
 * ROOT CAUSE ENCODED:
 * 16 test_*.ahk files were found on disk but never wired into run_all.ahk (nor
 * any other runner) — they had provided ZERO coverage, some for many refactors.
 * This guard makes that failure mode impossible: add a test file, and if it is
 * not pulled into the run_all closure the suite fails here, naming the orphan and
 * the exact #Include line to add. It is the cross-language twin of the macOS
 * auto-discovered runner (lua run.lua walks the tree) — AHK cannot walk at
 * runtime, so we enforce the manifest instead of generating it.
 *
 * SCOPE: windows/tests/{,meta/}test_*.ahk. e2e/ has its own runner (run_e2e.ahk)
 * and is intentionally excluded.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath, abs: repoAbs } = require('#paths');
const fs = require('fs');
const path = require('path');
const os = require('node:os');
const assert = require('node:assert/strict');
const { scriptTokens } = require('../lib/drivers/script-source.cjs');
const { filesUnder } = require('../lib/drivers/driver-files.cjs');
const { runnerRelative } = require('../lib/drivers/driver-tests.cjs');
const { SHARED_REL } = require('../lib/paths.cjs');

const TESTS_DIR = repoAbs('ergoptia.windows', 'tests');
const RUN_ALL = path.join(TESTS_DIR, 'run_all.ahk');
const WINDOWS_TREE = `${path.relative(ROOT, path.dirname(TESTS_DIR)).replaceAll('\\', '/')}/`;

/**
 * Extracts the resolvable #Include targets from a source blob, skipping the
 * optional-include (*i) and library-search (<...>) forms.
 * @param {string} src Source text.
 * @returns {string[]} Raw include target strings.
 */
function includeTargets(src) {
	const out = [];
	for (const token of scriptTokens(src, '.ahk')) {
		if (token.kind !== 'include') continue;
		const rest = token.value;
		if (!rest || rest.startsWith('*i') || rest.startsWith('<')) continue;
		out.push(rest);
	}
	return out;
}

/**
 * Resolves an #Include target to an absolute path. Handles plain relative paths
 * (relative to the including file's directory) and the %A_LineFile% form (which
 * AHK expands to the including file's own path).
 * @param {string} target Raw include target.
 * @param {string} fromFile Absolute path of the file containing the directive.
 * @returns {string} Absolute, normalised path (forward slashes).
 */
function resolveInclude(target, fromFile) {
	let t = target.replace(/`/g, '').trim().replace(/\\/g, '/');
	if (/%A_LineFile%/i.test(t)) {
		t = t.replace(/%A_LineFile%/gi, fromFile);
		return path.normalize(t).replace(/\\/g, '/');
	}
	// The script is run_all.ahk, whichever file names its folder.
	if (/^%A_ScriptDir%\//i.test(t)) t = path.join(TESTS_DIR, t.replace(/^%A_ScriptDir%\//i, ''));
	return path.resolve(path.dirname(fromFile), t).replace(/\\/g, '/');
}

/**
 * Builds the transitive set of .ahk files reachable from a root via #Include.
 * @param {string} rootFile Absolute path of the entry file.
 * @returns {Set<string>} Absolute paths (forward slashes) in the closure.
 */
function includeClosure(rootFile) {
	const seen = new Set();
	const stack = [path.normalize(rootFile).replace(/\\/g, '/')];
	while (stack.length) {
		const file = stack.pop();
		if (seen.has(file)) continue;
		seen.add(file);
		let src;
		try {
			src = fs.readFileSync(file, 'utf8');
		} catch {
			continue; // unresolved (variable path / missing) — skip, do not crash
		}
		for (const target of includeTargets(src)) {
			const abs = resolveInclude(target, file);
			if (abs.toLowerCase().endsWith('.ahk') && !seen.has(abs)) stack.push(abs);
		}
	}
	return seen;
}

/**
 * The trees that hold everything run_all.ahk includes. The native Snapshot16
 * receipt lists these in Git, so a file included from elsewhere would be
 * refused there as untracked, on Windows only; main() refuses it on every OS.
 */
const RUNNER_TREES = [WINDOWS_TREE, `${SHARED_REL}/`, repoPath('{packages}/')];

// e2e/ has its own runner (run_e2e.ahk) and is deliberately outside this
// closure; fixtures/ and stubs/ hold no tests.
const NOT_RUN_ALL = new Set(['e2e', 'fixtures', 'stubs', 'scratch_test_dir']);

/**
 * Every test_*.ahk anywhere under tests/, at any depth.
 *
 * This used to list three directories and read each one flat. A test file in a
 * nested folder — tests/unit/modules/foo/ — was therefore invisible to the
 * orphan check, which is precisely the population most likely to be forgotten
 * when wiring run_all.ahk: the ones someone filed away neatly.
 * @returns {string[]} Absolute POSIX-style paths.
 */
function discoverTestFiles() {
	return filesUnder(TESTS_DIR, (name) => NOT_RUN_ALL.has(name))
		.filter((file) => /^test_.+\.ahk$/i.test(path.basename(file)))
		.map((file) => file.replace(/\\/g, '/'));
}

/**
 * Exercises valid Windows include spellings on the host running this gate.
 * Physical canonical identities must survive macro expansion and traversal.
 * @returns {void}
 */
function assertWindowsIncludePaths() {
	const owned = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-includes-é-'));
	try {
		const nested = path.join(owned, 'nested');
		fs.mkdirSync(nested);
		const child = path.join(nested, 'case.ahk');
		const tail = path.join(owned, 'tail.ahk');
		fs.writeFileSync(child, '\uFEFF#Include ..\\tail.ahk\n');
		fs.writeFileSync(tail, '\uFEFF; Owned transitive include leaf.\n');
		const cases = [
			{ name: 'line-file macro', target: '%A_LineFile%\\..\\nested\\case.ahk' },
			{ name: 'Windows relative traversal', target: '.\\nested\\case.ahk' },
			{ name: 'forward slash traversal', target: './nested/case.ahk' }
		];
		for (const vector of cases) {
			const entry = path.join(owned, 'entry.ahk');
			fs.writeFileSync(entry, '\uFEFF#Include ' + vector.target + '\n');
			const expected = [entry, child, tail]
				.map((file) => path.normalize(file).replace(/\\/g, '/'))
				.sort();
			assert.deepEqual(
				[...includeClosure(entry)].sort(),
				expected,
				`${vector.name} must retain complete canonical Windows test reachability`
			);
		}
	} finally {
		fs.rmSync(owned, { recursive: true });
	}
}

/**
 * Reachability follows native preprocessing, never include-shaped comment/data.
 * @returns {void}
 */
function assertWindowsIncludeCodeBoundaries() {
	const owned = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-include-code-'));
	try {
		const entry = path.join(owned, 'entry.ahk');
		const child = path.join(owned, 'case.ahk');
		const alias = path.join(owned, "O'Brien.ahk");
		fs.writeFileSync(child, '\uFEFF; Owned include leaf.\n');
		fs.writeFileSync(alias, '\uFEFF; Owned literal path leaf.\n');
		const cases = [
			{ name: 'active', source: '#Include case.ahk', child: true, alias: false },
			{ name: 'line comment', source: '; #Include case.ahk', child: false, alias: false },
			{ name: 'block comment', source: '/*\n#Include case.ahk\n*/', child: false, alias: false },
			{
				name: 'continuation data',
				source: 'Unused := "\n(\n#Include case.ahk\n)"',
				child: false,
				alias: false
			},
			{
				name: 'apostrophe path then block',
				source: "#Include O'Brien.ahk\n/*\n#Include case.ahk\n*/",
				child: false,
				alias: true
			},
			{
				name: 'apostrophe path then active',
				source: "#Include O'Brien.ahk\n#Include case.ahk",
				child: true,
				alias: true
			},
			{
				name: 'active trailing comment',
				source: '#Include case.ahk ; native include',
				child: true,
				alias: false
			},
			{ name: 'lowercase directive', source: '#include case.ahk', child: true, alias: false },
			{
				name: 'include again directive',
				source: '#IncludeAgain case.ahk',
				child: true,
				alias: false
			}
		];
		for (const vector of cases) {
			fs.writeFileSync(entry, '\uFEFF' + vector.source + '\n');
			const expected = [entry, ...(vector.child ? [child] : []), ...(vector.alias ? [alias] : [])]
				.map((file) => path.normalize(file).replace(/\\/g, '/'))
				.sort();
			assert.deepEqual(
				[...includeClosure(entry)].sort(),
				expected,
				`${vector.name} must agree with actual Windows include registration`
			);
		}
	} finally {
		fs.rmSync(owned, { recursive: true });
	}
}

/**
 * Runs the full-tree gate while allowing scoped verification to reuse its graph.
 * @returns {number} Process exit status.
 */
function main() {
	assertWindowsIncludePaths();
	assertWindowsIncludeCodeBoundaries();
	const closure = includeClosure(RUN_ALL);
	// Compare case-insensitively (Windows paths) to avoid drive-letter false orphans.
	const closureLower = new Set([...closure].map((p) => p.toLowerCase()));
	const outside = [...closure]
		.map((file) => path.relative(ROOT, file).replaceAll('\\', '/'))
		.filter((file) => !RUNNER_TREES.some((tree) => file.startsWith(tree)));
	if (outside.length > 0) {
		console.error(
			`\x1b[31m[ERROR] ${outside.length} file(s) included by run_all.ahk are outside RUNNER_TREES: ${outside.join(', ')}\x1b[0m`
		);
		return 1;
	}
	const testFiles = discoverTestFiles();
	const orphans = testFiles.filter((f) => !closureLower.has(f.toLowerCase()));
	if (orphans.length > 0) {
		console.error(
			`\x1b[31m[ERROR] ${orphans.length} test_*.ahk file(s) are not reachable from run_all.ahk's #Include closure — they never run.\x1b[0m`
		);
		for (const o of orphans) {
			const rel = runnerRelative(TESTS_DIR, o);
			console.error(`    ${rel}   — add:  #Include ${rel}`);
		}
		console.error(
			repoPath('  Wire each into {ergoptia.windows}/tests/run_all.ahk (or delete it if obsolete).')
		);
		return 1;
	}
	console.log(
		`\x1b[32m[OK] All ${testFiles.length} windows test_*.ahk file(s) are reachable from run_all.ahk — no silently-skipped tests.\x1b[0m`
	);
	return 0;
}

module.exports = { includeClosure, RUNNER_TREES };

if (require.main === module) process.exitCode = main();
