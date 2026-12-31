// scripts/test-lint-banner-marker-safety.cjs

/**
 * ==============================================================================
 * MODULE: Lint Banner-Marker Safety Regression Test
 * DESCRIPTION:
 * Regression test for a corruption bug in {tools.lint}/lint-conventions.js: the
 * banner checker/fixer computed each banner's "expected length" from a HARDCODED
 * prefix assumption (isAhk ? '; ' : '--- ') instead of the marker actually
 * captured on the title line. Lua section banners legitimately use either "--"
 * (the language's own comment marker — the dominant convention, e.g.
 * macos/menu/engine/manifest_menu.lua) or "---" (the EmmyLua docstring marker). Against
 * a correctly-aligned "--"-marker banner, the hardcoded 4-char '--- ' assumption
 * was off by one character, so:
 *   1. checkBannerAlignment WARNed on an already-correct banner (false positive).
 *   2. fixBannersInFile then REWROTE the fill lines using the hardcoded "---"
 *      marker, turning an aligned "--"-marker banner into a broken one whose
 *      fill lines used a different marker (and length) than its own title line
 *      — i.e. "fixing" it made it worse, not better.
 *
 * This test proves the fix: a genuinely self-consistent "--"-marker banner must
 * survive both --warn-only (no false-positive warning) and --fix-banners
 * (byte-identical, no-op) untouched.
 * ==============================================================================
 */

'use strict';

const Paths = require('../lib/repo-paths.cjs');

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const fs = require('fs');
const path = require('path');
const { spawnSync } = require('child_process');

const REPO_ROOT = Paths.REPO_ROOT;
const { TREES, checkNoCoAuthor } = require('../lint/lint-conventions.js');
const LINT_SCRIPT = Paths.abs('tools.lint', 'lint-conventions.js');
// The fixer must only see an owned miniature tree; a gate must never rewrite
// unrelated source files in the checkout it is validating.
const assert = require('node:assert/strict');
const os = require('node:os');
const FIXTURE_ROOT = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-banner-owner-'));
const FIXTURE_DIR = path.join(FIXTURE_ROOT, Paths.expand('{ergoptia.macos}/infrastructure'));
const FIXTURE_PATH = path.join(FIXTURE_DIR, '_zzz_lint_banner_marker_safety_fixture.lua');
const FIXTURE_LINT = path.join(FIXTURE_ROOT, Paths.expand('{tools.lint}/lint-conventions.js'));

/**
 * Prepares the unchanged CLI against small, explicit language scan roots.
 * @returns {number} The driver Lua folders the lint scans, one fixture each.
 */
