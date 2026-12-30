// tools/test/mutation/tools/mutation-lanes/harnesses.test.js

/**
 * ==============================================================================
 * MODULE: Stryker Harness Verdicts
 * DESCRIPTION:
 * Each harness is copied beside stand-ins for what it loads, then run as
 * Stryker runs it. A mutant survives only on status 0: a failing, unsettled or
 * unknown run must end non-zero, and a verdict must name what is left alive.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import ui from '../../../../mutation/modules/ui-pages.check.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { inTree, MODULES_REL, PATHS, REPO_PATHS } from './lib/harness-tree.js';

const TESTS = repoPaths.rel('tools.test');

const FORMATS = {
	[REPO_PATHS]:
		"const root = require('node:path').resolve(__dirname, '../..');\n" +
		`exports.REPO_ROOT = root;\nexports.rel = (id) => id === 'tools.test' && '${TESTS}';\n`,
	[`${TESTS}/test-analyzer-formats-behaviour.cjs`]: `exports.testFiles = (names) => names;
exports.run = async (names) => {
	for (const name of names) {
		// A handle left open by a failing test would keep the process alive.
		if (name === 'throws') setInterval(() => {}, 1000);
		if (name === 'throws') throw new Error('behaviour failed');
		if (name === 'hangs') await new Promise(() => {});
	}
};
`,
	[`${TESTS}/child.cjs`]: "if (process.env.CHILD_FAILS) throw new Error('child saw it');\n",
	[`${TESTS}/armed.cjs`]: `const vm = require('node:vm');
const read = 'typeof __stryker__ === "object" ? __stryker__.activeMutant : "none"';
const own = { __stryker__: { activeMutant: 'own' } };
const got = [vm.runInContext(read, vm.createContext({})), vm.runInNewContext(read)];
if (vm.runInNewContext(read, own) !== 'own') throw new Error('the context of a test was changed');
if (got.join() !== process.env.EXPECT) throw new Error(got.join());
`,
	[`${MODULES_REL}/analyzer-formats.targets.cjs`]: `module.exports = {
	passes: { tests: [], existing: ['child.cjs'] },
	throws: { tests: ['throws'], existing: [] },
	hangs: { tests: ['hangs'], existing: [] },
	armed: { tests: [], existing: ['armed.cjs'] }
};
`
};

test('the layout analysis harness passes only a run whose tests all did', () => {
	inTree('analyzer-formats.harness.cjs', FORMATS, ({ run }) => {
		const target = (name, extra = {}) => run([], { MUTATION_TARGET: name, ...extra });
		assert.equal(target('passes').status, 0);
		const child = target('passes', { CHILD_FAILS: '1' });
		assert.equal(child.status, 1);
		assert.match(child.stderr, /child\.cjs failed: /);
		assert.equal(target('throws').status, 1);
		assert.equal(target('hangs').status, 1);
		const unknown = target('nothing');
		assert.equal(unknown.status, 1);
		assert.match(unknown.stderr, /unknown MUTATION_TARGET nothing/);
	});
});

test('the layout analysis harness hands the active mutant to vm contexts', () => {
	inTree('analyzer-formats.harness.cjs', FORMATS, ({ run }) => {
		const armed = (expect, mutant) =>
			run([], {
				MUTATION_TARGET: 'armed',
				EXPECT: expect,
				...(mutant ? { __STRYKER_ACTIVE_MUTANT__: mutant } : {})
			}).status;
		assert.equal(armed('7,7', '7'), 0);
		assert.equal(armed('none,none'), 0);
	});
});

test('it runs an existing test from the root, and quotes the end of what it said', () => {
	inTree('analyzer-formats.harness.cjs', FORMATS, ({ base, copy, planned }) => {
		const { status, stderr, asked } = planned(
			{ 'child.cjs': [{ status: 2, stdout: `${'a'.repeat(700)}b`, stderr: 'c'.repeat(598) }] },
			{ MUTATION_TARGET: 'passes' }
		);
		assert.equal(status, 1);
		assert.match(stderr, /Error: child\.cjs failed: abc{598}\n/);
		assert.deepEqual(asked[0].args, ['-r', copy, path.join(base, TESTS, 'child.cjs')]);
		assert.deepEqual(asked[0].options, { cwd: base, maxBuffer: 67108864 });
	});
});

const SCORES = {
	'package.json': '{"imports":{"#paths":"./paths.cjs"}}',
	'paths.cjs':
		"exports.REPO_ROOT = __dirname;\nexports.abs = () => require('node:path').join(__dirname, 't');\n",
	't/one.test.cjs': `const reached = (globalThis.__stryker__ ||= { mutantCoverage: { static: {} } });
reached.mutantCoverage.static[1] = 1;
reached.mutantCoverage.static[2] = 1;
if (process.env.__STRYKER_ACTIVE_MUTANT__ === '1') throw new Error('noticed one');
if (process.env.BROKEN) throw new Error('broken');
`
};

test('the scores harness records, then fails only a mutant a test notices', () => {
	inTree('analyzer-scores.harness.cjs', SCORES, ({ base, run }) => {
		assert.equal(run().status, 0);
		const mutant = (id) => run([], { __STRYKER_ACTIVE_MUTANT__: id });
		const killed = mutant('1');
		assert.equal(killed.status, 1);
		assert.match(killed.stderr, /one\.test\.cjs\n.*noticed one/s);
		assert.equal(mutant('2').status, 0);
		assert.equal(mutant('9').status, 0);
		const log = fs.readFileSync(path.join(base, 'analyzer-scores-coverage/kills.log'), 'utf8');
		assert.equal(log, '1\tone.test.cjs\n');
	});
});

test('the scores harness refuses to record over a failing or silent suite', () => {
	inTree('analyzer-scores.harness.cjs', SCORES, ({ run }) => {
		const red = run([], { BROKEN: '1' });
		assert.notEqual(red.status, 0);
		assert.match(red.stderr, /one\.test\.cjs fails without a mutant/);
	});
	inTree('analyzer-scores.harness.cjs', { ...SCORES, 't/one.test.cjs': '' }, ({ run }) => {
		assert.match(run().stderr, /no test reached an instrumented source/);
	});
	inTree('analyzer-scores.harness.cjs', SCORES, (made) => {
		fs.rmSync(path.join(made.base, 't/one.test.cjs'));
		assert.match(made.run().stderr, /no test under /);
	});
});

const LONG = 'nothing can observe it at all';
const entry = (original, extra = {}) => ({
	file: '{optimizer}/a.js',
	source: 'const x = a + b;',
	original,
	replacement: 'a - b',
	reason: LONG,
	...extra
});

/** The optimizer harness's verdict over one report and these equivalents. */
function verdict(mutants, equivalents, source = 'const x = a + b;\n') {
	const report = { files: { 'optimizer/a.js': { source, mutants } } };
	const files = {
		[REPO_PATHS]: PATHS,
		[`${MODULES_REL}/optimizer.preload.cjs`]: '',
		[`${MODULES_REL}/optimizer.equivalents.json`]: JSON.stringify(equivalents),
		'reports/mutation/optimizer.json': JSON.stringify(report)
	};
	return inTree('optimizer.harness.cjs', files, ({ run }) => run(['--verdict']));
}

