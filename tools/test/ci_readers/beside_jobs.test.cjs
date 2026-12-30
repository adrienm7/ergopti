// tools/test/ci_readers/beside_jobs.test.cjs

/**
 * ==============================================================================
 * MODULE: Jobs Beside The Lanes Tests
 * DESCRIPTION:
 * lib/ci-beside-jobs.cjs says what ci.yml runs beside its lanes. Held here to the workflow
 * itself, and to the live checks of the real Windows driver a release waits for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const YAML = require('yaml');
const Beside = require('../lib/ci-beside-jobs.cjs');

const ROOT = path.resolve(__dirname, '..', '..', '..');
const workflow = (name) =>
	YAML.parse(fs.readFileSync(path.join(ROOT, '.github/workflows', name), 'utf8')).jobs;
const entry = workflow('ci.yml');
const PROBLEM = ['a release must wait for the live checks of the real Windows driver'];
const LIVE = 'node tools/maintainer/windows-live-checks.cjs --all --strict';

test('each job is the one ci.yml runs: its name, what it needs and when', () => {
	assert.deepEqual(Object.keys(Beside.BESIDE).sort(), [
		'android',
		'complete',
		'dev-site',
		'follow',
		'ios',
		'lua-coverage',
		'unstable'
	]);
	for (const [id, job] of Object.entries(Beside.BESIDE)) {
		assert.equal(job.name, entry[id].name, id);
		assert.deepEqual(job.needs, [entry[id].needs].flat(), id);
		assert.equal(job.when, entry[id].if, id);
		assert.equal(Beside.CONDITIONS[id], entry[id].if, id);
		assert.ok(Beside.isBeside(id));
	}
	assert.deepEqual(Object.keys(Beside.CONDITIONS), Object.keys(Beside.BESIDE));
});

test('Release waits for the jobs that say so, and for no other of them', () => {
	const awaited = Object.keys(Beside.BESIDE).filter((id) => Beside.BESIDE[id].awaited);
	const needed = [entry.publication.needs].flat().filter(Beside.isBeside);
	assert.deepEqual(awaited, needed);
	assert.deepEqual(awaited, ['complete']);
});

test('a job of a lane is not beside them, nor a name every object carries', () => {
	for (const id of ['windows', 'validate', 'toString', ''])
		assert.equal(Beside.isBeside(id), false);
});

test('the workflows they call are those ci.yml calls for them', () => {
	const called = Object.keys(Beside.BESIDE)
		.map((id) => entry[id].uses)
		.filter(Boolean)
		.map((uses) => uses.replace(/^\.\//, ''));
	assert.deepEqual([...Beside.WORKFLOWS].sort(), called.sort());
});

test('the live checks are strict, on Windows, once and always', () => {
	const live = (changes = {}, step = {}) => ({
		'windows-live': { 'runs-on': 'windows-latest', steps: [{ run: LIVE, ...step }], ...changes }
	});
	assert.deepEqual(Beside.liveCheckProblems(workflow('ci-complete.yml')), []);
	assert.deepEqual(Beside.liveCheckProblems(live()), []);
	assert.deepEqual(
		Beside.liveCheckProblems(live({ steps: [{ uses: 'x' }, { run: LIVE }, { run: 'other' }] })),
		[]
	);
	for (const jobs of [
		{},
		live({ 'runs-on': 'ubuntu-latest' }),
		live({ 'runs-on': 'my-windows-box' }),
		live({ 'runs-on': undefined }),
		live({ steps: [] }),
		live({ steps: undefined }),
		live({ steps: [{ run: LIVE }, { run: LIVE }] }),
		live({ if: 'always()' }),
		live({ 'continue-on-error': true }),
		live({}, { if: 'always()' }),
		live({}, { 'continue-on-error': false }),
		live({}, { run: LIVE.replace(' --strict', '') }),
		live({}, { run: `${LIVE} || true` }),
		live({}, { run: `echo ${LIVE}` }),
		live({}, { run: LIVE.replace('.cjs --all', '.cjs.old --all') })
	])
		assert.deepEqual(Beside.liveCheckProblems(jobs), PROBLEM, JSON.stringify(jobs));
});
