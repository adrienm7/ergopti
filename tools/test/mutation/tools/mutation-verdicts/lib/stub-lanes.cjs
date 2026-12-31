// tools/test/mutation/tools/mutation-verdicts/lib/stub-lanes.cjs

/**
 * ==============================================================================
 * MODULE: Lanes That Answer From a Scenario
 * DESCRIPTION:
 * Stands for lanes.cjs beside a copy of the command: no test is run, each mutant
 * gets the verdict scenario.json gives it, and every call is written down.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { applyMutant, listMutants } = require('./mutants.cjs');

const scenario = () => JSON.parse(fs.readFileSync('scenario.json', 'utf8'));
const note = (entry) => fs.appendFileSync('calls.log', `${JSON.stringify(entry)}\n`);
const keyOf = ({ original, replacement }) => `${original} -> ${replacement}`;

/** The verdict a scenario gives a mutant: killed unless it says otherwise. */
function verdictOf(lane, mutant, tests) {
	const { verdicts = {} } = scenario();
	// « key#2 » answers for one of several mutants that look alike.
	const own =
		verdicts[`${keyOf(mutant)}#${mutant.occurrence}`] ||
		verdicts[`${lane} ${keyOf(mutant)}`] ||
		verdicts[keyOf(mutant)];
	return { state: 'killed', tests, ...own };
}

/**
 * Replaces the clock of the command, which only a judged mutant moves on. Set up
 * as the lanes are loaded, before the command reads the time for its budget.
 */
function clockOf(plan) {
	if (!plan.tickMs) return () => {};
	let now = 0;
	Date.now = () => now;
	return () => {
		now += plan.tickMs;
	};
}

const tick = clockOf(scenario());

async function openLane(options) {
	const plan = scenario();
	const name = options.driver;
	const predicate = ['t.py', 'u.py'].filter((file) => options.tests(file));
	note({
		call: 'open',
		name,
		quick: options.quick ?? null,
		budget: options.budget,
		mutated: options.mutated,
		covered: options.covered,
		ceiling: options.ceiling ?? null,
		coverage: Boolean(options.coverage),
		tests: predicate,
		roots: options.roots,
		files: options.files.includes('a.lua')
	});
	const judged = (worker, mutant, tests) => {
		const root = options.roots[worker];
		const seen = root
			? mutant.paths.map((file) => fs.readFileSync(path.join(root, file), 'utf8'))
			: [];
		const wanted = applyMutant(mutant.source, mutant);
		const watched = root
			? (plan.watch || []).map((file) => fs.readFileSync(path.join(root, file), 'utf8'))
			: [];
		note({ call: 'judge', name, worker, key: keyOf(mutant), tests, seen, wanted, watched });
	};
	const wait = () => new Promise((resolve) => setTimeout(resolve, plan.delayMs || 0));
	const lane = {
		namesKillers: name === 'windows',
		confirmations: plan.confirms,
		inRuns: plan.shares,
		select: (_paths, mutant) =>
			plan.uncovered?.includes(keyOf(mutant)) ? [] : plan.tests || ['t.py'],
		hashOf: (file) => plan.hashes?.[file] || '1',
		loads: (texts) => {
			note({ call: 'loads', count: texts.length, first: texts[0] });
			return texts.map((text) => !plan.invalid?.some((part) => text.includes(part)));
		},
		judge: async (worker, tests, expected, mutant) => {
			judged(worker, mutant, tests);
			if (expected !== undefined) note({ call: 'expected', expected });
			if (plan.signal) process.kill(process.pid, plan.signal);
			await wait();
			tick();
			if (plan.throws) throw new Error('the lane broke');
			return verdictOf(name, mutant, tests);
		},
		annotate: (mutants) => {
			note({ call: 'annotate', count: mutants.length });
			for (const mutant of mutants)
				if (plan.unrun?.[keyOf(mutant)]) mutant.unrun = plan.unrun[keyOf(mutant)];
		},
		noteKiller: plan.notes && ((file) => note({ call: 'noteKiller', file })),
		dispose: () => note({ call: 'dispose', name })
	};
	if (plan.proofs)
		lane.proveKill = async (worker, mutant, killer) => {
			note({ call: 'prove', worker, key: keyOf(mutant), killer });
			tick();
			return plan.proofs.includes(keyOf(mutant));
		};
	if (plan.baseline) lane.baseline = async (worker, tests) => ({ worker, tests });
	if (plan.judgeMutant)
		lane.judgeMutant = async (worker, mutant, tests) => {
			note({ call: 'judgeMutant', worker, key: keyOf(mutant), tests });
			return verdictOf(name, mutant, tests);
		};
	if (plan.settle)
		lane.settle = async (todo, record, deadline) => {
			note({ call: 'settle', count: todo.length, deadline: deadline !== null });
			for (const job of todo) {
				const found = plan.settle[keyOf(job.mutant)];
				tick();
				if (found) record(job, found.state, found.left, found.killer);
			}
		};
	return lane;
}

const LISTERS = { '.lua': (source) => listMutants(source, 'lua') };

module.exports = { LISTERS, openLane };