const alive = (status = 'Survived') => ({
	status,
	replacement: 'a - b',
	location: { start: { line: 1, column: 11 }, end: { line: 1, column: 16 } }
});

test('the optimizer verdict fails on a mutant alive, a stale or a mute entry', () => {
	const listed = verdict([alive()], [entry('a + b')]);
	assert.equal(listed.status, 0);
	assert.match(listed.stdout, /^1 alive, 0 not explained, 0 stale, over 1 file\(s\)/);
	const missed = verdict([alive('NoCoverage')], []);
	assert.equal(missed.status, 1);
	assert.match(missed.stdout, /ALIVE optimizer\/a\.js:1 a \+ b -> a - b/);
	const stale = verdict([alive('Killed')], [entry('a + b')]);
	assert.equal(stale.status, 1);
	assert.match(stale.stdout, /STALE optimizer\/a\.js/);
	const mute = verdict([alive()], [entry('a + b', { reason: 'short' })]);
	assert.equal(mute.status, 1);
	assert.match(mute.stdout, /NO REASON/);
	const elsewhere = verdict([], [entry('a + b', { file: '{optimizer}/other.js' })]);
	assert.equal(elsewhere.status, 0);
});

test('the optimizer verdict matches the text, the change, the line and the file', () => {
	const twoLines = {
		status: 'Survived',
		replacement: 'a -\n\t\tb',
		location: { start: { line: 2, column: 12 }, end: { line: 4, column: 4 } }
	};
	const source = 'let z;\nconst x = (a\n  +   c\n- b);\n';
	const listed = { ...entry('a + c - b'), source: 'const x = (a' };
	const judged = (equivalents) => verdict([twoLines], equivalents, source);
	assert.equal(judged([listed]).status, 0);
	for (const key of ['source', 'original', 'replacement']) {
		const { status, stdout } = judged([{ ...listed, [key]: 'other' }]);
		assert.equal(status, 1, key);
		assert.match(stdout, /ALIVE optimizer\/a\.js:2 a \+ c - b -> a - b\n/);
		assert.match(stdout, /1 not explained, 1 stale/);
	}
	const elsewhere = judged([{ ...listed, file: '{optimizer}/other.js' }]);
	assert.match(elsewhere.stdout, /1 not explained, 0 stale/);
});

