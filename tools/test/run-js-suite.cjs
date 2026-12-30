// tools/test/run-js-suite.cjs

/**
 * ==============================================================================
 * MODULE: JS Validation Suite Runner
 * DESCRIPTION:
 * Single local entry point for the JavaScript/Node validation layer of CI. It
 * runs the same checks the GitHub "Validate ·" jobs run, in one command, and
 * prints a legible pass/fail summary so a contributor can reproduce and read a
 * CI failure without scrolling a multi-megabyte log or guessing which of a dozen
 * npm scripts maps to the red check.
 *
 * FEATURES & RATIONALE:
 * 1. One command: "npm run test:js" == the CI JS validation, so local and CI
 *    outcomes match. Pass --full to also run the slow property + mutation tests.
 * 2. Legible failures: each failing check prints the exact command to re-run it
 *    in isolation plus bounded opening and closing output and process status.
 * 3. Fail-fast aggregate: exits non-zero if any check fails, with a one-line
 *    summary CI annotators can surface.
 * 4. --jobs=<n> (or auto, the host's cores) runs the checks over one shared
 *    queue, longest first (unit-durations.json), under one timing journal.
 *    Fixed round-robin shares left two runners idle while the third ended with
 *    the slow checks. Each check prints its whole receipt when it ends, so
 *    receipts never interleave. A check that plants files in the real tree
 *    ("exclusive" in its suite.json entry) runs alone after all the others:
 *    one of them once listed such a file and found it gone.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();
// A check that runs Python must not write caches into the source folders that
// another one copies or lists at the same time.
process.env.PYTHONDONTWRITEBYTECODE = '1';

const path = require('node:path');
const fs = require('node:fs');
const os = require('node:os');
const { loadInventory, selectFeature, selectChecks } = require('./lib/js-feature-inventory.cjs');
const { SKIP_PREFIX } = require('./lib/host-capabilities.cjs');
const { MEASURED_PREFIX } = require('./lib/bound-measurements.cjs');
const { requireCiEquivalentHost } = require('./lib/host-toolchain.cjs');
const { hostJobs } = require('./lib/job-slots.cjs');
const { expectedSeconds } = require('./lib/unit-durations.cjs');
const { createReadGuard } = require('./lib/read-guard.cjs');
const { runChecks } = require('../optitest/src/runner.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
let FULL = false;
let FEATURE = null;
let LIST_FEATURES = false;
// --checks=<id,id,...> runs an exact subset (verify-change runs a changed
// feature's checks this way); --always runs the inventory's "always": true
// cross-cutting checks that verify-change selects for every change.
let CHECK_IDS = null;
// --only=<id,id,...> beside --feature runs those checks of the lot alone: what a
// CI lot runs when the change impact plan narrows it.
let ONLY = null;
// --jobs=<n|auto> runs the checks over n concurrent workers. A feature lot, what
// each CI runner executes, uses the host's cores unless told otherwise.
let JOBS = null;
const arguments_ = process.argv.slice(2);
for (let index = 0; index < arguments_.length; index++) {
	const argument = arguments_[index];
	if (argument === '--full' && !FULL) FULL = true;
	else if (argument === '--list-features' && !LIST_FEATURES) LIST_FEATURES = true;
	else if ((argument === '--feature' || argument.startsWith('--feature=')) && FEATURE === null) {
		FEATURE = argument === '--feature' ? arguments_[++index] : argument.slice('--feature='.length);
		if (typeof FEATURE !== 'string' || FEATURE.length === 0)
			throw new Error('A nonempty --feature selector is required.');
	} else if (argument.startsWith('--jobs=') && JOBS === null) {
		const value = argument.slice('--jobs='.length);
		JOBS = value === 'auto' ? hostJobs() : Number(value);
		if (!Number.isSafeInteger(JOBS) || JOBS < 1)
			throw new Error('--jobs requires a positive integer or auto.');
	} else if (argument === '--always' && CHECK_IDS === null) {
		CHECK_IDS = 'always';
	} else if (argument.startsWith('--only=') && ONLY === null) {
		ONLY = argument.slice('--only='.length).split(',');
		if (ONLY.some((id) => id === ''))
			throw new Error('--only requires a comma-separated list of check ids.');
	} else if (argument.startsWith('--checks=') && CHECK_IDS === null) {
		CHECK_IDS = argument.slice('--checks='.length).split(',');
		if (CHECK_IDS.some((id) => id.length === 0))
			throw new Error('--checks requires a comma-separated list of check ids.');
	} else throw new Error(`Unknown or duplicate JS suite argument: ${argument}`);
}
if ([FULL, FEATURE !== null, LIST_FEATURES, CHECK_IDS !== null].filter(Boolean).length > 1)
	throw new Error(
		'--feature, --checks, --always, --list-features and --full are mutually exclusive.'
	);

if (ONLY !== null && FEATURE === null) throw new Error('--only narrows a --feature lot.');
if (FULL && JOBS !== null) throw new Error('--full runs its checks one after another.');
if (JOBS === null) JOBS = FEATURE === null ? 1 : hostJobs();

/** The lot's checks --only names, refusing one the lot does not hold here. */
function narrowed(checks) {
	if (ONLY === null) return checks;
	const held = new Set(checks.map((check) => check.id));
	const foreign = ONLY.filter((id) => !held.has(id));
	if (foreign.length > 0)
		throw new Error('--only names checks this lot does not hold: ' + foreign.join(', '));
	return checks.filter((check) => ONLY.includes(check.id));
}

