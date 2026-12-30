// tools/test/push_gates/helpers/gate_run.cjs

/**
 * ==============================================================================
 * MODULE: One Run Of The Planner
 * DESCRIPTION:
 * Runs verify-change as its command does, with a change, programs and a base that are
 * the test's own, and answers its exit status, what it said and what it started.
 * ==============================================================================
 */

'use strict';

const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const path = require('node:path');
const Impact = require('../../../ci/scope/change-impact.cjs');
const { Evidence, loadPlanner } = require('./planner.cjs');

// The run that starts these tests may be scoped itself: its changed files are not theirs.
delete process.env.VERIFY_CHANGE_SCOPE;

// The lanes of a range are read from the whole repository: a test that needs them says so.
const NO_LANE = { lanes: {}, tail: {}, reasons: {}, features: [] };

/** The rows run-js-suite.cjs leaves for checks with these outcomes. */
function writeJournal(folder, outcomes, { isWhole = true } = {}) {
	const run = path.join(folder, 'ergopti-js-suite-x');
	fs.mkdirSync(run);
	const rows = Object.entries(outcomes).map(([check_id, status]) => ({
		type: 'result',
		check_id,
		status
	}));
	if (isWhole) rows.push({ type: 'complete' });
	fs.writeFileSync(
		path.join(run, 'timings.ndjson'),
		rows.map((row) => JSON.stringify(row)).join('\n')
	);
}

/**
 * Runs the planner on a change.
 * @param {object} t The test.
 * @param {string[]} args Its options.
 * @param {object} [change]
 * @param {string[]} [change.changed] Changed files; `a.txt` by default.
 * @param {Record<string, string>} [change.files] Files of the repository.
 * @param {object[]} [change.checks] The JS inventory.
 * @param {(script: string, args: string[], options: object) => object} [change.npm] Answers
 *   an npm script; it passes by default.
 * @param {Record<string, Function>} [change.programs] Answers other programs.
 * @param {Function} [change.spawn] Starts a background suite (luaSuite).
 * @param {object} [change.baseline] What the base of the change answers.
 * @param {object} [change.doubles] Other modules.
 * @returns {{outcome: number|Promise<number>, said: string[], errors: string[], started: object[]}}
 */
function runPlanner(t, args, change = {}) {
	const {
		changed = ['a.txt'],
		npm = () => ({ status: 0 }),
		programs = {},
		spawn,
		baseline = {},
		doubles = {},
		...repository
	} = change;
	const said = [];
	const errors = [];
	const started = [];
	t.mock.method(console, 'log', (line) => said.push(line));
	t.mock.method(console, 'error', (line) => errors.push(line));
	const spawnSync = (command, given, options) => {
		if (programs[command]) return programs[command](given, options);
		if (command !== 'npm') throw new Error(`unexpected program ${command}`);
		const [, script, , ...extra] = given;
		started.push({ script, given, extra, options });
		// The planner keeps the journal of a red for its reader; this test has none.
		const journal = options.env?.RUNNER_TEMP;
		// This test may itself run under a suite, whose journal the options then name.
		if (journal && journal !== process.env.RUNNER_TEMP)
			t.after(() => fs.rmSync(journal, { recursive: true, force: true }));
		return { status: 0, signal: null, ...npm(script, extra, options) };
	};
	const planner = loadPlanner({
		checks: [{ id: 'always', args: [], always: true }],
		...repository,
		doubles: {
			'./lib/host-toolchain.cjs': { requireCiEquivalentHost: () => {} },
			'../lib/host/git-paths.cjs': {
				// A range gives paths; the working tree gives them after their status.
				gitPaths: (root, [command]) =>
					command === 'diff' ? changed : changed.map((file) => ` M ${file}`)
			},
			'../lib/modules/commit-scopes.cjs': { rangeSubjects: () => [], refuseSubjects: () => [] },
			'../lint/check-mount-edits.cjs': { rangeMismatches: () => [] },
			'../ci/scope/change-impact.cjs': {
				...Impact,
				LANES: [],
				repositoryPorts: () => ({}),
				planImpact: () => NO_LANE
			},
			'./lib/gate-evidence.cjs': { ...Evidence, openEvidence: () => null },
			'./lib/nearest-ahk-tests.cjs': { nearestAhkTests: (files) => files },
			'./lib/change-baseline.cjs': {
				...require('../../lib/change-baseline.cjs'),
				baselineContext: (of) => ({
					of,
					changedFiles: () => [],
					js: () => ({}),
					lua: async (gate, asked) => asked.map(() => ({ red: [], unknown: false })),
					gate: () => [],
					wine: () => null,
					dispose() {},
					...(typeof baseline === 'function' ? baseline(of) : baseline)
				})
			},
			'node:child_process': { spawnSync, execFileSync: () => '', ...(spawn ? { spawn } : {}) },
			...doubles
		}
	});
	return { outcome: planner.main(args), said, errors, started, planner };
}

/** A background suite that ends with this status and report once the gates before it did. */
function luaSuite(answers) {
	const runs = [];
	const spawn = (command, args, options) => {
		const child = new EventEmitter();
		const value = (name) => args.find((one) => one.startsWith(`--${name}=`)).slice(name.length + 3);
		const { status = 0, signal = null, log = 'ok\n', report, error } = answers.shift() ?? {};
		runs.push({ command, args, options, child, list: fs.readFileSync(value('files'), 'utf8') });
		child.exitCode = null;
		child.kill = () => (child.killed = true);
		fs.writeSync(options.stdio[1], log);
		if (report) fs.writeFileSync(value('report'), JSON.stringify(report));
		setImmediate(() => {
			if (error) child.emit('error', new Error(error));
			else child.emit('close', status, signal);
		});
		return child;
	};
	return { spawn, runs };
}

/** Evidence that notes what it is told of. */
function noting() {
	const records = [];
	return {
		records,
		doubles: {
			'./lib/gate-evidence.cjs': {
				...Evidence,
				openEvidence: () => ({
					passed: () => new Set(),
					carried: () => new Map(),
					record: (...args) => records.push(args)
				})
			}
		}
	};
}

module.exports = { luaSuite, noting, runPlanner, writeJournal };