function prepareLintFixture() {
	for (const relative of [
		Paths.expand('{tools.lint}/lint-conventions.js'),
		Paths.expand('{tools.lint}/hex-colours.cjs'),
		// The module mounts the lint leaves out.
		path.relative(REPO_ROOT, require.resolve('../build/mounts/build-module-mounts.cjs')),
		path.relative(REPO_ROOT, require.resolve('../build/mounts/build-module-roots.cjs')),
		// The hex-colour rule reads the keyviz bundle's path from its generator.
		path.relative(REPO_ROOT, require.resolve('../codegen/layouts/codegen-keyviz-bundle.cjs')),
		Paths.expand('{tools.lib}/paths.cjs'),
		Paths.rel('tools.lib', 'drivers/driver-files.cjs'),
		Paths.rel('tools.lib', 'drivers/driver-tests.cjs'),
		Paths.rel('tools.lib', 'host/git-paths.cjs'),
		Paths.rel('tools.lib', 'quality/ledger.cjs'),
		Paths.rel('tools.lib', 'path_pattern.cjs'),
		// The manifest and its reader, which the lint's '#paths' import loads.
		path.relative(REPO_ROOT, require.resolve('../lib/repo-paths.cjs')),
		Paths.MANIFEST_REL
	]) {
		const target = path.join(FIXTURE_ROOT, relative);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.copyFileSync(path.join(REPO_ROOT, relative), target);
	}
	// The lint reads its scan roots from the paths manifest through '#paths'.
	fs.writeFileSync(
		path.join(FIXTURE_ROOT, 'package.json'),
		JSON.stringify({
			type: 'module',
			imports: { '#paths': Paths.expand('./{tools.lib}/repo-paths.cjs') }
		}) + '\n'
	);
	// The hex-colour rule lists the tracked sources of the tree it lints, so the
	// miniature tree is a repository with an empty baseline.
	const baselines = path.join(FIXTURE_ROOT, Paths.expand('{tools.lint}/baselines'));
	fs.mkdirSync(baselines, { recursive: true });
	fs.writeFileSync(path.join(baselines, 'hex-literal-baseline.json'), '{}\n');
	// Every tree the lint reads for Lua and AutoHotkey holds one file, taken from
	// the lint itself: a fixed list here fell behind what the lint scanned.
	const planted = { lua: 0, ahk: 0 };
	for (const [language, comment] of [
		['lua', '--'],
		['ahk', ';']
	])
		for (const tree of TREES[language]) {
			const target = path.join(FIXTURE_ROOT, Paths.expand(tree), `fixture.${language}`);
			fs.mkdirSync(path.dirname(target), { recursive: true });
			fs.writeFileSync(target, `${comment} fixture/fixture.${language}\n`);
			planted[language]++;
		}
	const shared = path.join(FIXTURE_ROOT, Paths.rel('ergoptia.shared'));
	fs.writeFileSync(path.join(shared, 'fixture.toml'), 'enabled = true\n');
	// The changelog page the lint reads.
	fs.mkdirSync(path.join(shared, 'ui/changelog'), { recursive: true });
	fs.writeFileSync(path.join(shared, 'ui/changelog/script.js'), "btnGh.style.display = 'none';\n");
	fs.writeFileSync(
		path.join(shared, 'ui/changelog/style.css'),
		'.btn-github {\n\tdisplay: none;\n}\n'
	);
	for (const args of [
		['init', '-q'],
		['add', '-A']
	]) {
		const result = spawnSync('git', args, { cwd: FIXTURE_ROOT, encoding: 'utf8' });
		assert.equal(result.status, 0, result.stderr);
	}
	return planted.lua;
}

/**
 * Builds a genuinely self-consistent 5-line major-section banner using the
 * Lua "--" (2-dash) comment marker — the dominant real-world convention (see
 * macos/menu/engine/manifest_menu.lua sections 1-5).
 * @param {string} title
 * @returns {string} The 5-line banner block (2 fill, title, 2 fill), newline-joined.
 */
function buildAlignedBanner(title) {
	const eq = 7;
	const marker = '--';
	const prefix = `${marker} `;
	const bannerLen = eq + 1 + title.length + 1 + eq;
	const fill = prefix + '='.repeat(bannerLen);
	const titleLine = `${prefix}${'='.repeat(eq)} ${title} ${'='.repeat(eq)}`;
	return [fill, fill, titleLine, fill, fill].join('\n');
}

const TITLE = '1/ Lint Banner Marker Safety Fixture';
const FIXTURE_CONTENT = 'local M = {}\n\n\n\n\n' + buildAlignedBanner(TITLE) + '\n\nreturn M\n';

let _pass = 0;
let _fail = 0;
const _results = [];

function test(name, ok, detail) {
	_pass += ok ? 1 : 0;
	_fail += ok ? 0 : 1;
	_results.push({ name, ok, detail });
}

function report() {
	const total = _pass + _fail;
	console.log('TAP version 14');
	console.log(`1..${total}`);
	let i = 1;
	for (const r of _results) {
		console.log(`${r.ok ? 'ok' : 'not ok'} ${i++} - ${r.name}`);
		if (!r.ok && r.detail) console.log(`  # ${r.detail}`);
	}
	console.log(`# passed: ${_pass}/${total}`);
	if (_fail > 0) {
		console.log(`# FAILED: ${_fail} test(s)`);
		process.exit(1);
	}
}