const inventory = loadInventory(ROOT);
const CHECKS =
	CHECK_IDS === null
		? narrowed(selectFeature(inventory, FEATURE, process.platform))
		: selectChecks(
				inventory,
				CHECK_IDS === 'always'
					? inventory.checks.filter((check) => check.always === true).map((check) => check.id)
					: CHECK_IDS,
				process.platform
			);
if (LIST_FEATURES) {
	console.log(
		JSON.stringify({
			features: inventory.features,
			inventory_sha256: inventory.digest,
			platform: process.platform,
			planned_count: CHECKS.length
		})
	);
	process.exit(0);
}

requireCiEquivalentHost('test:js');

runSuite().then(
	({ isGreen }) => process.exit(isGreen ? 0 : 1),
	(error) => {
		console.error(error);
		process.exit(1);
	}
);

/**
 * The slow suites --full adds after every check.
 * @returns {object[]}
 */
function slowChecks() {
	return [
		['slow-properties', 'property-based tests (fast-check)', 'test:properties'],
		['slow-mutation', 'mutation tests (Stryker)', 'test:mutation']
	].map(([id, name, script], index) => ({
		id,
		ordinal: inventory.checks.length + index + 1,
		name,
		cmd: 'npm',
		args: ['run', '--silent', script],
		repro: `npm run ${script}`
	}));
}

/**
 * What the journal tells of this run. A CI source identifies a CI invocation, not a
 * claim that a local working tree is clean.
 * @returns {object}
 */
function journalHeader() {
	const only = (pattern, value) => (pattern.test(value || '') ? value : null);
	const { GITHUB_SHA, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT } = process.env;
	let mode = FEATURE === null ? 'default' : 'feature';
	if (CHECK_IDS !== null) mode = 'checks';
	if (FULL) mode = 'full';
	return {
		suite: 'js',
		mode,
		feature: FEATURE,
		inventory_sha256: inventory.digest,
		ci_source_sha: only(/^[a-f0-9]{40}$/, GITHUB_SHA),
		ci_run_id: only(/^[1-9][0-9]*$/, GITHUB_RUN_ID),
		ci_run_attempt: only(/^[1-9][0-9]*$/, GITHUB_RUN_ATTEMPT)
	};
}

/**
 * Names a red check in GitHub's annotations: check names remain available through the
 * API when archived log access fails. Never copy command output, URLs or native
 * receipts here.
 * @param {{check: {name: string}}} result The red check.
 */
function annotate({ check }) {
	if (process.env.GITHUB_ACTIONS !== 'true') return;
	const name = check.name.replace(/%/g, '%25').replace(/\r/g, '%0D').replace(/\n/g, '%0A');
	console.log(`::error title=Shared validation check failed::${name}`);
}

/**
 * Runs the selected checks, one after another or over JOBS workers.
 * @returns {Promise<{isGreen: boolean}>}
 */
function runSuite() {
	const folder = fs.mkdtempSync(
		path.join(process.env.RUNNER_TEMP || os.tmpdir(), 'ergopti-js-suite-')
	);
	return runChecks(FULL ? [...CHECKS, ...slowChecks()] : CHECKS, {
		root: ROOT,
		folder,
		jobs: JOBS,
		header: journalHeader(),
		secondsOf: (check) => expectedSeconds('js', check.id),
		guard: createReadGuard(folder),
		marks: { skipped: SKIP_PREFIX, measured: MEASURED_PREFIX },
		words: {
			title: `Ergopti+ JS validation suite${FULL ? ' (full)' : ''}`,
			noun: 'JS check',
			advice: FULL
				? null
				: '   (run "npm run test:js -- --full" to also run property + mutation tests)'
		},
		onRed: annotate
	});
}
