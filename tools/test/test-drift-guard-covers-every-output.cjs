// tools/test/test-drift-guard-covers-every-output.cjs

/**
 * ==============================================================================
 * MODULE: Drift-Guard Coverage Meta Test
 * DESCRIPTION:
 * test-features-manifest-no-drift.cjs must guard EVERY file the manifest
 * generator writes, and must never eat an uncommitted change.
 *
 * ROOT CAUSE ENCODED:
 * build-features-manifest.js writes six files — a features manifest and a
 * config_template.toml for each of the three drivers. The drift guard listed
 * two. It snapshotted those two, ran the generator in place, and restored those
 * two, leaving the other four exactly as the generator had just rewritten them.
 *
 * So the guard did two wrong things at once, and the second is the dangerous
 * one. It never checked four of its six outputs for drift — the thing it exists
 * to do. And it silently reverted any uncommitted edit to those four: appending
 * a line to linux/_generated/config_template.toml and running the guard printed
 * "[OK] … no drift" and left `git status` clean. The edit was simply gone.
 *
 * A hand-maintained list of generator outputs falls behind the generator; this
 * one had fallen four behind, and nothing could tell you. The fix snapshots the
 * whole of each `_generated/` tree instead of naming files.
 *
 * WHY THIS TEST PERTURBS AN ISOLATED COPY:
 * The failure is only observable through a real edit surviving a real run. A
 * static check ("does the guard mention config_template?") would pass on a
 * guard that mentions it and still restores nothing. Every perturbation below
 * is restored from an in-memory snapshot in a finally block. Run those probes
 * against current source bytes in a private tree: native readers of a running
 * driver must never contend with a test overwriting their configuration.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath } = require('#paths');

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawnSync } = require('child_process');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const PREVIOUSLY_UNGUARDED = [
	repoPath('{ergoptia.macos}/_generated/config_template.toml'),
	repoPath('{ergoptia.windows}/_generated/config_template.toml'),
	repoPath('{ergoptia.linux}/_generated/config_template.toml'),
	repoPath('{ergoptia.linux}/_generated/features_manifest.lua')
];

/**
 * Runs the real guard without dropping launch failure or signal receipts.
 * @param {string} root Tree to guard.
 * @param {string[]} [options] Its options.
 */
function runGuardNative(root, options = []) {
	const result = spawnSync(
		process.execPath,
		[path.join(root, repoPath('{tools.test}/test-features-manifest-no-drift.cjs')), ...options],
		{
			cwd: root,
			encoding: 'utf8'
		}
	);
	return { ...result, out: (result.stdout || '') + (result.stderr || '') };
}

/**
 * Checks that a guard run names exactly the perturbed outputs as drifted.
 * @param {object} result runGuard() result.
 * @param {string[]} perturbed Repository-relative outputs.
 * @returns {string[]} What is wrong with its receipt, one entry per output.
 */
