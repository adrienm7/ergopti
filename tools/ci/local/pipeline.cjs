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
 * @param {string[]} [beside] What else runs, outside the workflows, named the same way.
 * @returns {Set<string>|null} Null keeps every job.
 */
function wantedJobs(read, entry, only, beside = []) {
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
	if (wanted.size === 0 && !beside.some((id) => only.test(id)))
		throw new Error(`No job of the workflows matches ${only}.`);
	return wanted;
}

/** What a job reads as `needs`, and a workflow as `jobs`. */
const resultsOf = (ended) =>
	Object.fromEntries(
		Object.entries(ended).map(([id, { state, outputs }]) => [
			id,
			{ result: RESULT[state] ?? '', outputs }
		])
	);

/** The status functions of a job, from how the jobs it waited for ended. */
function statusOf(waited) {
	const states = Object.values(waited).map(({ state }) => state);
	return {
		always: () => true,
		cancelled: () => false,
		failure: () => states.includes(STATE.red),
		success: () => states.every((state) => state === STATE.green),
		hashfiles: () => ''
	};
}

/** Why a job does not run here, with the state that gives it; null for a job to run. */
function reasonToLeave(job, waited, contexts, functions) {
	const needs = Object.keys(waited);
	const unknown = needs.filter((need) => UNKNOWN.has(waited[need].state));
	if (unknown.length > 0)
		return [STATE.notHere, `waits for ${unknown.join(', ')}, not whole on this host`];
	if (!holds(job.if, contexts, functions)) {
		const red = needs.filter((need) => waited[need].state === STATE.red);
		return [
			STATE.skipped,
			red.length > 0 ? `waits for ${red.join(', ')}, red` : 'this range does not need it'
		];
	}
	return mayWrite(job) ? [STATE.notHere, 'changes something on GitHub'] : null;
}

/** The title GitHub gives a row: its values follow a name that says none. */
function titleOfRow(job, id, matrix, isAlone, contexts, functions) {
	const title = textOf(interpolate(job.name ?? id, contexts, functions));
	if (isAlone || /\$\{\{/.test(job.name ?? '')) return title;
	return `${title} (${Object.values(matrix)
		.filter((value) => typeof value !== 'object')
		.join(', ')})`;
}

/** One workflow of the pipeline, called or not. */
class Walk {
	/**
	 * @param {object} run What walkPipeline() was given.
	 * @param {object} call
	 * @param {string} call.file The workflow, from the root.
	 * @param {Record<string, any>} call.given Its inputs.
	 * @param {string} call.prefix The path of the jobs that call it.
	 * @param {string[]} call.titles The names of the entry workflow and of those jobs.
	 * @param {Record<string, any>} call.secrets
	 */
	constructor(run, { file, given, prefix, titles, secrets }) {
		const workflow = parsed(run.read, file);
		const called = workflow.on?.workflow_call;
		const inputs = { ...given };
		for (const [name, { default: value }] of Object.entries(called?.inputs ?? {}))
			inputs[name] ??= value ?? null;
		const github = { ...run.github, workflow: titles[0] };
		Object.assign(this, { run, workflow, prefix, titles, secrets });
		this.outputs = called?.outputs ?? {};
		this.base = { github, inputs, secrets, vars: {} };
		this.ended = {};
	}

	async whole() {
		const order = Object.keys(this.workflow.jobs);
		// Every job first has a promise, so one written before what it needs finds it.
		const opened = {};
		for (const id of order) this.ended[id] = new Promise((...ends) => (opened[id] = ends));
		await Promise.all(
			order.map((id) => this.runJob(id).then(opened[id][0], (error) => opened[id][1](error)))
		);
		const results = await this.endOf(order);
		const jobs = resultsOf(results);
		const outputs = Object.entries(this.outputs).map(([name, { value }]) => [
			name,
			textOf(interpolate(value, { ...this.base, jobs }))
		]);
		return {
			...together(Object.values(results), false),
			outputs: Object.fromEntries(outputs)
		};
	}

	/** How jobs ended, once they have. */
	async endOf(ids) {
		return Object.fromEntries(await Promise.all(ids.map(async (id) => [id, await this.ended[id]])));
	}

	/** Reports a job that ends without a row run. */
	leave(id, title, [state, reason]) {
		const whole = [...this.titles.slice(1), title].join(' / ');
		this.run.report({ id: `${this.prefix}${id}`, title: whole, state, reason });
		return { state, outputs: {} };
	}

	async runJob(id) {
		const job = this.workflow.jobs[id];
		const waited = await this.endOf(needsOf(job));
		const { wanted } = this.run;
		if (wanted && !wanted.has(`${this.prefix}${id}`)) return { state: STATE.skipped, outputs: {} };
		const contexts = { ...this.base, needs: resultsOf(waited) };
		const functions = statusOf(waited);
		const left = reasonToLeave(job, waited, contexts, functions);
		if (left) return this.leave(id, textOf(job.name ?? id), left);
		return job.uses
			? this.runCalled(id, job, contexts, functions)
			: this.runRows(id, job, contexts, functions);
	}

	/** Walks the workflow a job calls. */
	runCalled(id, job, contexts, functions) {
		const read = (value) => interpolate(value ?? {}, contexts, functions);
		return new Walk(this.run, {
			file: job.uses.slice(2),
			given: read(job.with),
			prefix: `${this.prefix}${id}/`,
			titles: [...this.titles, textOf(job.name ?? id)],
			secrets: job.secrets === 'inherit' ? this.secrets : read(job.secrets)
		}).whole();
	}

	/** Runs the rows of the matrix of a job. */
	async runRows(id, job, contexts, functions) {
		const rows = rowsOf(interpolate(job.strategy ?? {}, contexts, functions).matrix);
		const isAlone = rows.length === 1;
		const results = await Promise.all(
			rows.map(async (matrix, index) => {
				const own = {
					...contexts,
					matrix,
					strategy: { 'job-index': index, 'job-total': rows.length }
				};
				const title = titleOfRow(job, id, matrix, isAlone, own, functions);
				const runner = textOf(interpolate(job['runs-on'], own, functions));
				const reason = reasonOfRunner(runner);
				if (reason) return this.leave(id, title, [STATE.notHere, reason]);
				return this.run.start({
					id: `${this.prefix}${id}${isAlone ? '' : `/${index + 1}`}`,
					title: [...this.titles.slice(1), title].join(' / '),
					job,
					runner,
					followers: longestWait(this.workflow.jobs, id),
					contexts: own,
					workflowEnv: this.workflow.env ?? {}
				});
			})
		);
		return together(results, job['continue-on-error'] === true);
	}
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
async function walkPipeline(run) {
	const titles = [parsed(run.read, run.entry).name];
	const call = { file: run.entry, given: run.inputs, prefix: '', titles, secrets: {} };
	await new Walk(run, call).whole();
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
