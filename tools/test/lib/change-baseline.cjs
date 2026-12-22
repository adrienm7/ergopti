// tools/test/lib/change-baseline.cjs

/**
 * ==============================================================================
 * MODULE: Change Baseline
 * DESCRIPTION:
 * Answers which red results of a change are also red on its base: runs them on
 * the base commit, in a temporary worktree checked out on first use, and keeps
 * each answer for that commit (gate-evidence.cjs) so it is never asked twice.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { rel: repoRel, MANIFEST_REL, resolveIds } = require('#paths');
const Evidence = require('./gate-evidence.cjs');
const Features = require('./change-features.cjs');
const Verdict = require('./change-verdict.cjs');
const { hostJobs } = require('./job-slots.cjs');
const { isolatedGitEnv } = require('./isolated-git-env.cjs');
const { moduleOf, redModulesOfLog, runLuaShards } = require('./lua-shards.cjs');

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

/**
 * The names a Lua runner lists files under: relative to the driver folder.
 * @param {string} driver macos or linux.
 * @param {string[]} files Repo-relative test files.
 * @returns {string[]}
 */
function inDriver(driver, files) {
	const prefix = `${Features.APP_ROOT}/${driver}/`;
	return files.map((file) => file.slice(prefix.length));
}

/**
 * The runners of a base commit.
 * @param {object} options
 * @param {string} options.root Checkout of the change.
 * @param {string} options.baseRef Base commit of the change.
 * @param {Record<string, string>} options.ids The change's resolved path ids.
 * @param {Record<string, string>} options.driverOfGate Driver of each suite gate.
 * @param {(gate: string, info: object) => string|undefined} options.npmScriptOf
 *   The npm script a gate runs.
 * @param {(root: string, gate: string, info: object) => 'red'|'green'|null} options.runGateIn
 *   Runs a whole gate in a checkout.
 * @returns {{js: Function, lua: Function, gate: Function, dispose: () => void}}
 */
function baselineContext({
	root: repoRoot,
	baseRef,
	ids: repoIds,
	driverOfGate,
	npmScriptOf,
	runGateIn
}) {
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
				base = Verdict.createBaseWorktree(repoRoot, baseRef);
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
		return path.join(baseRoot, basePath(file, repoIds, baseIds));
	};
	// What is already known of this base commit is not run there again.
	let results = null;
	const known = () => (results ??= Evidence.openBaseResults({ root: repoRoot, base: baseRef }));
	/** Records which units were red on the base, and returns them all by name. */
	const remember = (gate, ran, red) => {
		if (ran.length > 0)
			known().record(
				gate,
				Object.fromEntries(ran.map((unit) => [unit, red.includes(unit) ? 'red' : 'green']))
			);
	};
	const runners = {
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
			const inventory = new Set(loadInventory(baseRoot).checks.map((check) => check.id));
			const present = ids.filter((id) => inventory.has(id));
			const unknown = ids.filter((id) => !inventory.has(id));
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
			const driver = driverOfGate[gate];
			const outcome = await runLuaShards({
				driver,
				driverRoot: path.join(app, driver),
				lists: lists.filter((_, index) => runnable[index]).map((files) => inDriver(driver, files)),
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
			const script = npmScriptOf(gate, info);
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
			const outcome = runGateIn(baseRoot, gate, info);
			if (outcome === null) return unknown;
			return { failed: outcome === 'red' ? [gate] : [], unknown: [] };
		}
	};
	return {
		js(ids) {
			const asked = ids.filter((id) => known().get('js', id) === null);
			const ran = asked.length > 0 ? runners.js(asked) : { failed: [], unknown: [] };
			remember(
				'js',
				asked.filter((id) => !ran.unknown.includes(id)),
				ran.failed
			);
			return {
				failed: ids.filter((id) => known().get('js', id) === 'red'),
				unknown: ran.unknown
			};
		},
		async lua(gate, lists) {
			const unitOf = (files) => files.join('\n');
			const asked = lists.filter((files) => known().get(gate, unitOf(files)) === null);
			const ran = asked.length > 0 ? await runners.lua(gate, asked) : [];
			// The verdict on a list is about its last file, the one that was red.
			const redLast = (index) => ran[index].red.includes(asked[index].at(-1));
			remember(
				gate,
				asked.filter((_, index) => !ran[index].unknown).map(unitOf),
				asked.filter((_, index) => redLast(index)).map(unitOf)
			);
			return lists.map((files) => {
				const outcome = known().get(gate, unitOf(files));
				return { red: outcome === 'red' ? [files.at(-1)] : [], unknown: outcome === null };
			});
		},
		gate(gate, info) {
			const unit = (info.files || [Evidence.WHOLE]).join('\n');
			if (known().get(gate, unit) === null) {
				const ran = runners.gate(gate, info);
				if (ran.unknown.length > 0) return ran;
				remember(gate, [unit], ran.failed.length > 0 ? [unit] : []);
			}
			return { failed: known().get(gate, unit) === 'red' ? [gate] : [], unknown: [] };
		},
		dispose() {
			if (base !== null) base.dispose();
			base = null;
		}
	};
}

module.exports = { baselineContext, basePath, inDriver };
