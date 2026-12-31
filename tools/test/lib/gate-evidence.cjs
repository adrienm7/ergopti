// tools/test/lib/gate-evidence.cjs

/**
 * ==============================================================================
 * MODULE: Gate Evidence
 * DESCRIPTION:
 * Remembers, for one exact commit, which units of verification passed, and for
 * one exact base commit, which were red or green there. A gate that has just
 * passed is then not run again by the pre-push hook, and a red the base shares
 * is recognised without checking the base out again.
 *
 * FEATURES & RATIONALE:
 * 1. The store, its key and its age are those of the check runner (evidence.cjs);
 *    here are this repository's gates and the ref its changes join.
 * 2. A unit is a JS check, a Lua test file, or a whole gate that has no parts. Only a
 *    unit that ran and passed is recorded; an excused or skipped one never is.
 * ==============================================================================
 */

'use strict';

const { windowsTestName } = require('../../lib/drivers/driver-tests.cjs');
const Store = require('../../optitest/src/evidence.cjs');
const repoPaths = require('#paths');
const { loadInventory } = require('./change-features.cjs');
const { checkSources } = require('./check-sources.cjs');
const { checksFromJournals } = require('./change-verdict.cjs');

const { MAX_AGE_MS, MAX_RECORDS, STORE_NAME, describeReuse } = Store;
// The branch every change joins.
const INTEGRATION = 'refs/remotes/origin/dev';

/** The variables the sources of the checks name, and those of the drivers' own tools. */
function namedVariables() {
	const names = new Set();
	for (const check of loadInventory(repoPaths.REPO_ROOT).checks)
		for (const { source } of checkSources(check))
			for (const [name] of source.matchAll(/\b[A-Za-z_][A-Z0-9_]{2,}\b/g)) names.add(name);
	return (name) => name.startsWith('ERGOPTI_') || names.has(name);
}

let host = null;
/**
 * This host, with the variables the checks name (evidence.cjs); read once a run.
 * @param {Record<string, string|undefined>} [environment]
 * @returns {string}
 */
function hostFingerprint(environment) {
	if (environment) return Store.hostFingerprint(environment, namedVariables());
	host ??= Store.hostFingerprint(process.env, namedVariables());
	return host;
}

/** The evidence of the commit under test (evidence.cjs), against dev. */
const openEvidence = (options) =>
	Store.openEvidence({ integration: INTEGRATION, host: hostFingerprint(), ...options });

/** The results of a base commit (evidence.cjs) on this host. */
const openBaseResults = (options) => Store.openBaseResults({ host: hostFingerprint(), ...options });

// The gates that run JS checks share one namespace of check ids.
const JS_GATES = new Set(['js', 'cross-cutting', 'feature-js']);
// The one unit of a gate that reports nothing smaller.
const WHOLE = 'whole gate';

/** The name a gate's units are kept under. */
function evidenceName(gate) {
	return JS_GATES.has(gate) ? 'js' : gate;
}

/**
 * Splits the selected gates into what still has to run and what already passed.
 * @param {Map<string, object>} gates Selected gates.
 * @param {object|null} evidence openEvidence() result.
 * @param {string[]} alwaysChecks The ids the cross-cutting gate runs.
 * @returns {{left: Map<string, object>, reused: Map<string, string>}} Gates
 *   narrowed to their remaining units, and what is reused of the others, in words.
 */
function splitByEvidence(gates, evidence, alwaysChecks) {
	const left = new Map();
	const reused = new Map();
	for (const [gate, info] of gates) {
		const parts = gate === 'cross-cutting' ? 'checks' : info.checks ? 'checks' : 'files';
		const units = (gate === 'cross-cutting' ? alwaysChecks : info[parts]) || [WHOLE];
		const name = evidenceName(gate);
		const passed = evidence ? evidence.passed(name) : new Set();
		const open = units.filter((unit) => !passed.has(unit));
		const carried = evidence && open.length > 0 ? evidence.carried(name, open) : new Map();
		const remaining = open.filter((unit) => !carried.has(unit));
		if (remaining.length === units.length) {
			left.set(gate, info);
			continue;
		}
		reused.set(gate, describeReuse(units.length - open.length, carried));
		if (remaining.length > 0) left.set(gate, { ...info, [parts]: remaining });
	}
	return { left, reused };
}

/**
 * The test files a Wine run proved. A run its budget cut, or with one red, still
 * proves the files that ended before it: repeating them cost 900 s a push, and the
 * files left out never had their turn.
 * @param {string[]|undefined} files The listed files, repo-relative; none for the whole suite.
 * @param {number|null} status Exit status of the runner.
 * @param {{tests: object[], notRun: string[], unlisted: object[], stale: object[]}} report
 * @returns {string[]}
 */
function wineProven(files, status, { tests, notRun, unlisted, stale }) {
	const whole = status === 0 && notRun.length === 0;
	if (!files || whole) return whole ? files || [WHOLE] : [];
	// AutoHotkey names files without regard to case.
	const named = (results) => results.map(({ file }) => file.toLowerCase());
	const open = new Set([
		...notRun.map((file) => file.toLowerCase()),
		...named([...unlisted, ...stale])
	]);
	const ran = new Set(named(tests));
	return files.filter((file) => {
		const name = windowsTestName(`/${file}`).toLowerCase();
		return ran.has(name) && !open.has(name);
	});
}

/**
 * The units a finished gate proved: those that ran and passed, never one that
 * was skipped, excused or cut short.
 * @param {string} gate Gate name.
 * @param {object} info Its selection.
 * @param {object} res Its spawnSync-like result.
 * @returns {string[]}
 */
function provenUnits(gate, info, res) {
	if (res.skipped || res.error || res.signal) return [];
	if (JS_GATES.has(gate)) return res.journal ? checksFromJournals(res.journal).passed : [];
	if (res.shards)
		return res.shards.flatMap(({ files, red }) => files.filter((file) => !red.includes(file)));
	if (res.wine) return wineProven(info.files, res.status, res.wine);
	return res.status === 0 ? info.files || [WHOLE] : [];
}

/** What each unit of a finished gate opened, for the gates that observe it. */
const openedUnits = ({ shards = [] }) =>
	new Map(shards.flatMap(({ opened }) => Object.entries(opened)));

module.exports = {
	MAX_AGE_MS,
	MAX_RECORDS,
	STORE_NAME,
	WHOLE,
	evidenceName,
	hostFingerprint,
	openBaseResults,
	openEvidence,
	openedUnits,
	provenUnits,
	splitByEvidence
};
