// tools/test/ci_readers/support/planted_stress.cjs

/**
 * ==============================================================================
 * MODULE: Planted Stress Host
 * DESCRIPTION:
 * Loaded before stress-tests.cjs in its own process: the suites it starts, the files of the
 * drivers and the conditions of the host are those PLANTED_STRESS gives, and each call is
 * written on a line of its own, « SEEN <what> <json> ».
 * ==============================================================================
 */

'use strict';

const childProcess = require('node:child_process');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const path = require('node:path');

const LIB = '../../lib/';
const plan = JSON.parse(process.env.PLANTED_STRESS);
const seen = (what, value) => console.log(`SEEN ${what} ${JSON.stringify(value)}`);
let round = 0;
if (plan.now) Date.now = () => plan.now.shift() ?? 0;

const Conditions = require(`${LIB}stress-conditions.cjs`);
Conditions.availableConditions = () => ({
	can: plan.can ?? ['cpu', 'disk'],
	cannot: plan.cannot ?? []
});
Conditions.openConditions = (names) => {
	round += 1;
	const own = round;
	seen('open', names);
	return {
		env: { ROUND: String(round) },
		wrap: plan.wrap ?? [],
		with: (variables) => ({ env: { ROUND: String(round), ...variables }, wrap: plan.wrap ?? [] }),
		close: () => {
			seen('close', own);
			return plan.ended?.[own - 1] ?? [];
		}
	};
};

// Frozen, so its place among the loaded modules is taken instead.
const FILES = require.resolve('../../../lib/drivers/driver-files.cjs');
require.cache[FILES] = Object.assign(Object.create(Object.getPrototypeOf(module)), {
	exports: {
		...require(FILES),
		trackedUnder: (folders) => {
			seen('tracked', folders);
			return plan.tracked ?? [];
		}
	},
	id: FILES,
	filename: FILES,
	loaded: true,
	children: []
});
require('../../run-ahk-wine-suite.cjs').allFiles = (root) => {
	seen('windows files', path.basename(root));
	return plan.windowsFiles ?? [];
};
require(`${LIB}job-slots.cjs`).hostJobs = () => 3;
const Inventory = require(`${LIB}js-feature-inventory.cjs`);
Inventory.loadInventory = () => ({
	features: ['a'],
	checks: ['one', 'two', 'mac'].map((id) => ({
		id,
		feature: 'a',
		args: [],
		...(id === 'mac' && { platforms: ['darwin'] })
	}))
});
require(`${LIB}lua-shards.cjs`).runLuaShards = async ({ onShard, driverRoot, ...options }) => {
	seen('lua', { ...options, driverRoot: path.basename(driverRoot) });
	const answer = plan.lua[round - 1];
	if (answer.skipped) return answer;
	for (const shard of answer) onShard(shard);
	return { shards: answer };
};

/** Whether a suite that left this ends with a red status. */
const isRed = ({ journal = [], unlisted = [], stale = [] }) =>
	unlisted.length + stale.length > 0 || journal.some(([, status]) => status !== 'PASS');

/** Starts nothing: writes what the suite of this round would leave, then ends. */
childProcess.spawn = (command, args, { env, stdio, cwd }) => {
	const at = args.findIndex((each) => /\.cjs$/.test(each));
	const given = args.slice(at + 1);
	const option = (name) =>
		given.find((each) => each.startsWith(`--${name}=`))?.slice(name.length + 3);
	if (env.RUNNER_TEMP || option('report'))
		seen('folder', path.basename(path.dirname(env.RUNNER_TEMP ?? option('report'))));
	seen('start', {
		command: path.basename(command),
		before: args.slice(0, at),
		script: path.basename(args[at]),
		given: given.map((each) => each.replace(/=.*[\\/]/, '=')),
		env,
		stdio,
		cwd: path.basename(cwd)
	});
	const answer = plan.suite[round - 1];
	const child = new EventEmitter();
	child.kill = (signal) => seen('kill', signal);
	if (option('files') && fs.existsSync(option('files')))
		seen('list', fs.readFileSync(option('files'), 'utf8'));
	if (option('report') && !answer.error) fs.writeFileSync(option('report'), JSON.stringify(answer));
	if (answer.journal) {
		const folder = path.join(env.RUNNER_TEMP, 'suite');
		fs.mkdirSync(folder);
		fs.writeFileSync(
			path.join(folder, 'timings.ndjson'),
			answer.journal
				.map(
					([check_id, status]) =>
						`${JSON.stringify({ type: 'start', check_id })}\n${JSON.stringify({ type: 'result', check_id, status })}\n`
				)
				.join('')
		);
	}
	if (answer.hold) {
		setInterval(() => {}, 1000);
		setTimeout(() => process.kill(process.pid, answer.hold), 50);
	} else
		setImmediate(() =>
			answer.error
				? child.emit('error', new Error(answer.error))
				: child.emit('close', 'ends' in answer ? answer.ends : isRed(answer) ? 1 : 0)
		);
	return child;
};