test('a reason of twenty characters is the shortest', () => {
	const reasoned = (length) =>
		verdict([alive()], [entry('a + b', { reason: 'r'.repeat(length) })]).status;
	assert.deepEqual([reasoned(19), reasoned(20)], [1, 0]);
	assert.equal(verdict([alive()], [entry('a + b', { reason: undefined })]).status, 1);
});

const report = (status, line = 'x = 1;') => ({
	files: {
		'/r/apps/_shared/ui/p/a.js': {
			source: `${line}\n`,
			mutants: [{ status, mutatorName: 'M', location: { start: { line: 1 } } }]
		}
	}
});
const named = { file: 'p/a.js', source: 'x = 1;', mutator: 'M', replacement: '' };

test('the page verdict names survivors by their line and finds stale entries', () => {
	assert.deepEqual(ui.judge([report('Survived')], []), { unlisted: [named], stale: [] });
	assert.deepEqual(ui.judge([report('NoCoverage')], [named]), { unlisted: [], stale: [] });
	assert.deepEqual(ui.judge([report('Killed')], [named]), { unlisted: [], stale: [named] });
	for (const key of ['source', 'mutator', 'replacement']) {
		const moved = { ...named, [key]: 'other' };
		assert.deepEqual(ui.judge([report('Survived')], [moved]), {
			unlisted: [named],
			stale: [moved]
		});
	}
	const other = { ...named, file: 'p/b.js' };
	assert.deepEqual(ui.judge([report('Survived')], [other]), { unlisted: [named], stale: [] });
	assert.deepEqual(ui.judge([report('Killed')], [other]), { unlisted: [], stale: [] });
});

test('the page verdict command ends non-zero on what it names', () => {
	const judged = (files, args = ['reports'], equivalents = []) =>
		inTree(
			'ui-pages.check.cjs',
			{
				[`${MODULES_REL}/ui-pages.equivalents.json`]: JSON.stringify(equivalents),
				'reports/.keep': '',
				...files
			},
			({ run }) => run(args)
		);
	const one = { 'reports/a.json': JSON.stringify(report('Survived')) };
	assert.equal(judged(one, ['reports'], [named]).status, 0);
	const bad = judged(one);
	assert.equal(bad.status, 1);
	assert.match(bad.stderr, /SURVIVED/);
	assert.equal(
		judged({ 'reports/a.json': JSON.stringify(report('Killed')) }, ['reports'], [named]).status,
		1
	);
	const both = judged(one, ['reports'], [{ ...named, source: 'gone' }]);
	assert.equal(both.status, 1, 'one of each is no balance');
	assert.match(both.stderr, /^SURVIVED .*\nSTALE .*gone/);
	assert.equal(both.stdout, '1 report(s), 1 unlisted, 1 stale\n');
	assert.match(judged({}).stderr, /no report in reports/);
	assert.match(judged({}, []).stderr, /usage: node ui-pages\.check\.cjs/);
});
