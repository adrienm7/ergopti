// tools/test/mutation/tools/mutation-site/run-tests.test.js

/**
 * ==============================================================================
 * MODULE: The Tests Of The Site A Mutant Meets
 * DESCRIPTION:
 * The runner notes which files each test uses, then gives a mutant the tests that
 * used its file. It must fail on a red test, and never call a mutant killed because
 * the machine, or the runner itself, failed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import { inTree, MODULES_REL } from '../mutation-lanes/lib/harness-tree.js';

const RUNNER = 'svelte-site/run-tests.mjs';
const INFRASTRUCTURE = new URL(
	'../../../../mutation/modules/svelte-site/infrastructure.mjs',
	import.meta.url
);
const TESTS = 'tools.test/svelte-site';
const FILES = {
	'package.json': '{"imports":{"#paths":"./paths.cjs"}}',
	'paths.cjs': "exports.rel = (...parts) => parts.join('/');\n",
	[`${MODULES_REL}/svelte-site/infrastructure.mjs`]: fs.readFileSync(INFRASTRUCTURE, 'utf8'),
	[`${MODULES_REL}/svelte-site/paths.mjs`]: `import path from 'node:path';
export const HARNESS = import.meta.dirname;
export const ROOT = process.cwd();
export const SITE = path.join(ROOT, 'site');
`,
	[`${TESTS}/server/b.test.mjs`]: '',
	[`${TESTS}/components/c.test.cjs`]: '',
	[`${TESTS}/static/a.test.mjs`]: '',
	[`${TESTS}/static/helper.mjs`]: '',
	[`${TESTS}/video/other.test.mjs`]: '',
	[`${TESTS}/top.test.mjs`]: '',
	'site/plain.js': 'export const a = 1;'
};
const MUTATED = {
	'site/one.js': 'stryMutAct_9fa48("1") ? "" : (stryCov_9fa48("1"), "a"); stryMutAct_9fa48("2")',
	'site/deep/Two.svelte': '{stryMutAct_9fa48("30")}',
	'site/three.css': 'stryMutAct_9fa48("4")'
};
const NAMES = ['c.test.cjs', 'b.test.mjs', 'a.test.mjs'];
const all = (end = {}) => Object.fromEntries(NAMES.map((name) => [name, [end]]));
const names = ({ asked }) => asked.map(({ name }) => name);
const mutant = (id) => ({ __STRYKER_ACTIVE_MUTANT__: id });
const PLAN = '.stryker-tmp/svelte-site/plan.json';

test('without a mutant every test runs, in order, and all have to pass', () =>
	inTree(RUNNER, FILES, ({ base, planned }) => {
		const { status, stdout, stderr, ...run } = planned(all());
		assert.deepEqual([status, stdout, stderr], [0, '[OK] 3 site mutation test file(s).\n', '']);
		assert.deepEqual(names(run), NAMES);
		assert.deepEqual(run.asked[1].args, [path.join(base, TESTS, 'server/b.test.mjs')]);
		assert.deepEqual(run.asked[1].options, { cwd: base, stdio: 'inherit', killSignal: 'SIGKILL' });
		assert.ok(!fs.existsSync(path.join(base, '.stryker-tmp')), 'nothing to plan');
		assert.ok(run.asked.every(({ told }) => told === undefined));
		const red = planned({ ...all(), 'b.test.mjs': [{ status: 3 }] });
		assert.equal(red.status, 1);
		assert.equal(red.stderr, `[FAIL] ${path.join(TESTS, 'server/b.test.mjs')} ended with 3.\n`);
		assert.deepEqual(names(red), NAMES.slice(0, 2));
	}));

test('a part of a name chooses the tests, and choosing none is said', () =>
	inTree(RUNNER, FILES, ({ planned }) => {
		assert.deepEqual(names(planned(all(), {}, ['a.test', 'components/'])), [
			'c.test.cjs',
			'a.test.mjs'
		]);
		const none = planned(all(), {}, ['nothing']);
		assert.deepEqual([none.status, none.asked], [1, []]);
		assert.equal(none.stderr, '[FAIL] No site mutation test matches.\n');
		assert.equal(planned(all(), mutant('1'), ['nothing']).status, 0, 'no test killed it');
	}));

/** What each test uses in the dry run, and how long it takes. */
const TRACED = {
	'c.test.cjs': [{ ms: 300, reached: '["site/one.js","site/one.js","site/deep/Two.svelte"]' }],
	'b.test.mjs': [{ ms: 100.5, reached: '["site/one.js"]' }],
	'a.test.mjs': [{ ms: 200, reached: '[]' }]
};

test('over instrumented sources, the run notes what each test uses', () =>
	inTree(RUNNER, { ...FILES, ...MUTATED }, ({ base, planned }) => {
		const stale = path.join(base, '.stryker-tmp/svelte-site/a.test.mjs/stale.json');
		fs.mkdirSync(path.dirname(stale), { recursive: true });
		fs.writeFileSync(stale, '["site/one.js"]');
		const run = planned(TRACED, { NODE_OPTIONS: '--no-warnings' });
		assert.equal(run.status, 0, run.stderr);
		const trace = pathToFileURL(path.join(base, MODULES_REL, 'svelte-site/trace.mjs')).href;
		for (const { node, told, name } of run.asked) {
			assert.equal(node, `--no-warnings --import=${trace}`);
			assert.equal(told, path.join(base, '.stryker-tmp/svelte-site', name, 'one.json'));
		}
		assert.equal(planned(TRACED, { NODE_OPTIONS: '' }).asked[0].node, `--import=${trace}`);
		assert.deepEqual(JSON.parse(fs.readFileSync(path.join(base, PLAN), 'utf8')), {
			mutants: { 1: 'site/one.js', 2: 'site/one.js', 30: 'site/deep/Two.svelte' },
			tests: [
				{
					file: `${TESTS}/components/c.test.cjs`,
					ms: 300,
					used: ['site/one.js', 'site/deep/Two.svelte']
				},
				{ file: `${TESTS}/server/b.test.mjs`, ms: 100.5, used: ['site/one.js'] },
				{ file: `${TESTS}/static/a.test.mjs`, ms: 200, used: [] }
			]
		});
	}));

