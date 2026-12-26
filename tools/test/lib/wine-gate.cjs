// tools/test/lib/wine-gate.cjs

/**
 * ==============================================================================
 * MODULE: Wine Gate
 * DESCRIPTION:
 * How verify-change runs and judges the Windows driver's gates on a Linux host:
 * the load check, the test files of the change with every meta test, and the
 * end-to-end corpus.
 *
 * FEATURES & RATIONALE:
 * 1. A host that cannot run a gate defers it with the reason and the install
 *    command. It never passes: a skip that counted as a pass hid a suite that no
 *    longer loaded.
 * 2. Reds are judged test by test, not by whole gate: an old red in a file does
 *    not excuse a new one beside it.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { APP_ROOT } = require('./change-features.cjs');
const { keptPath, runnerPath } = require('../../lib/drivers/driver-tests.cjs');
const { wasInterrupted } = require('./gate-interruption.cjs');
const host = require('./wine-host.cjs');
const ledger = require('./ahk-wine-ledger.cjs');

const SUITE = path.join(__dirname, '..', 'run-ahk-wine-suite.cjs');
// The whole suite took 27 min on 4 cores; a full audit may take twice that.
const FULL_BUDGET_S = 3600;
const TESTS_PREFIX = `${APP_ROOT}/windows/tests/`;

/**
 * Runs the suite's command with a private report.
 * @param {string[]} args Its selection.
 * @param {string[]|null} files Files below windows/tests/, listed for it.
 * @param {string} root Checkout whose driver runs.
 * @param {string} [driver] Its Windows folder, when a base keeps it elsewhere.
 * @returns {object} spawnSync result with the parsed report as `wine`.
 */
function execute(args, files, root, driver = path.join(root, APP_ROOT, 'windows')) {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'verify-change-wine-'));
	const report = path.join(dir, 'report.json');
	try {
		if (files) {
			const list = path.join(dir, 'files.txt');
			fs.writeFileSync(list, files.map((file) => `${file}\n`).join(''));
			args = [...args, `--files=${list}`];
		}
		const result = spawnSync(
			process.execPath,
			[SUITE, ...args, `--driver=${driver}`, `--report=${report}`],
			{ cwd: root, stdio: 'inherit' }
		);
		if (fs.existsSync(report))
			return { ...result, wine: JSON.parse(fs.readFileSync(report, 'utf8')) };
		if (wasInterrupted(result)) return result;
		return { ...result, error: new Error('the Wine run ended without a report') };
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
}

/**
 * Runs one gate, or says why this host, which is not Windows, cannot.
 * @param {string} gate Gate name.
 * @param {string} mode load-check, suite or e2e.
 * @param {string[]|undefined} files Repo-relative test files of the change; none
 *   for the whole suite.
 * @param {string} root Checkout whose driver runs.
 * @returns {object} spawnSync-like result.
 */
function run(gate, mode, files, root) {
	const reason = host.unavailable();
	if (reason) return { skipped: `the Windows CI alone runs ${gate}: ${reason}` };
	if (mode !== 'suite') return execute([`--${mode}`], null, root);
	if (!Array.isArray(files)) return execute(['--all', `--budget=${FULL_BUDGET_S}`], null, root);
	const listed = files.map((file) => runnerPath(file).slice(TESTS_PREFIX.length));
	return execute(['--with-meta'], listed, root);
}

/**
 * Runs exact test files again; none means the load check.
 * @returns {object|null} The report, or null when the run gave none.
 */
function rerun(mode, files, root, driver) {
	if (mode === 'e2e') return execute(['--e2e'], null, root, driver).wine || null;
	if (files.length === 0) return execute(['--load-check'], null, root, driver).wine || null;
	return execute([], files, root, driver).wine || null;
}

/**
 * Runs red test files on the base of the change.
 * @param {string} gate Gate name.
 * @param {string} mode Its mode.
 * @param {string[]} files Files below windows/tests/.
 * @param {string} root The base checkout.
 * @param {string} tests Its windows/tests folder, where that commit keeps it.
 * @returns {object|null} The report, or null when the base has none of them.
 */
function baseReport(gate, mode, files, root, tests) {
	const present = files.filter(
		(file) =>
			fs.existsSync(path.join(tests, file)) ||
			fs.existsSync(path.join(root, keptPath(TESTS_PREFIX + file, root)))
	);
	if (files.length > 0 && present.length === 0) return null;
	console.log(`verify-change: running ${gate} reds on the base under Wine...`);
	return rerun(mode, present, root, path.dirname(tests));
}

/**
 * Splits a red report into what the change introduced and what it did not.
 * @param {string} gate Gate name.
 * @param {string} mode Its mode.
 * @param {object} report Its report.
 * @param {string} root The change's checkout.
 * @param {(gate: string, mode: string, files: string[]) => object|null} onBase Runs files on the base.
 * @returns {object} A change-verdict.cjs verdict.
 */
function judge(gate, mode, report, root, onBase) {
	return ledger.classifyRed(report, {
		retry: (files) => {
			console.log(`verify-change: re-running ${files.length} red test file(s) under Wine...`);
			return rerun(mode, files, root);
		},
		baseline: (files) => onBase(gate, mode, files)
	});
}

module.exports = { run, baseReport, judge };
