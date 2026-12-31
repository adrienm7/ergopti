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
const { outputsOf } = require('./check-outputs.cjs');
const Evidence = require('./gate-evidence.cjs');
const Features = require('./change-features.cjs');
const Verdict = require('./change-verdict.cjs');
const { hostJobs } = require('./job-slots.cjs');
const { isolatedGitEnv } = require('./isolated-git-env.cjs');
const { moduleOf, failuresOfLog, redNames, runLuaShards } = require('./lua-shards.cjs');
const WineGate = require('./wine-gate.cjs');
const { runnerPath } = require('../../lib/drivers/driver-tests.cjs');
const { formerFile, formerName } = require('../../lib/text/former-name.cjs');

// The name what a JS check says on the base is kept under.
const JS_OUTPUT = 'js-output';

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
	return files.map((file) => runnerPath(file).slice(prefix.length));
}

/**
 * The base checkout of a change, created on first use.
 * @param {string} repoRoot Checkout of the change.
 * @param {string} baseRef Base commit of the change.
 * @param {Record<string, string>} repoIds The change's resolved path ids.
 * @returns {{root: () => string|null, place: (file: string) => string, dispose: () => void}}
 *   root() is null when the base cannot be checked out, which proves nothing;
 *   place() is where a file of the change sits in the base.
 */
function baseCheckout(repoRoot, baseRef, repoIds) {
	let base = null;
	let baseIds = null;
	let unavailable = false;
	const root = () => {
		if (base === null && !unavailable) {
			console.log(
				`verify-change: checking ${baseRef} out to re-run the red results on the base...`
			);
			try {
				base = Verdict.createBaseWorktree(repoRoot, baseRef);
			} catch (error) {
				unavailable = true;
				console.error(
					`verify-change: the base cannot be checked out (${error.message}); its reds block.`
				);
			}
		}
		return base && base.root;
	};
	return {
		root,
		place(file) {
			baseIds ??= resolveIds(
				JSON.parse(fs.readFileSync(path.join(base.root, MANIFEST_REL), 'utf8'))
			);
			return formerFile(base.root, basePath(file, repoIds, baseIds));
		},
		dispose() {
			if (base !== null) base.dispose();
			base = null;
		}
	};
}

/**
 * Runs JS checks on the base.
 * @param {string} baseRoot Base checkout.
 * @param {string[]} ids Check ids.
 * @returns {{said: Record<string, string[]>, unknown: string[]}} What each says there, nothing
 *   when it passes; a check the base lacks is unknown there.
 */
function runBaseChecks(baseRoot, ids) {
	const inBase = (...parts) => formerFile(baseRoot, repoRel('tools.test', ...parts));
	const { loadInventory } = require(inBase('lib', 'js-feature-inventory.cjs'));
	const inventory = loadInventory(baseRoot).checks.map((check) => check.id);
	const former = new Map(ids.map((id) => [id, formerName(id, inventory)]));
	const present = ids.filter((id) => inventory.includes(former.get(id)));
	const unknown = ids.filter((id) => !present.includes(id));
	if (present.length === 0) return { said: {}, unknown };
	const journal = fs.mkdtempSync(path.join(os.tmpdir(), 'verify-change-base-js-'));
	spawnSync(
		process.execPath,
		[inBase('run-js-suite.cjs'), `--checks=${present.map((id) => former.get(id)).join(',')}`],
		{
			cwd: baseRoot,
			stdio: 'inherit',
			env: { ...isolatedGitEnv(), RUNNER_TEMP: journal }
		}
	);
	const red = Verdict.redChecksFromJournals(journal);
	const outputs = outputsOf(journal, baseRoot);
	const said = (id) => (red.includes(id) ? (outputs.get(id)?.lines ?? ['no output']) : []);
	return { said: Object.fromEntries(present.map((id) => [id, said(former.get(id))])), unknown };
}

/**
 * Where the base keeps what a Lua run needs. Each tree is placed by its own path
 * id: the folder that holds the trees has none, so it may not exist in the base.
 * @param {(file: string) => string} place Where a file of the change sits in the base.
 * @param {string} driver macos or linux.
 * @returns {{selector: string, driverRoot: string}} The runner's file selector and
 *   the driver folder.
 */
function baseLuaPaths(place, driver) {
	return {
		selector: place(`${Features.APP_ROOT}/common/tests/lua/core/runner_files.lua`),
		driverRoot: place(`${Features.APP_ROOT}/${driver}`)
	};
}

/**
 * Runs lists of test files of a Lua suite on the base, each list in its own
 * runner process.
 * @param {object} checkout baseCheckout(), checked out.
 * @param {string} driver macos or linux.
 * @param {string[][]} lists Repo-relative test files of the change.
 * @returns {Promise<{red: string[], unknown: boolean}[]>} What is red in the last
 *   file of each list; a list the base cannot run whole is unknown there.
 */
async function runBaseLuaLists(checkout, driver, lists) {
	const unknown = { red: [], unknown: true };
	const { selector, driverRoot } = baseLuaPaths(checkout.place, driver);
	const selects = fs.existsSync(selector);
	const runnable = lists.map(
		(files) => selects && files.every((file) => fs.existsSync(checkout.place(file)))
	);
	if (!runnable.includes(true)) return lists.map(() => unknown);
	const outcome = await runLuaShards({
		driver,
		driverRoot,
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
		const failures = failuresOfLog(shard.output);
		const last = shard.files.at(-1);
		// A lone file's exit status is its verdict even when no line names it.
		const isRed = failures.has(moduleOf(last)) || (files.length === 1 && shard.status !== 0);
		return { red: isRed ? redNames(last, failures) : [], unknown: false };
	});
}

