// tools/test/ci_readers/support/planted_suite.cjs

/**
 * ==============================================================================
 * MODULE: Planted JavaScript Suite
 * DESCRIPTION:
 * Loaded before run-js-suite.cjs in its own process: the runner then finds the few checks
 * of PLANTED_SUITE instead of the repository's, and a clock that moves 5 ms a reading, or as told.
 * ==============================================================================
 */

'use strict';

const childProcess = require('node:child_process');
const { performance } = require('node:perf_hooks');

const LIB = '../../lib/';
const planted = process.env.PLANTED_SUITE;
if (planted && /run-js-suite\.cjs$/.test(process.argv[1] ?? '')) {
	const {
		checks,
		platform = 'linux',
		jobs = 3,
		refused = [],
		guarded = false,
		lose,
		breaks = false,
		deaf = false,
		clock = []
	} = JSON.parse(planted);
	delete process.env.PLANTED_SUITE;
	if (deaf) {
		const { execFile } = childProcess;
		childProcess.execFile = (...given) => {
			const child = execFile(...given);
			setImmediate(() => child.stdin.emit('error', new Error('write EPIPE')));
			return child;
		};
	}
	Object.defineProperty(process, 'platform', { value: platform });
	const inventory = {
		features: [...new Set(checks.map(({ feature }) => feature))],
		checks: checks.map((check, at) => ({
			ordinal: at + 1,
			name: `check ${check.id}`,
			cmd: '$NODE_EXECUTABLE',
			repro: `run ${check.id}`,
			...check
		})),
		digest: 'd'.repeat(64)
	};
	require(`${LIB}js-feature-inventory.cjs`).loadInventory = () => inventory;
	require(`${LIB}host-toolchain.cjs`).requireCiEquivalentHost = (what) =>
		console.log(`host asked for ${what}`);
	const slots = require(`${LIB}job-slots.cjs`);
	const runPool = slots.runPool;
	slots.hostJobs = () => jobs;
	slots.runPool = (units, count) => {
		console.log(`pool of ${units.length} over ${count}: ${units.map(({ seconds }) => seconds)}`);
		if (breaks) return Promise.reject(new Error('the pool broke'));
		return runPool(lose ? units.slice(1) : units, count);
	};
	require(`${LIB}unit-durations.cjs`).expectedSeconds = (suite, id) => `${suite}/${id}`;
	require(`${LIB}read-guard.cjs`).createReadGuard = (folder) =>
		guarded
			? {
					environment: ({ id }) => ({
						...process.env,
						GUARDED: `${id} ${require('node:fs').existsSync(folder)}`
					}),
					refusalOf: ({ id }) => (refused.includes(id) ? `${id} opened another file` : null)
				}
			: null;
	let time = 0;
	performance.now = () => (time += clock.shift() ?? 5.00049);
}