/** Gives some work the runner once its plan is made. */
const withPlan = (work) =>
	inTree(RUNNER, { ...FILES, ...MUTATED }, (tree) => {
		assert.equal(tree.planned(TRACED).status, 0);
		return work(tree);
	});

test('a mutant meets the tests that used its file, the quickest first, for a time', () =>
	withPlan(({ base, planned }) => {
		const met = (id) => names(planned(all(), mutant(id)));
		assert.deepEqual(met('2'), ['b.test.mjs', 'a.test.mjs', 'c.test.cjs']);
		assert.deepEqual(met('30'), ['a.test.mjs', 'c.test.cjs'], 'one that noted nothing always runs');
		assert.deepEqual(
			met('99'),
			['b.test.mjs', 'a.test.mjs', 'c.test.cjs'],
			'nobody knows its file'
		);
		const alive = planned(all(), mutant('2'));
		assert.deepEqual([alive.status, alive.stdout, alive.stderr], [0, '', '']);
		assert.deepEqual(
			alive.asked.map(({ options, node }) => [
				options.timeout,
				node?.includes('trace.mjs') || undefined
			]),
			[
				[15503, undefined],
				[16000, undefined],
				[16500, undefined]
			]
		);
		const killed = planned({ ...all(), 'a.test.mjs': [{ status: 1 }] }, mutant('2'));
		assert.deepEqual([killed.status, names(killed)], [1, ['b.test.mjs', 'a.test.mjs']]);
		const late = { status: null, error: { code: 'ETIMEDOUT' } };
		assert.equal(planned({ ...all(), 'b.test.mjs': [late] }, mutant('2')).status, 1);
		// A test written since the plan has no time and no file yet.
		fs.writeFileSync(path.join(base, TESTS, 'static', 'new.test.mjs'), '');
		const newer = planned({ ...all(), 'new.test.mjs': [{}] }, mutant('30'));
		assert.deepEqual(names(newer), ['new.test.mjs', 'a.test.mjs', 'c.test.cjs']);
		assert.equal(newer.asked[0].options.timeout, undefined);
	}));

test('one mutant is enough to plan, and a new test comes before the quickest', () => {
	const quick = { ...TRACED, 'a.test.mjs': [{ ms: 0.5, reached: '[]' }] };
	return inTree(
		RUNNER,
		{ ...FILES, 'site/one.js': 'stryMutAct_9fa48("1")' },
		({ base, planned }) => {
			assert.equal(planned(quick).status, 0);
			assert.ok(fs.existsSync(path.join(base, PLAN)));
			fs.writeFileSync(path.join(base, TESTS, 'static', 'new.test.mjs'), '');
			const met = planned({ ...all(), 'new.test.mjs': [{}] }, mutant('1'));
			assert.deepEqual(names(met), ['new.test.mjs', 'a.test.mjs', 'b.test.mjs', 'c.test.cjs']);
		}
	);
});

test('without a plan a mutant meets every test', () =>
	inTree(RUNNER, FILES, ({ planned }) => {
		const { status, asked } = planned(all(), mutant('1'));
		assert.deepEqual([status, asked.map(({ name }) => name)], [0, NAMES]);
	}));

test('a test that cannot run is tried again, and kills nothing', () =>
	withPlan(({ base, planned }) => {
		const blocked = { status: 86 };
		const run = planned({ ...all(), 'a.test.mjs': [blocked] }, mutant('30'));
		assert.equal(run.status, 0);
		assert.deepEqual(names(run), ['a.test.mjs', 'a.test.mjs', 'a.test.mjs', 'c.test.cjs']);
		const file = path.join(base, TESTS, 'static', 'a.test.mjs');
		assert.equal(run.stderr, `[BLOCKED] ${file} could not run: mutant 30 is not judged.\n`);
		const second = planned({ ...all(), 'a.test.mjs': [blocked, {}] }, mutant('30'));
		assert.deepEqual([second.status, second.stderr, second.asked.length], [0, '', 3]);
		const dry = planned({ ...TRACED, 'c.test.cjs': [{ ...blocked, reached: '[]' }] });
		assert.equal(dry.status, 1, 'without a mutant it is a failure');
	}));

test('a fault of the runner leaves the mutant alive, and stops a run without one', () =>
	withPlan(({ planned }) => {
		const broken = { status: null, error: { code: 'EACCES' } };
		const { status, stderr } = planned({ ...all(), 'a.test.mjs': [broken] }, mutant('30'));
		assert.equal(status, 0);
		assert.match(stderr, /^\[BLOCKED\] the runner failed, mutant 30 is not judged\. .*EACCES/);
		const dry = planned({ ...TRACED, 'c.test.cjs': [{ ...broken, reached: '[]' }] });
		assert.notEqual(dry.status, 0);
	}));
