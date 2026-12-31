// tools/test/test-features-manifest-no-drift.cjs

/**
 * ==============================================================================
 * MODULE: Generated Output — No Drift Guard
 * DESCRIPTION:
 * {ergoptia}/src/{macos,windows,linux}/_generated/ are git-tracked, NOT
 * gitignored. CI always regenerates-then-tests, so a stale hand-edit is
 * invisible there — but it ships to users unregenerated in any local build that
 * never re-runs `npm run gen`, silently diverging from
 * manifest.toml. This guard runs the REAL generators and diffs their
 * output, byte for byte, against what is committed.
 *
 * ROOT CAUSE ENCODED — THE GUARD'S OWN BUG, WHICH WAS WORSE THAN THE DRIFT:
 * build-features-manifest.js writes SIX files: a features manifest and a
 * config_template.toml for each of the three drivers. This guard listed TWO of
 * them. It snapshotted those two, ran the generator in place, diffed the two,
 * and restored the two.
 *
 * The other four were therefore left exactly as the generator had just written
 * them — silently overwritten in the working tree, and never checked for drift.
 * Demonstrated before the fix: appending a line to
 * linux/_generated/config_template.toml and running this guard printed
 * "[OK] … no drift" and left `git status` completely clean. The uncommitted edit
 * was gone. A test that discards your working-tree changes and then reports
 * success is worse than no test, because you trust it.
 *
 * THE FIX, IN TWO STEPS:
 * First the hand-written list became a scan of the three `_generated/` trees.
 * Better, but still a guess — and wrong for the generators that write OUTSIDE
 * those directories. Measured: build-domain.cjs writes twelve files, two of them
 * (`common/layouts/engine/layers/terminators_catalogue.lua`,
 * `common/menu/_generated/menu_manifest.json`) nowhere near a `_generated/`
 * folder, and gen-architecture-diagram.cjs writes `{ergoptia.docs}/_generated/architecture.md`. Under
 * a directory-scoped gate those three would be overwritten in the working tree
 * and never restored — the identical bug, one layer up.
 *
 * So the gate now reads {tools.build}/generators/generators.cjs: every generator declares the
 * files it writes, `npm run gen` runs that same registry, and the two cannot
 * disagree about what exists. A generator that gains an output updates one list.
 *
 * FEATURES & RATIONALE:
 * 1. Byte-for-byte diff against the REAL generators, not a hand-rolled
 *    parse-and-compare — the strongest guarantee against drift, and exactly
 *    what a reviewer would run manually to double-check a suspicious diff.
 * 2. Restore is unconditional and happens BEFORE any assertion, so neither a
 *    real drift nor a crash mid-run can leave the tree modified.
 * 3. A file the generator CREATES that is not committed is reported as drift
 *    and then removed — an uncommitted generated file is exactly the state this
 *    guard exists to prevent, and leaving it behind would hide it.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath } = require('#paths');
const fs = require('fs');
const path = require('path');

// Generators and their outputs both come from the shared registry, so "what
// gets regenerated" and "what gets checked" cannot disagree.
//
// The snapshot set is the registry's DECLARED outputs, not a directory scan.
// The directory scan this replaced was already an improvement on a hand-written
// two-file list, but it was still a guess — and a wrong one for the generators
// that write outside _generated/: build-domain.cjs alone writes
// common/layouts/engine/layers/terminators_catalogue.lua and
// common/menu/_generated/menu_manifest.json, and gen-architecture-diagram.cjs
// writes {ergoptia.docs}/_generated/architecture.md. Under a directory-scoped gate those three would
// be overwritten in the working tree and never restored — the same bug this
// guard was fixed for once already, one layer up.
const { GENERATORS, allOutputs } = require('../build/generators/generators.cjs');
const { runGenerator } = require('../build/generators/run-generator.cjs');
const { settleGenerators } = require('../build/generators/settle-generators.cjs');

// A caller that knows an output is stale: a run of all at once could prove nothing.
const IN_ORDER = process.argv.includes('--in-order');

// Sanity: the files this guard is specifically about must be in the registry.
// If one moves, the gate would otherwise go green over nothing.
const EXPECTED_TARGETS = [
	repoPath('{ergoptia.macos}/_generated/features_manifest.lua'),
	repoPath('{ergoptia.windows}/_generated/features_manifest.ahk'),
	repoPath('{ergoptia.linux}/_generated/features_manifest.lua'),
	repoPath('{ergoptia.macos}/_generated/config_template.toml'),
	repoPath('{ergoptia.windows}/_generated/config_template.toml'),
	repoPath('{ergoptia.linux}/_generated/config_template.toml'),
	repoPath('{ergoptia.shared}/_generated/config_template.toml'),
	repoPath('{ergoptia.macos}/_generated/locale_table.lua'),
	repoPath('{ergoptia.linux}/_generated/locale_table.lua'),
	repoPath('{ergoptia.windows}/_generated/locale_table.ahk'),
	repoPath('{ergoptia.windows}/_generated/config_migration_ops.ahk'),
	repoPath('{ergoptia.shared}/menu/_generated/startup_tray_projection.ahk')
];

// ── Snapshot ────────────────────────────────────────────────────────────────

const DECLARED = allOutputs();

const snapshots = new Map();
for (const rel of DECLARED) {
	const abs = path.join(ROOT, rel);
	if (fs.existsSync(abs)) snapshots.set(rel, fs.readFileSync(abs));
}

const setupErrors = [];
for (const rel of EXPECTED_TARGETS) {
	if (!DECLARED.includes(rel)) {
		setupErrors.push(
			`${rel} is not declared by any generator in ${repoPath('{tools.build}')}/generators/generators.cjs — it moved or its ` +
				'generator stopped claiming it, and this guard would pass without ever comparing it'
		);
	}
}
if (DECLARED.length < 15) {
	setupErrors.push(
		`the registry declares only ${DECLARED.length} output(s) — it is not the full set`
	);
}
if (setupErrors.length > 0) {
	console.error('[31m[ERROR] no-drift guard is not covering its targets:[0m');
	for (const e of setupErrors) console.error('    - ' + e);
	process.exit(1);
}

// ── Regenerate, then restore unconditionally ────────────────────────────────

let regenerationFailed = false;
let regenerationError = null;
const drifted = [];
const created = [];
const restorationErrors = [];

try {
	if (IN_ORDER || !settleGenerators()) for (const g of GENERATORS) runGenerator(g.script);
} catch (err) {
	regenerationFailed = true;
	regenerationError = err;
} finally {
	// Compare and restore in one pass, BEFORE any assertion — a failing
	// assertion below must never leave the repo changed relative to how this
	// test found it.
	for (const rel of DECLARED) {
		const abs = path.join(ROOT, rel);
		const before = snapshots.get(rel);
		let needsRecovery = true;
		try {
			const exists = fs.existsSync(abs);
			needsRecovery =
				before === undefined ? exists : !exists || !before.equals(fs.readFileSync(abs));
			if (before === undefined) {
				if (exists) created.push(rel);
			} else if (needsRecovery) drifted.push(rel);
		} catch (error) {
			restorationErrors.push(`${rel}: comparison failed: ${error.message}`);
		}
		// Comparison failure must not prevent restoration, nor may one refused
		// target prevent other originals from being recovered.
		// Identical files need no write: rewriting them needlessly contends with
		// native readers and replaces their modification time.
		if (!needsRecovery) continue;
		try {
			if (before !== undefined) fs.writeFileSync(abs, before);
			else if (fs.existsSync(abs)) fs.unlinkSync(abs);
		} catch (error) {
			restorationErrors.push(`${rel}: restoration failed: ${error.message}`);
		}
	}
}

// ── Report ──────────────────────────────────────────────────────────────────

if (regenerationFailed) {
	console.error('\x1b[31m[ERROR] failed to run a generator:\x1b[0m');
	console.error('  ' + (regenerationError && regenerationError.message));
}

if (restorationErrors.length > 0) {
	console.error('[ERROR] generated output recovery was incomplete:');
	for (const error of restorationErrors) console.error(`  - ${error}`);
}

if (regenerationFailed || restorationErrors.length > 0) process.exit(1);

if (drifted.length > 0 || created.length > 0) {
	console.error('\x1b[31m[ERROR] generated output has drifted from its source:\x1b[0m');
	for (const f of drifted) {
		console.error(
			`  - ${f} differs from what \`npm run gen\` produces — ` +
				're-run the generator and commit the refreshed file.'
		);
	}
	for (const f of created) {
		console.error(`  - ${f} is produced by the generator but is not committed — commit it.`);
	}
	process.exit(1);
}

console.log(
	`\x1b[32m[OK] all ${snapshots.size} declared output(s) of ${GENERATORS.length} generator(s) ` +
		'match the live generator output (no drift).\x1b[0m'
);