function runLint(extraArgs) {
	assert.equal(
		path.relative(FIXTURE_ROOT, FIXTURE_LINT).replace(/\\/g, '/'),
		Paths.expand('{tools.lint}/lint-conventions.js'),
		'the fixer executable belongs to the isolated tree'
	);
	return spawnSync(process.execPath, [FIXTURE_LINT, '--warn-only', ...extraArgs], {
		cwd: FIXTURE_ROOT,
		encoding: 'utf8'
	});
}

/** Verifies commit admission against both published release histories. */
function checkPublishedCommitBoundaries() {
	const assert = require('node:assert/strict');
	const os = require('node:os');
	const { execFileSync } = require('node:child_process');
	const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-commit-scope-'));
	const options = { cwd: fixture, encoding: 'utf8', stdio: ['pipe', 'pipe', 'pipe'] };
	const git = (...args) => execFileSync('git', args, options).trim();
	const commit = (subject, forbidden = false) => {
		const message = path.join(fixture, 'message.txt');
		fs.writeFileSync(
			message,
			subject + (forbidden ? '\n\nCo-Authored-By: Fixture <fixture@example.invalid>\n' : '\n')
		);
		git('commit', '--allow-empty', '-F', message);
	};
	const check = (name, expected) => {
		const report = { root: fixture, violations: 0 };
		const { warn } = console;
		console.warn = () => {};
		try {
			checkNoCoAuthor(report);
		} finally {
			console.warn = warn;
		}
		test(name, report.violations === expected, `expected ${expected}, got ${report.violations}`);
	};
	try {
		git('init', '--initial-branch=main');
		git('config', 'user.name', 'Commit fixture');
		git('config', 'user.email', 'fixture@example.invalid');
		git('config', 'commit.gpgSign', 'false');
		git('config', 'core.hooksPath', path.join(fixture, 'empty-hooks'));
		commit('chore: establish published dev');
		git('update-ref', 'refs/remotes/origin/dev', 'HEAD');
		commit('chore: retain published main history', true);
		git('update-ref', 'refs/remotes/origin/main', 'HEAD');
		git('switch', '-c', 'topic');
		commit('fix: integrate both accepted histories');
		check('published main trailers do not require rewriting accepted history', 0);
		commit('fix: reject a new forbidden trailer', true);
		check('new topic trailers remain forbidden after release-branch integration', 1);
		git('update-ref', '-d', 'refs/remotes/origin/main');
		check('an unavailable main boundary does not exempt its commits', 2);
		git('update-ref', 'refs/remotes/origin/main', 'HEAD~2');
		git('update-ref', '-d', 'refs/remotes/origin/dev');
		check('a main-only checkout still checks unpublished topic commits', 1);
		git('update-ref', '-d', 'refs/remotes/origin/main');
		check('a checkout without release refs preserves the recent-history check', 2);
		git('update-ref', 'refs/remotes/origin/main', 'HEAD~2');
		git('update-ref', 'refs/remotes/origin/dev', 'HEAD~3');
		git('switch', '-c', 'unpublished-side', 'refs/remotes/origin/dev');
		commit('fix: reject an unpublished second-parent trailer', true);
		git('switch', 'topic');
		git('merge', '--no-ff', '--no-edit', 'unpublished-side');
		check('unpublished second-parent trailers are checked as well', 2);
	} finally {
		assert.equal(path.dirname(fixture), path.resolve(os.tmpdir()));
		assert(path.basename(fixture).startsWith('ergopti-commit-scope-'));
		fs.rmSync(fixture, { recursive: true, force: true });
	}
}

