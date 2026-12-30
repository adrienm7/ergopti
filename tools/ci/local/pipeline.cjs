// tools/ci/local/pipeline.cjs

/**
 * ==============================================================================
 * MODULE: The CI's Graph, Walked Here
 * DESCRIPTION:
 * Walks ci.yml and every workflow it calls as GitHub does: which job runs, on
 * which matrix rows, once what it needs is done. The caller runs each row.
 *
 * FEATURES & RATIONALE:
 * 1. The workflows are the only list. A job, a row or a condition added there is
 *    seen here without a change; what cannot be read throws.
 * 2. A job of another system is "not here", with its reason, and so is every job
 *    that waits for it: its own verdict would say nothing.
 * 3. A job with a permission to write is never run: it would release, deploy or
 *    start a run from here.
 * ==============================================================================
 */

'use strict';

const YAML = require('yaml');
const { holds, interpolate, textOf } = require('./expressions.cjs');

/** How a job ended. "partial": green, but for steps this host could not run. */
const STATE = Object.freeze({
	green: 'green',
	red: 'red',
	partial: 'partial',
	notHere: 'not-here',
	skipped: 'skipped'
});
/** The result GitHub gives the jobs that wait. */
const RESULT = {
	[STATE.green]: 'success',
	[STATE.red]: 'failure',
	[STATE.skipped]: 'skipped'
};
const UNKNOWN = new Set([STATE.partial, STATE.notHere]);

const sameValues = (left, right) => JSON.stringify(left) === JSON.stringify(right);

/**
 * The rows of a matrix, in GitHub's order.
 * @param {Record<string, any>|undefined} matrix `strategy.matrix`, interpolated.
 * @returns {Record<string, any>[]} One empty row without a matrix.
 */
function rowsOf(matrix) {
	if (!matrix) return [{}];
	const { include = [], exclude = [], ...axes } = matrix;
	const names = Object.keys(axes);
	let rows = names.length > 0 ? [{}] : [];
	for (const name of names)
		rows = rows.flatMap((row) => axes[name].map((value) => ({ ...row, [name]: value })));
	rows = rows.filter(
		(row) =>
			!exclude.some((left) => Object.keys(left).every((name) => sameValues(row[name], left[name])))
	);
	const crossed = rows.map((row) => ({ row, own: { ...row } }));
	const added = [];
	for (const extra of include) {
		// An entry completes the rows whose own values it does not change, else it is a row.
		const fitting = crossed.filter(({ own }) =>
			Object.keys(extra).every((name) => !(name in own) || sameValues(own[name], extra[name]))
		);
		if (fitting.length === 0) added.push({ ...extra });
		for (const { row } of fitting) Object.assign(row, extra);
	}
	return [...rows, ...added];
}

/** Why a runner is not this host, or null for a hosted Ubuntu. */
function reasonOfRunner(label) {
	if (/^ubuntu-/.test(label)) return null;
	if (/^windows-/.test(label)) return `needs a real Windows (${label})`;
	if (/^macos-/.test(label)) return `needs a real Mac (${label})`;
	return `needs the runner ${label}`;
}

/** Whether a job may change something on GitHub: a release, a deployment, another run. */
const mayWrite = ({ permissions = {} }) =>
	permissions === 'write-all' || Object.values(permissions).includes('write');

/** The jobs a job waits for. */
const needsOf = (job) => [job.needs ?? []].flat();

const parsed = (read, file) => YAML.parse(read(file), { merge: true });

/** How many jobs follow a job one after the other, at most: the first to start is the longest. */
function longestWait(jobs, id) {
	const next = Object.keys(jobs).filter((other) => needsOf(jobs[other]).includes(id));
	return next.length === 0 ? 0 : 1 + Math.max(...next.map((other) => longestWait(jobs, other)));
}

/**
 * The jobs a run keeps when only some are asked for: those, and what they need.
 * @param {(file: string) => string} read The text of a file of the commit under test.
 * @param {string} entry The entry workflow.
 * @param {RegExp|null} only Matched against `caller/job`.
 * @returns {Set<string>|null} Null keeps every job.
 */
function wantedJobs(read, entry, only) {
	if (!only) return null;
	const wanted = new Set();
	const visit = (file, prefix, isAsked) => {
		const { jobs } = parsed(read, file);
		const inner = (id) => {
			const { uses } = jobs[id];
			return uses ? visit(uses.slice(2), `${prefix}${id}/`, isAsked) : false;
		};
		const asked = Object.keys(jobs).filter((id) => {
			const isOwn = isAsked || only.test(`${prefix}${id}`);
			if (!isOwn) return inner(id);
			if (jobs[id].uses) visit(jobs[id].uses.slice(2), `${prefix}${id}/`, true);
			return true;
		});
		const keep = (id) => {
			if (wanted.has(`${prefix}${id}`)) return;
			wanted.add(`${prefix}${id}`);
			for (const need of needsOf(jobs[id])) {
				keep(need);
				if (jobs[need].uses) visit(jobs[need].uses.slice(2), `${prefix}${need}/`, true);
			}
		};
		for (const id of asked) keep(id);
		return asked.length > 0;
	};
	visit(entry, '', false);
	if (wanted.size === 0) throw new Error(`No job of the workflows matches ${only}.`);
	return wanted;
}