function driftReceiptProblems(result, perturbed) {
	const output = (result.out || '').replace(/\x1b\[[0-9;]*m/g, '');
	const drifted =
		!result.error &&
		!result.signal &&
		result.status === 1 &&
		output.includes('[ERROR] generated output has drifted from its source:');
	const reported = output.split(/\r?\n/).filter((line) => line.startsWith('  - '));
	const named = (rel) => (line) =>
		line.startsWith(`  - ${rel} differs from what \`npm run gen\` produces`);
	return [
		...perturbed
			.filter((rel) => !drifted || !reported.some(named(rel)))
			.map((rel) => `${rel}: no valid, path-specific drift receipt\n${output}`),
		...reported
			.filter((line) => !perturbed.some((rel) => named(rel)(line)))
			.map((line) => `the drift receipt names an output nobody perturbed:\n${line}`)
	];
}

/** Exercises detection and byte preservation through the actual coverage path. */
function runCoverage({ fs: io = fs, runGuard = runGuardNative, root = ROOT } = {}) {
	const errors = [];
	function callGuard(options) {
		const before = new Map(
			PREVIOUSLY_UNGUARDED.map((rel) => {
				const abs = path.join(root, rel);
				return [rel, io.existsSync(abs) ? io.readFileSync(abs) : undefined];
			})
		);
		let primaryFailure;
		try {
			return runGuard(root, options);
		} catch (error) {
			primaryFailure = error;
			throw error;
		} finally {
			// A faulty guard may damage a neighbor or a clean control. Snapshot
			// every covered target, not only the intentionally perturbed output.
			const recoveryFailures = [];
			for (const [rel, bytes] of before) {
				const abs = path.join(root, rel);
				let changed = true;
				try {
					const exists = io.existsSync(abs);
					changed = bytes === undefined ? exists : !exists || !io.readFileSync(abs).equals(bytes);
				} catch (error) {
					recoveryFailures.push(
						new Error(`${rel}: comparison failed: ${error.message}`, { cause: error })
					);
				}
				if (!changed) continue;
				errors.push(`${rel}: the guard did not preserve the exact edited bytes`);
				try {
					if (bytes === undefined) {
						if (io.existsSync(abs)) io.unlinkSync(abs);
					} else io.writeFileSync(abs, bytes);
				} catch (error) {
					recoveryFailures.push(
						new Error(`${rel}: restoration failed: ${error.message}`, { cause: error })
					);
				}
			}
			if (recoveryFailures.length > 0) {
				if (primaryFailure !== undefined) recoveryFailures.unshift(primaryFailure);
				throw new AggregateError(recoveryFailures, 'Drift coverage recovery failed');
			}
		}
	}
	// Every pass runs every generator, so one pass perturbs all the outputs: it
	// must name exactly them, which also proves the tree had no drift of its own,
	// and a second pass over the restored tree must be green.
	const originals = new Map();
	for (const rel of PREVIOUSLY_UNGUARDED) {
		const abs = path.join(root, rel);
		if (io.existsSync(abs)) originals.set(rel, io.readFileSync(abs));
		else errors.push(`${rel}: expected generated output is missing`);
	}
	let perturbationFailure;
	try {
		for (const [rel, original] of originals) {
			const marker = rel.endsWith('.toml') ? '#' : '--';
			io.writeFileSync(
				path.join(root, rel),
				Buffer.concat([original, Buffer.from(`\n${marker} drift-guard coverage probe\n`)])
			);
		}
		// The outputs are stale by design: the pass of all at once is left to the clean tree.
		const result = callGuard(['--in-order']);
		errors.push(...driftReceiptProblems(result, [...originals.keys()]));
	} catch (error) {
		perturbationFailure = error;
		throw error;
	} finally {
		const failures = [];
		for (const [rel, original] of originals)
			try {
				io.writeFileSync(path.join(root, rel), original);
			} catch (error) {
				failures.push(
					new Error(`${rel}: original restoration failed: ${error.message}`, { cause: error })
				);
			}
		if (failures.length > 0) {
			// A failed recovery of the guard run already carries its own causes.
			if (perturbationFailure instanceof AggregateError)
				failures.unshift(...perturbationFailure.errors);
			else if (perturbationFailure !== undefined) failures.unshift(perturbationFailure);
			throw new AggregateError(failures, 'Drift perturbation recovery failed');
		}
	}
	const final = callGuard();
	if (final.error || final.signal || final.status !== 0)
		errors.push(`The drift guard is not green on the restored tree.\n${final.out || ''}`);
	return errors;
}

/**
 * Gives the private copy a Git index of its own files.
 * @param {string} root Private tree to index.
 */
function indexPrivateTree(root) {
	for (const args of [
		['init', '--quiet'],
		['add', '--all', '--force', '--', '.']
	]) {
		const result = spawnSync('git', args, { cwd: root, encoding: 'utf8', windowsHide: true });
		if (result.error || result.signal || result.status !== 0)
			throw new Error(
				`Drift fixture index refused: git ${args[0]} (status=${result.status}): ` +
					(result.error?.message || result.stderr || '').trim()
			);
	}
}

/** Copies current source bytes and confines every perturbation to that copy. */
function runIsolatedCoverage({ files, probe = runCoverage } = {}) {
	const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-drift-coverage-'));
	let failure;
	try {
		const selected =
			files ||
			gitPaths(ROOT, ['ls-files', '-z', '--cached', '--others', '--exclude-standard', '--']);
		for (const relative of new Set(selected)) {
			const source = path.resolve(ROOT, relative);
			const destination = path.resolve(temporary, relative);
			if (!source.startsWith(ROOT + path.sep) || !destination.startsWith(temporary + path.sep))
				throw new Error('Drift fixture path escapes its source or private tree');
			let entry;
			try {
				entry = fs.lstatSync(source);
			} catch {
				continue; // listed by git but deleted in the working tree
			}
			// A directory link (an untracked node_modules, a worktree-shared cache)
			// is never followed: copyFileSync on it fails EISDIR and a deep copy
			// would duplicate a tree the guard does not read. File links are kept
			// as links so a tracked link still resolves inside the copy.
			if (entry.isSymbolicLink()) {
				if (fs.statSync(source, { throwIfNoEntry: false })?.isDirectory() ?? true) continue;
				fs.mkdirSync(path.dirname(destination), { recursive: true });
				fs.symlinkSync(fs.readlinkSync(source), destination);
				continue;
			}
			if (!entry.isFile()) continue;
			fs.mkdirSync(path.dirname(destination), { recursive: true });
			fs.copyFileSync(source, destination);
		}
		// Generators that inventory tracked sources (the platform parity table)
		// read the Git index, so the private copy carries its own index of the
		// same files; node_modules is linked afterwards and stays untracked.
		indexPrivateTree(temporary);
		fs.symlinkSync(
			path.join(ROOT, 'node_modules'),
			path.join(temporary, 'node_modules'),
			process.platform === 'win32' ? 'junction' : 'dir'
		);
		return probe({ root: temporary });
	} catch (error) {
		failure = error;
		throw error;
	} finally {
		try {
			fs.rmSync(temporary, { recursive: true, force: true, maxRetries: 10, retryDelay: 100 });
		} catch (error) {
			if (failure) throw new AggregateError([failure, error], 'Drift fixture and cleanup failed');
			throw error;
		}
	}
}

module.exports = { runCoverage, runIsolatedCoverage };

if (require.main === module) {
	const errors = runIsolatedCoverage();
	if (errors.length > 0) {
		console.error('[ERROR] drift-guard coverage:');
		for (const error of errors) console.error('    - ' + error);
		process.exitCode = 1;
	} else {
		console.log(
			`[OK] The drift guard detects changes to all ${PREVIOUSLY_UNGUARDED.length} previously ` +
				'unguarded outputs and preserves their exact edited bytes.'
		);
	}
}
