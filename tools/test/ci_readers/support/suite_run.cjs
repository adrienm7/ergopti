// tools/test/ci_readers/support/suite_run.cjs

/**
 * ==============================================================================
 * MODULE: Run Of A Planted JavaScript Suite
 * DESCRIPTION:
 * Runs run-js-suite.cjs over a few planted checks, and reads what it prints and leaves.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const RUNNER = path.join(__dirname, '..', '..', 'run-js-suite.cjs');
const PLANT = path.join(__dirname, 'planted_suite.cjs');
const TICK = '5.000';
const says = (code) => ({ args: ['-e', code] });
const GREEN = { id: 'green', feature: 'alpha', ...says("console.log('quiet')") };
const RED = {
	id: 'red',
	feature: 'beta',
	...says("console.log('told'); console.error('why'); process.exit(3)")
};
const CHECKS = [GREEN, RED, { id: 'last', feature: 'alpha', ...says('') }];

/** Runs the command over planted checks, in a temporary folder of its own. */
function run(t, args = [], { checks = CHECKS, env = {}, ...plan } = {}) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-suite-run-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const { status, stdout, stderr } = spawnSync(
		process.execPath,
		['--require', PLANT, RUNNER, ...args],
		{
			encoding: 'utf8',
			input: 'never read',
			maxBuffer: 16 * 1024 * 1024,
			env: {
				...process.env,
				GITHUB_ACTIONS: '',
				GITHUB_SHA: '',
				GITHUB_RUN_ID: '',
				GITHUB_RUN_ATTEMPT: '',
				RUNNER_TEMP: folder,
				...env,
				PLANTED_SUITE: JSON.stringify({ checks, ...plan })
			}
		}
	);
	const [suite] = fs.readdirSync(folder).filter((name) => name.startsWith('ergopti-js-suite-'));
	const home = suite && path.join(folder, suite);
	const journal = suite
		? fs
				.readFileSync(path.join(home, 'timings.ndjson'), 'utf8')
				.trim()
				.split('\n')
				.map((line) => JSON.parse(line))
		: [];
	return { status, stdout, stderr, home, journal, folder };
}
const ran = ({ journal }) =>
	journal.filter(({ type }) => type === 'result').map(({ check_id }) => check_id);
const RULE = '='.repeat(50);
const END = '-'.repeat(50);

module.exports = { TICK, says, GREEN, RED, CHECKS, run, ran, RULE, END };
