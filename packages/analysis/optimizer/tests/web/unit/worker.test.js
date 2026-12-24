// packages/analysis/optimizer/tests/web/unit/worker.test.js

/**
 * ==============================================================================
 * MODULE: Optimizer Worker Tests
 * DESCRIPTION:
 * Loads the worker's script with the thread's globals held by the test: what it
 * imports from the shared page folder, which of the runner's two jobs each
 * message starts, what goes back to the page, and that it runs one job only.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { createRequire } = require('node:module');

const ROOT = path.resolve(__dirname, '../../../../../..');
const repoPaths = createRequire(path.join(ROOT, 'package.json'))('#paths');
const SHARED_UI = repoPaths.abs('lab.ui');
const PAGE_DIR = path.join(SHARED_UI, 'layout_optimizer');
const FILE = path.join(__dirname, '../../../src/web/optimizer_worker.js');
const script = new vm.Script(fs.readFileSync(FILE, 'utf8'), { filename: FILE });

/** A worker's thread: its imports, what it posts, and the jobs its runner was given. */
function open() {
	const thread = { imports: [], posted: [], jobs: [] };
	const job = (kind) => (request, post) => {
		const given = { kind, request, post, stops: 0 };
		thread.jobs.push(given);
		return { stop: () => (given.stops += 1) };
	};
	const self = { postMessage: (message) => thread.posted.push(message) };
	const context = vm.createContext({
		// Stryker's instrumented sources read the active mutant here.
		process: { env: process.env },
		self,
		importScripts: (...urls) => thread.imports.push(...urls),
		LAYOUT_OPTIMIZER_RUNNER: { start: job('search'), scoreLibrary: job('library') }
	});
	script.runInContext(context);
	thread.send = (data) => self.onmessage({ data });
	return thread;
}

test('the worker loads the engine, the optimizer and the runner from the page folder', () => {
	const files = open().imports.map((url) => path.resolve(PAGE_DIR, url));

	assert.deepEqual(
		files.map((file) => path.relative(SHARED_UI, file).split(path.sep).join('/')),
		[
			'layout_analysis/_generated/analysis_data.js',
			'layout_analysis/analysis_engine.js',
			'layout_optimizer/optimizer_core.js',
			'layout_optimizer/optimizer_runner.js'
		]
	);
	for (const file of files) assert.ok(fs.existsSync(file), file);
});

for (const [type, kind] of [
	['start', 'search'],
	['library', 'library']
]) {
	test(`a ${type} message runs the runner's ${kind} and posts its messages back`, () => {
		const thread = open();
		const request = { seed: 3 };

		thread.send({ type, request });

		assert.deepEqual(
			thread.jobs.map((job) => [job.kind, job.request]),
			[[kind, request]]
		);
		const message = { type: 'done' };
		thread.jobs[0].post(message);
		assert.deepEqual(thread.posted, [message]);
		assert.equal(thread.posted[0], message);
	});

	test(`a stop message stops the ${kind} under way`, () => {
		const thread = open();
		thread.send({ type, request: {} });

		thread.send({ type: 'stop' });

		assert.equal(thread.jobs[0].stops, 1);
	});

	for (const second of ['start', 'library'])
		test(`a worker running a ${kind} refuses a ${second} message`, () => {
			const thread = open();
			thread.send({ type, request: {} });

			assert.throws(() => thread.send({ type: second, request: {} }), {
				message: 'layout_optimizer: this worker already runs a search'
			});
			assert.equal(thread.jobs.length, 1);
		});
}

test('a stop before any job, an empty message and an unknown one do nothing', () => {
	const thread = open();

	thread.send({ type: 'stop' });
	thread.send(null);
	thread.send({ type: 'pause' });

	assert.deepEqual([thread.jobs, thread.posted], [[], []]);
});

test('a message of another type does not stop the job under way', () => {
	const thread = open();
	thread.send({ type: 'start', request: {} });

	thread.send({ type: 'pause' });

	assert.equal(thread.jobs[0].stops, 0);
});