try {
	checkPublishedCommitBoundaries();
	const driverFolders = prepareLintFixture();
	fs.mkdirSync(path.dirname(FIXTURE_PATH), { recursive: true });
	fs.writeFileSync(FIXTURE_PATH, FIXTURE_CONTENT, 'utf8');

	// 1) The checker must not flag an already-aligned "--"-marker banner.
	const checkResult = runLint([]);
	const fixtureRel = path.relative(FIXTURE_ROOT, FIXTURE_PATH).replace(/\\/g, '/');
	assert.equal(checkResult.status, 0, checkResult.stderr);
	assert.match(
		checkResult.stdout,
		// One file per tree, and the banner fixture.
		new RegExp(`Lua files\\s*:\\s*${driverFolders + 1}\\b`),
		'every declared Lua scan root was exercised'
	);
	const flaggedThisFixture = (checkResult.stdout + checkResult.stderr)
		.split('\n')
		.some((line) => line.includes(fixtureRel) && line.includes('Banner'));
	test(
		'checkBannerAlignment does not flag an aligned "--"-marker banner',
		!flaggedThisFixture,
		flaggedThisFixture
			? checkResult.stdout
					.split('\n')
					.filter((l) => l.includes(fixtureRel))
					.join('\n')
			: undefined
	);

	// 1b) A hex colour literal outside the theme is a violation: the baseline of
	// this miniature tree is empty, so a tracked file spelling one must be named.
	const hexFixture = path.join(
		FIXTURE_ROOT,
		Paths.expand('{ergoptia.macos}/menu/ui/_zzz_hex_outside_theme_fixture.lua')
	);
	fs.mkdirSync(path.dirname(hexFixture), { recursive: true });
	fs.writeFileSync(hexFixture, '-- menu/ui/_zzz_hex_outside_theme_fixture.lua\nreturn "#123456"\n');
	spawnSync('git', ['add', '-A'], { cwd: FIXTURE_ROOT, encoding: 'utf8' });
	const hexResult = runLint([]);
	test(
		'a hex colour literal outside the theme is reported',
		/_zzz_hex_outside_theme_fixture\.lua:2\s+1 hex colour literal\(s\) outside the theme/.test(
			hexResult.stderr
		),
		hexResult.stderr
	);
	fs.rmSync(hexFixture);
	spawnSync('git', ['add', '-A'], { cwd: FIXTURE_ROOT, encoding: 'utf8' });

	// 2) --fix-banners must be a byte-identical no-op on an already-aligned banner.
	const fixed = runLint(['--fix-banners']);
	assert.equal(fixed.status, 0, fixed.stderr);
	const afterFix = fs.readFileSync(FIXTURE_PATH, 'utf8');
	test(
		'fix-banners leaves an aligned "--"-marker banner byte-identical',
		afterFix === FIXTURE_CONTENT,
		afterFix !== FIXTURE_CONTENT ? `expected unchanged content, got:\n${afterFix}` : undefined
	);

	// 3) Root-cause guard: every fill line touching the title must share its
	// marker. This is the exact invariant whose violation was the corruption
	// (fill lines rewritten with a "---" marker against a "--" title).
	const lines = afterFix.split('\n');
	const titleIdx = lines.findIndex((l) => l.includes(TITLE));
	const markersConsistent =
		titleIdx > 1 &&
		titleIdx + 2 < lines.length &&
		[lines[titleIdx - 2], lines[titleIdx - 1], lines[titleIdx + 1], lines[titleIdx + 2]].every(
			(l) => l.startsWith('-- =') && !l.startsWith('--- =')
		);
	test(
		'every fill line shares the title line\'s "--" marker (no "---" corruption)',
		markersConsistent,
		markersConsistent
			? undefined
			: `banner block:\n${lines.slice(titleIdx - 2, titleIdx + 3).join('\n')}`
	);
} finally {
	assert.equal(path.dirname(FIXTURE_ROOT), path.resolve(os.tmpdir()));
	assert.ok(path.basename(FIXTURE_ROOT).startsWith('ergopti-banner-owner-'));
	fs.rmSync(FIXTURE_ROOT, { recursive: true, force: true });
}

report();
