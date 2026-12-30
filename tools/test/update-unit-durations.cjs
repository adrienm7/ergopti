// tools/test/update-unit-durations.cjs

/**
 * ==============================================================================
 * MODULE: Unit Durations Updater
 * DESCRIPTION:
 * Brings unit-durations.json up to date with measured runs: the timing journals of
 * the JS suite (timings.ndjson), the reports of the Lua suites (their "timings")
 * and their logs (the "# lua_timing" lines).
 *
 * FEATURES & RATIONALE:
 * 1. Without a file, it downloads the timing artifacts that a CI run already
 *    keeps. Eight of the 25 slowest checks had no entry on 2026-12-30: finding the
 *    journals by hand was the step nobody took.
 * 2. CI runs only what a push touches, so a run rarely covers a suite whole. A
 *    measured unit takes its new duration; the others keep theirs.
 * 3. A unit that failed tells nothing of the time it takes when it passes.
 *
 * USAGE:
 *     npm run update:unit-durations                        the last completed CI run of dev
 *     npm run update:unit-durations -- --run=<id>          another run
 *     npm run update:unit-durations -- <file or folder>... runs of this host
 * The first two need an authenticated `gh`.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { readGitHubApi } = require('../ci/runner/github-api-read.cjs');
const { REPOSITORY } = require('../ci/release/site-deploy-admission.cjs');
const { cliOption } = require('../lib/host/cli-option.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { DURATIONS_FILE } = require('./lib/unit-durations.cjs');

// Below this a unit's place in the queue changes nothing measurable.
const SLOW_SECONDS = 3;
const LUA_TIMING = '# lua_timing ';
// The names ci-common.yml, ci-linux.yml and ci-macos.yml give their timing artifacts.
const ARTIFACTS = ['core-js-timings-*', 'lua-timings-*'];

/** Lists the files below the given paths. */
function filesBelow(target) {
	if (!fs.statSync(target).isDirectory()) return [target];
	return fs
		.readdirSync(target, { recursive: true, withFileTypes: true })
		.filter((entry) => entry.isFile())
		.map((entry) => path.join(entry.parentPath, entry.name));
}

/** The Lua timing rows of a file: a report holds them all, a log one per line. */
function luaRows(file, text) {
	if (file.endsWith('.json')) return JSON.parse(text).timings ?? [];
	return text
		.split('\n')
		.filter((line) => line.startsWith(LUA_TIMING))
		.map((line) => JSON.parse(line.slice(LUA_TIMING.length)));
}

/**
 * Reads the unit durations a set of runs measured.
 * @param {string[]} targets Files and folders.
 * @returns {Record<string, Map<string, number>>} Seconds per unit that passed, by suite.
 */
function measuredDurations(targets) {
	const suites = { js: new Map(), macos: new Map(), linux: new Map() };
	for (const file of targets.flatMap(filesBelow)) {
		const text = fs.readFileSync(file, 'utf8');
		if (file.endsWith('.ndjson')) {
			for (const line of text.split('\n').filter((row) => row.trim())) {
				const row = JSON.parse(line);
				if (row.type === 'result' && row.status === 'PASS')
					suites.js.set(row.check_id, row.duration_ms / 1000);
			}
			continue;
		}
		for (const row of luaRows(file, text))
			if (row.kind === 'module' && row.status === 'pass')
				suites[row.driver].set(row.name, row.elapsed_ms / 1000);
	}
	return suites;
}

/**
 * Brings one suite's entry up to date.
 * @param {{typical: number, slow: Record<string, number>}} known Its present entry.
 * @param {Map<string, number>} durations Seconds per measured unit.
 * @param {(unit: string) => boolean} exists Whether the suite still holds a unit.
 * @returns {{typical: number, slow: Record<string, number>}}
 */
function updatedEntry(known, durations, exists) {
	const kept = Object.entries(known.slow).filter(([unit]) => !durations.has(unit) && exists(unit));
	const slow = [...durations].filter(([, seconds]) => seconds >= SLOW_SECONDS);
	const rest = [...durations.values()].filter((seconds) => seconds < SLOW_SECONDS);
	const mean = rest.reduce((total, seconds) => total + seconds, 0) / Math.max(1, rest.length);
	// Fewer quick units than the suite has slow ones are too few to speak for the others.
	const isSample = rest.length > kept.length + slow.length;
	return {
		typical: isSample ? Math.round(mean * 1000) / 1000 : known.typical,
		slow: Object.fromEntries(
			[...slow.map(([unit, seconds]) => [unit, Math.round(seconds)]), ...kept].sort(
				(a, b) => b[1] - a[1] || (a[0] < b[0] ? -1 : 1)
			)
		)
	};
}

/** The last completed CI run of dev. */
function lastRun(readApi) {
	const [run] = readApi(
		`repos/${REPOSITORY}/actions/workflows/ci.yml/runs?branch=dev&status=completed&per_page=1`
	).workflow_runs;
	if (!run) throw new Error('No completed CI run of dev was found.');
	return String(run.id);
}

/**
 * Downloads the timings of a CI run into a folder.
 * @param {string} run Numeric run id.
 * @param {string} folder Where to.
 */
function downloadTimings(run, folder) {
	const patterns = ARTIFACTS.flatMap((name) => ['--pattern', name]);
	execFileSync('gh', ['run', 'download', run, '--repo', REPOSITORY, '--dir', folder, ...patterns], {
		stdio: ['ignore', 'inherit', 'inherit']
	});
}

/** Rewrites the table with what the files and folders measured. */
function update(targets) {
	const table = JSON.parse(fs.readFileSync(DURATIONS_FILE, 'utf8'));
	const checks = new Set(loadInventory(REPO_ROOT).checks.map(({ id }) => id));
	const measured = Object.entries(measuredDurations(targets)).filter(([, { size }]) => size > 0);
	if (measured.length === 0) throw new Error('No unit duration was found there.');
	for (const [suite, durations] of measured) {
		// A Lua module may live in a package: an entry it leaves behind orders nothing.
		const exists = (unit) => suite !== 'js' || checks.has(unit);
		table[suite] = updatedEntry(table[suite], durations, exists);
		const slow = Object.keys(table[suite].slow).length;
		console.log(`${suite}: ${durations.size} units measured, ${slow} slow`);
	}
	const temporary = `${DURATIONS_FILE}.${process.pid}.tmp`;
	fs.writeFileSync(temporary, `${JSON.stringify(table, null, '\t')}\n`, 'utf8');
	fs.renameSync(temporary, DURATIONS_FILE);
}

function main(targets) {
	if (targets.length > 0) return update(targets);
	const run = cliOption('run') ?? lastRun(readGitHubApi);
	if (!/^\d+$/.test(run)) throw new Error(`A CI run has a numeric id, not ${run}.`);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-unit-durations-'));
	try {
		downloadTimings(run, folder);
		update([folder]);
		console.log(`Measured by CI run ${run}.`);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

module.exports = { ARTIFACTS, measuredDurations, updatedEntry };

if (require.main === module)
	main(process.argv.slice(2).filter((argument) => !argument.startsWith('--')));
