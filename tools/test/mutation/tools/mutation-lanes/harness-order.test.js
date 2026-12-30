// tools/test/mutation/tools/mutation-lanes/harness-order.test.js

/**
 * ==============================================================================
 * MODULE: Which Tests A Harness Gives A Mutant
 * DESCRIPTION:
 * The dry run notes the tests that reach each mutant; a mutant then meets those
 * alone, the likeliest to notice it first, each for a bounded time. A process the
 * machine ended is no verdict.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { inTree, MODULES_REL, PATHS, REPO_PATHS } from './lib/harness-tree.js';

const RED = { status: 1, stdout: 'told', stderr: 'why' };
const mutant = (id) => ({ __STRYKER_ACTIVE_MUTANT__: id });
const names = ({ asked }) => asked.map(({ name }) => name);

const UNIT = 'analyzer/tests/common/unit';
const COVERAGE = 'analyzer-scores-coverage';
const SCORES = {
	'package.json': '{"imports":{"#paths":"./paths.cjs"}}',
	'paths.cjs':
		"const path = require('node:path');\nexports.REPO_ROOT = __dirname;\n" +
		'exports.abs = (...parts) => path.join(__dirname, ...parts);\n',
	[`${UNIT}/slow.test.cjs`]: '',
	[`${UNIT}/deep/quick.test.cjs`]: '',
	[`${UNIT}/middle.test.cjs`]: '',
	[`${UNIT}/helper.cjs`]: ''
};
/** What each test of the scores reaches in the dry run, and how long it takes. */
const REACHED = {
	'slow.test.cjs': [{ ms: 300, reached: '["5","6"]' }],
	'quick.test.cjs': [{ ms: 100, reached: '["5"]' }],
	'middle.test.cjs': [{ ms: 200, reached: '["5"]' }]
};
const GREEN = Object.fromEntries(Object.keys(REACHED).map((name) => [name, [{}]]));

test('the scores harness notes every test that reaches a mutant, the quickest first', () =>
	inTree('analyzer-scores.harness.cjs', SCORES, ({ base, copy, planned }) => {
		const recorded = planned(REACHED);
		assert.equal(recorded.status, 0, recorded.stderr);
		assert.deepEqual(names(recorded).sort(), Object.keys(REACHED).sort());
		for (const { args, options } of recorded.asked) {
			assert.deepEqual(args.slice(0, 2), ['--require', copy]);
			assert.deepEqual(options, { cwd: base, killSignal: 'SIGKILL' });
		}
		const at = path.join(base, COVERAGE);
		assert.deepEqual(fs.readdirSync(at).sort(), ['5.json', '6.json', 'kills.log']);
		const reaching = (id) => JSON.parse(fs.readFileSync(path.join(at, `${id}.json`), 'utf8'));
		assert.deepEqual(reaching('5'), [
			{ name: path.join('deep', 'quick.test.cjs'), ms: 100 },
			{ name: 'middle.test.cjs', ms: 200 },
			{ name: 'slow.test.cjs', ms: 300 }
		]);
		assert.deepEqual(reaching('6'), [{ name: 'slow.test.cjs', ms: 300 }]);
	}));

test('it gives a mutant the test that killed the nearest one first, for a bounded time', () =>
	inTree('analyzer-scores.harness.cjs', SCORES, ({ base, planned }) => {
		planned(REACHED);
		const kills = (...lines) =>
			fs.writeFileSync(
				path.join(base, COVERAGE, 'kills.log'),
				lines.map((line) => `${line}\n`).join('')
			);
		const alive = planned(GREEN, mutant('5'));
		assert.equal(alive.status, 0);
		assert.deepEqual(names(alive), ['quick.test.cjs', 'middle.test.cjs', 'slow.test.cjs']);
		assert.deepEqual(
			alive.asked.map(({ args, options }) => [args.length, options.timeout]),
			[
				[1, 5600],
				[1, 6200],
				[1, 6800]
			]
		);
		kills('90\tmiddle.test.cjs', '8\tslow.test.cjs', '2\tmiddle.test.cjs', '9\tmiddle.test.cjs');
		assert.deepEqual(names(planned(GREEN, mutant('5'))), [
			'slow.test.cjs',
			path.basename('deep/quick.test.cjs'),
			'middle.test.cjs'
		]);
		kills('1\tslow.test.cjs', '7\tmiddle.test.cjs');
		const killed = planned({ ...GREEN, 'middle.test.cjs': [RED] }, mutant('5'));
		assert.equal(killed.status, 1);
		assert.deepEqual(names(killed), ['middle.test.cjs'], 'the first failure is enough');
		assert.equal(killed.stderr, 'middle.test.cjs\nwhytold\n');
	}));

test('it says when a test was stopped for its time', () =>
	inTree('analyzer-scores.harness.cjs', SCORES, ({ planned }) => {
		planned(REACHED);
		const late = { ms: 6800, status: null, signal: 'SIGKILL', stderr: 'half' };
		const { status, stderr } = planned({ 'slow.test.cjs': [late] }, mutant('6'));
		assert.equal(status, 1);
		assert.equal(stderr, 'slow.test.cjs\nTIMED OUT after 6800 ms\nhalf\n');
	}));