/**
 * Walks a pipeline.
 * @param {object} run
 * @param {(file: string) => string} run.read The text of a file of the commit under test.
 * @param {string} run.entry The entry workflow, from the root.
 * @param {object} run.github The github context.
 * @param {Record<string, any>} run.inputs The inputs of the event.
 * @param {Set<string>|null} run.wanted The jobs to keep.
 * @param {(task: object) => Promise<{state: string, outputs: object, reason?: string}>} run.start Runs one row.
 * @param {(entry: object) => void} run.report Told of every job that ends without a row run.
 * @returns {Promise<void>}
 */
async function walkPipeline({ read, entry, github, inputs, wanted, start, report }) {
	const walk = async (file, given, prefix, titles, secrets) => {
		const workflow = parsed(read, file);
		const called = workflow.on?.workflow_call;
		const typed = { ...given };
		for (const [name, { default: value }] of Object.entries(called?.inputs ?? {}))
			typed[name] ??= value ?? null;
		const base = { github: { ...github, workflow: titles[0] }, inputs: typed, secrets, vars: {} };
		const ended = {};
		const order = Object.keys(workflow.jobs);
		const runOne = async (id) => {
			const job = workflow.jobs[id];
			const at = `${prefix}${id}`;
			const needs = needsOf(job);
			const waited = Object.fromEntries(
				await Promise.all(needs.map(async (need) => [need, await ended[need]]))
			);
			const done = (state, reason, title = textOf(job.name ?? id)) => {
				report({ id: at, title: [...titles.slice(1), title].join(' / '), state, reason });
				return { state, outputs: {} };
			};
			if (wanted && !wanted.has(at)) return { state: STATE.skipped, outputs: {} };
			const contexts = {
				...base,
				needs: Object.fromEntries(
					Object.entries(waited).map(([need, { state, outputs }]) => [
						need,
						{ result: RESULT[state] ?? '', outputs }
					])
				)
			};
			const functions = {
				always: () => true,
				cancelled: () => false,
				failure: () => Object.values(waited).some(({ state }) => state === STATE.red),
				success: () => Object.values(waited).every(({ state }) => state === STATE.green),
				hashfiles: () => ''
			};
			const unknown = needs.filter((need) => UNKNOWN.has(waited[need].state));
			if (unknown.length > 0)
				return done(STATE.notHere, `waits for ${unknown.join(', ')}, not whole on this host`);
			if (!holds(job.if, contexts, functions)) {
				const red = needs.filter((need) => waited[need].state === STATE.red);
				return done(
					STATE.skipped,
					red.length > 0 ? `waits for ${red.join(', ')}, red` : 'this range does not need it'
				);
			}
			if (mayWrite(job)) return done(STATE.notHere, 'changes something on GitHub');
			if (job.uses) {
				const inner = await walk(
					job.uses.slice(2),
					interpolate(job.with ?? {}, contexts, functions),
					`${at}/`,
					[...titles, textOf(job.name ?? id)],
					job.secrets === 'inherit' ? secrets : interpolate(job.secrets ?? {}, contexts, functions)
				);
				return inner;
			}
			const strategy = interpolate(job.strategy ?? {}, contexts, functions);
			const rows = rowsOf(strategy.matrix);
			const results = await Promise.all(
				rows.map(async (matrix, index) => {
					const own = {
						...contexts,
						matrix,
						strategy: { 'job-index': index, 'job-total': rows.length }
					};
					const values = Object.values(matrix).filter((value) => typeof value !== 'object');
					const isNamed = /\$\{\{/.test(job.name ?? '');
					const title = `${textOf(interpolate(job.name ?? id, own, functions))}${
						rows.length > 1 && !isNamed ? ` (${values.join(', ')})` : ''
					}`;
					const runner = textOf(interpolate(job['runs-on'], own, functions));
					const reason = reasonOfRunner(runner);
					if (reason) return done(STATE.notHere, reason, title);
					return start({
						id: rows.length > 1 ? `${at}/${index + 1}` : at,
						title: [...titles.slice(1), title].join(' / '),
						job,
						runner,
						followers: longestWait(workflow.jobs, id),
						contexts: own,
						workflowEnv: workflow.env ?? {}
					});
				})
			);
			return together(results, job['continue-on-error'] === true);
		};
		// Every job first has a promise, so one written before what it needs finds it.
		const opened = {};
		for (const id of order) ended[id] = new Promise((...ends) => (opened[id] = ends));
		await Promise.all(
			order.map((id) => runOne(id).then(opened[id][0], (error) => opened[id][1](error)))
		);
		const results = Object.fromEntries(
			await Promise.all(order.map(async (id) => [id, await ended[id]]))
		);
		const whole = together(Object.values(results), false);
		const jobs = Object.fromEntries(
			Object.entries(results).map(([id, { state, outputs }]) => [
				id,
				{ result: RESULT[state] ?? '', outputs }
			])
		);
		whole.outputs = Object.fromEntries(
			Object.entries(called?.outputs ?? {}).map(([name, { value }]) => [
				name,
				textOf(interpolate(value, { ...base, jobs }))
			])
		);
		return whole;
	};
	const { name } = parsed(read, entry);
	await walk(entry, inputs, '', [name], {});
}

/** The one state of several jobs or rows, and their outputs together. */
function together(results, isExcused) {
	const states = new Set(results.map(({ state }) => state));
	const outputs = Object.assign({}, ...results.map((result) => result.outputs));
	const state =
		[STATE.red, STATE.partial, STATE.notHere, STATE.green].find((one) => states.has(one)) ??
		STATE.skipped;
	return { state: state === STATE.red && isExcused ? STATE.green : state, outputs };
}

module.exports = { STATE, rowsOf, walkPipeline, wantedJobs };