/**
 * The npm scripts of a checkout, and how it spells one of them.
 * @param {string} root The checkout, whose names may be older.
 * @param {string} script The present name.
 * @returns {{name: string, exists: boolean}}
 */
function scriptIn(root, script) {
	const { scripts = {} } = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
	const name = formerName(script, scripts);
	return { name, exists: Boolean(scripts[name]) };
}

/**
 * Whether the base can run a whole gate of the change.
 * @param {object} checkout baseCheckout(), checked out.
 * @param {string|undefined} script The npm script the gate runs.
 * @param {object} info Its selection.
 * @returns {boolean}
 */
function baseHasGate(checkout, script, info) {
	const baseRoot = checkout.root();
	if (script && !scriptIn(baseRoot, script).exists) return false;
	if (!Array.isArray(info.files)) return true;
	// A listed AutoHotkey suite needs the files and a runner that takes a list.
	const framework = checkout.place(`${Features.APP_ROOT}/windows/tests/test_framework.ahk`);
	return (
		info.files.every((file) => fs.existsSync(checkout.place(file))) &&
		fs.existsSync(framework) &&
		fs.readFileSync(framework, 'utf8').includes('_AHK_FILES_LIST')
	);
}

/**
 * Which failures of a whole gate the base has too, from what is kept or from a run.
 * @param {{known: () => object, remember: Function, run: () => object|null}} base
 *   What is kept of the base, how to keep more, and how to run the gate there.
 * @param {string} gate Gate name.
 * @param {object} info Its selection.
 * @param {string[]} names Failures of the change (gate-failures.cjs).
 * @returns {string[]} Those red on the base.
 */
function redOnBase({ known, remember, run }, gate, info, names) {
	const unitOf = (name) => [...(info.files || [Evidence.WHOLE]), name].join('\n');
	const kept = (name) => known().get(gate, unitOf(name));
	if (names.some((name) => kept(name) === null)) {
		const found = run();
		if (found === null) return [];
		const red = names.filter((name) => found.names.includes(name));
		// A run that did not tell everything proves no failure absent.
		remember(gate, (found.hidden ? red : names).map(unitOf), red.map(unitOf));
	}
	return names.filter((name) => kept(name) === 'red');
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
 * @param {(root: string, gate: string, info: object) => {names: string[], hidden: string|null}|null} options.runGateIn
 *   Runs a whole gate in a checkout and reads what failed there.
 * @returns {{js: Function, lua: Function, gate: Function, wine: Function, changedFiles: () => string[], dispose: () => void}}
 */
function baselineContext({ root, baseRef, ids: repoIds, driverOfGate, npmScriptOf, runGateIn }) {
	const checkout = baseCheckout(root, baseRef, repoIds);
	// What is already known of this base commit is not run there again.
	let results = null;
	const known = () => (results ??= Evidence.openBaseResults({ root, base: baseRef }));
	/** Keeps which of the units that ran were red. */
	const remember = (gate, ran, red) => {
		if (ran.length > 0)
			known().record(
				gate,
				Object.fromEntries(ran.map((unit) => [unit, red.includes(unit) ? 'red' : 'green']))
			);
	};
	return {
		changedFiles: Verdict.watchTrackedFiles(root),
		/** What each JS check red on the base says there, by id. */
		js(ids) {
			// The lines each check says there; none when it is green.
			const kept = (id) => known().get(JS_OUTPUT, id);
			const asked = ids.filter((id) => kept(id) === null);
			let ran = { said: {}, unknown: [] };
			if (asked.length > 0)
				ran = checkout.root()
					? runBaseChecks(checkout.root(), asked)
					: { said: {}, unknown: asked };
			known().record(JS_OUTPUT, ran.said);
			return Object.fromEntries(
				ids.filter((id) => kept(id)?.length > 0).map((id) => [id, kept(id)])
			);
		},
		async lua(gate, questions) {
			// The verdict is about a test of the last file, after the ones before it.
			const unitOf = (files, name) => [...files, name].join('\n');
			const outcome = ({ files }, name) => known().get(gate, unitOf(files, name));
			const asked = questions.filter((question) =>
				question.names.some((name) => outcome(question, name) === null)
			);
			if (asked.length > 0 && checkout.root()) {
				const ran = await runBaseLuaLists(
					checkout,
					driverOfGate[gate],
					asked.map(({ files }) => files)
				);
				asked.forEach(({ files, names }, index) => {
					if (ran[index].unknown) return;
					remember(
						gate,
						names.map((name) => unitOf(files, name)),
						ran[index].red.map((name) => unitOf(files, name))
					);
				});
			}
			return questions.map((question) => ({
				red: question.names.filter((name) => outcome(question, name) === 'red'),
				unknown: question.names.some((name) => outcome(question, name) === null)
			}));
		},
		/** Which of the named failures of a whole gate are red on the base too. */
		gate(gate, info, names) {
			const run = () =>
				checkout.root() && baseHasGate(checkout, npmScriptOf(gate, info), info)
					? runGateIn(checkout.root(), gate, info)
					: null;
			return redOnBase({ known, remember, run }, gate, info, names);
		},
		/** Runs Windows test files under Wine on the base; null when it cannot say. */
		wine(gate, mode, files) {
			if (!checkout.root()) return null;
			const tests = checkout.place(`${Features.APP_ROOT}/windows/tests`);
			return WineGate.baseReport(gate, mode, files, checkout.root(), tests);
		},
		dispose: checkout.dispose
	};
}

module.exports = { baselineContext, baseLuaPaths, basePath, inDriver, scriptIn };