// Ids and names joined, as the resolver of the tree does.
const EMULATOR = `${['packages', 'features', 'emulator'].join('/')}/tests/web/unit`;
const OPTIMIZER = {
	[REPO_PATHS]: PATHS,
	[`${MODULES_REL}/optimizer.preload.cjs`]: '',
	'optimizer/tests/web/unit/a.test.js': '',
	'optimizer/tests/web/unit/helper.js': '',
	'corpus/tests/common/unit/b.test.js': '',
	'corpus/tests/common/unit/helper.js': '',
	[`${EMULATOR}/c.test.js`]: '',
	[`${EMULATOR}/helper.js`]: '',
	'tools.test/test-layout-optimizer-search.cjs': ''
};
const SEARCH = 'test-layout-optimizer-search.cjs';
/** What each test of the optimizer reaches in the dry run. */
const NOTED = {
	'a.test.js': [{ ms: 300, reached: ',70,70,8' }],
	'b.test.js': [{ ms: 100, reached: ',70' }],
	'c.test.js': [{ ms: 200, reached: '70' }],
	[SEARCH]: [{ ms: 50, reached: '' }]
};
const QUIET = Object.fromEntries(Object.keys(NOTED).map((name) => [name, [{}]]));

/** Gives some work the optimizer's harness once its dry run is made. */
const measured = (work) =>
	inTree('optimizer.harness.cjs', OPTIMIZER, (tree) => {
		const dry = tree.planned(NOTED, { NODE_TEST_CONTEXT: 'child' });
		assert.equal(dry.status, 0, dry.stderr);
		const kills = path.join(tree.base, 'optimizer-kills.txt');
		return work({ ...tree, dry, kills });
	});

test('the optimizer harness runs every test of its packages, each in a process of its own', () =>
	measured(({ base, dry, kills }) => {
		assert.deepEqual(names(dry), ['b.test.js', 'a.test.js', 'c.test.js', SEARCH]);
		for (const { args, options, told, context } of dry.asked) {
			assert.deepEqual(args.slice(0, -1), [
				'--experimental-strip-types',
				'--no-warnings',
				'--max-old-space-size=1500',
				'--require',
				path.join(base, MODULES_REL, 'optimizer.preload.cjs')
			]);
			assert.deepEqual(options, { cwd: base, timeout: 60000 });
			assert.equal(context, undefined, 'no test reports to the one that runs it');
			assert.match(path.basename(path.dirname(told)), /^optimizer-/);
			assert.ok(!fs.existsSync(path.dirname(told)), 'what it noted is removed');
		}
		assert.deepEqual(
			JSON.parse(fs.readFileSync(path.join(base, 'optimizer-reached.json'), 'utf8')),
			{
				8: [{ file: 'optimizer/tests/web/unit/a.test.js', took: 300 }],
				70: [
					{ file: 'corpus/tests/common/unit/b.test.js', took: 100 },
					{ file: 'optimizer/tests/web/unit/a.test.js', took: 300 },
					{ file: `${EMULATOR}/c.test.js`, took: 200 }
				]
			}
		);
		assert.equal(fs.readFileSync(kills, 'utf8'), '');
	}));

test('it refuses a dry run without a test, or with a red one', () => {
	const { [REPO_PATHS]: paths } = OPTIMIZER;
	inTree('optimizer.harness.cjs', { [REPO_PATHS]: paths }, ({ planned }) => {
		assert.match(planned({}).stderr, /the optimizer lot has no test/);
	});
	inTree('optimizer.harness.cjs', OPTIMIZER, ({ planned }) => {
		const { status, stderr } = planned({ ...NOTED, 'a.test.js': [{ ...RED, reached: '' }] });
		assert.notEqual(status, 0);
		assert.match(stderr, /a\.test\.js fails without a mutant:\ntold\nwhy/);
	});
});

test('a mutant meets the killers of its neighbors first, then the quickest tests', () =>
	measured(({ base, planned, kills }) => {
		const given = (...lines) => {
			fs.writeFileSync(kills, lines.map((line) => `${line.join('\t')}\n`).join(''));
			const { status, asked } = planned(QUIET, mutant('70'));
			assert.equal(status, 0);
			return asked.map(({ name }) => name[0]).join('');
		};
		const [a, b, c] = [
			'optimizer/tests/web/unit/a.test.js',
			'corpus/tests/common/unit/b.test.js',
			`${EMULATOR}/c.test.js`
		];
		assert.equal(given(), 'bca');
		assert.equal(given([10, a], [130, c], [130, c]), 'cab');
		assert.equal(given([9, a], [131, a]), 'bca', 'sixty numbers away is the last neighbor');
		assert.equal(given([70, a], [70, b], [70, b]), 'bac');
		assert.deepEqual(names(planned(QUIET, mutant('8'))), ['a.test.js']);
		assert.deepEqual(names(planned(QUIET, mutant('9'))), [], 'no test reaches it');
		fs.writeFileSync(kills, '');
		const killed = planned({ ...QUIET, 'c.test.js': [RED] }, mutant('70'));
		assert.equal(killed.status, 1);
		assert.deepEqual(names(killed), ['b.test.js', 'c.test.js']);
		assert.equal(fs.readFileSync(kills, 'utf8'), `70\t${c}\n`);
		assert.ok(fs.existsSync(path.join(base, 'optimizer-reached.json')));
	}));

test('a process the machine ended is started again, and never counted as a kill', () =>
	measured(({ planned, kills }) => {
		const ended = { status: null, signal: 'SIGKILL' };
		const spared = planned({ 'a.test.js': [ended, ended, {}] }, mutant('8'));
		assert.deepEqual([spared.status, spared.asked.length], [0, 3]);
		const lost = planned({ 'a.test.js': [ended] }, mutant('8'));
		assert.equal(lost.asked.length, 3);
		assert.match(lost.stderr, /a\.test\.js was ended by the system 3 times/);
		assert.equal(fs.readFileSync(kills, 'utf8'), '');
		const aborted = planned({ 'a.test.js': [{ status: null, signal: 'SIGABRT' }] }, mutant('8'));
		assert.deepEqual([aborted.status, aborted.asked.length], [1, 1], 'its memory was full');
	}));
