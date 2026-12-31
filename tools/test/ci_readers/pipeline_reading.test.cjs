// tools/test/ci_readers/pipeline_reading.test.cjs

/**
 * ==============================================================================
 * MODULE: Pipeline Reading Tests
 * DESCRIPTION:
 * What ci-pipeline.cjs answers of a workflow: each job, key, need, step and script, exactly,
 * and the refusal of every layout it cannot read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const Pipeline = require('../ci-pipeline.cjs');

const REL = 'w.yml';
const text = (...lines) => lines.join('\n');
const refused = (message) => ({ message: `[ci-pipeline] ${message}` });
const jobs = (...lines) => Pipeline.jobsOfText(text(...lines), REL);

test('a workflow is cut into its jobs, each an exact piece of it', () => {
	const found = jobs(
		'name: W',
		'jobs: ',
		'# before',
		'',
		'  one: # the first',
		'    name: One',
		'',
		'    # inside',
		'    runs-on: x',
		'    # of one',
		'',
		'  # of two',
		'',
		'  two_2-b:',
		'    uses: y',
		'env:',
		'  three:',
		'    uses: z'
	);
	assert.deepEqual(found, [
		{
			id: 'one',
			file: REL,
			line: 5,
			body: text('    name: One', '', '    # inside', '    runs-on: x', '    # of one')
		},
		{ id: 'two_2-b', file: REL, line: 14, body: '    uses: y' }
	]);
	assert.ok(Object.isFrozen(found) && Object.isFrozen(found[0]));
	assert.deepEqual(jobs('jobs:', '  a:', '    x: 1', '', '    # end', '      '), [
		{ id: 'a', file: REL, line: 2, body: text('    x: 1', '', '    # end') }
	]);
	// The same text in another file keeps that file's name.
	assert.equal(Pipeline.jobsOfText('jobs:\n  a:\n    x: 1', 'other.yml')[0].file, 'other.yml');
});

test('a workflow the job checks cannot read is refused where it is', () => {
	for (const [message, ...lines] of [
		['w.yml has no top-level jobs: block', 'name: W', ' jobs:'],
		['w.yml has no top-level jobs: block', 'jobs: {}'],
		['w.yml declares no job', 'jobs:', '# none'],
		['w.yml declares no job', 'jobs:', 'env: 1'],
		["w.yml:2: expected a job key at two spaces, got 'a:'", 'jobs:', ' a:', '    x: 1'],
		["w.yml:2: expected a job key at two spaces, got 'a:'", 'jobs:', '   a:', '    x: 1'],
		['w.yml:2: expected a job key at two spaces, got \'"a":\'', 'jobs:', '  "a":', '    x: 1'],
		["w.yml:2: expected a job key at two spaces, got 'a: {x: 1}'", 'jobs:', '  a: {x: 1}'],
		["w.yml:3: 'x: 1' is indented under jobs: before any job key", 'jobs:', '# c', '    x: 1'],
		["w.yml:2: job 'a' has no job-level key", 'jobs:', '  a:', '  b:', '    x: 1'],
		["w.yml:4: job 'b' has no job-level key", 'jobs:', '  a:', '    x: 1', '  b:'],
		[
			"w.yml:3: job 'a' starts its keys at 5 spaces; job keys must sit at exactly 4",
			'jobs:',
			'  a:',
			'     x: 1'
		],
		[
			"w.yml:4: job 'a' has a job-level line the checks cannot read: '- x'; write each job key plain and on its own line",
			'jobs:',
			'  a:',
			'    x: 1',
			'    - x'
		],
		[
			"w.yml:3: job 'a' has a job-level line the checks cannot read: ''if': no'; write each job key plain and on its own line",
			'jobs:',
			'  a:',
			"    'if': no"
		]
	])
		assert.throws(() => jobs(...lines), refused(message), lines.join(' / '));
	assert.equal(jobs('jobs:', '  a:', '    x: 1', '     deeper').length, 1);
});

test('a job key is read on its line or folded from its block', () => {
	const body = text(
		'    name:  A name ',
		'    # if: no',
		'    if: >-',
		'      one',
		'',
		'      two',
		'    on|e: x',
		'    run: |',
		'      three',
		'    list:',
		'      - four',
		'        five',
		'    folded: >+',
		'      six',
		'    more: | x'
	);
	assert.equal(Pipeline.field(body, 'name'), 'A name');
	assert.equal(Pipeline.field(body, 'if'), 'one two');
	assert.equal(Pipeline.field(body, 'run'), 'three');
	assert.equal(Pipeline.field(body, 'list'), '- four five');
	assert.equal(Pipeline.field(body, 'folded'), 'six');
	assert.equal(Pipeline.field(body, 'more'), '| x');
	assert.equal(Pipeline.field(body, 'on|e'), 'x');
	assert.equal(Pipeline.field(body, 'n.me'), null);
	assert.equal(Pipeline.field(body, 'absent'), null);
	assert.equal(Pipeline.field('      name: x', 'name'), null);
	assert.equal(Pipeline.field('    name:', 'name'), '');
	assert.throws(
		() => Pipeline.field('    a: 1\n    a: 2\n    a: 3', 'a'),
		refused("job key 'a' in one job appears 3 times")
	);
});

test('the needs of a job, in each way YAML writes them', () => {
	const needs = (...lines) => Pipeline.needsOf(text('    name: x', ...lines));
	assert.deepEqual(needs(), []);
	assert.deepEqual(needs('      needs: a'), []);
	assert.deepEqual(needs('    needs: a'), ['a']);
	assert.deepEqual(needs('    needs: [a, b-2 ,, c]'), ['a', 'b-2', 'c']);
	assert.deepEqual(needs('    needs: []'), []);
	assert.deepEqual(
		needs('    needs:', '      - a', '', '      -  b_2 ', '    if: x', '      - c'),
		['a', 'b_2']
	);
	assert.throws(
		() => needs('    needs: [a,', '      b]'),
		refused('multi-line flow list in needs: [a,')
	);
	assert.throws(() => needs('    needs:', '      - "a"'), refused('unreadable needs entry: - "a"'));
});

const STEPS = text(
	'    runs-on: x',
	'    steps: &shared',
	'      # before',
	'      - uses: a',
	'        with:',
	'          name: not this',
	'',
	'      # of the next',
	"      - name: 'Two'",
	'        # inside',
	'        run: |',
	'          one',
	'',
	'            two ',
	'      # end',
	'',
	'      - run: three',
	'        name: "Say \'it\'"',
	'      - if: x',
	"        name: It's",
	'    # a comment of the job',
	'    timeout-minutes: 5',
	'      - run: past the steps'
);

test('a job is cut into its steps, each with its name', () => {
	const found = Pipeline.steps(STEPS);
	assert.deepEqual(found, [
		{ name: '', body: text('      - uses: a', '        with:', '          name: not this') },
		{
			name: 'Two',
			body: text(
				"      - name: 'Two'",
				'        # inside',
				'        run: |',
				'          one',
				'',
				'            two '
			)
		},
		{ name: "Say 'it'", body: text('      - run: three', '        name: "Say \'it\'"') },
		{ name: "It's", body: text('      - if: x', "        name: It's") }
	]);
	assert.ok(Object.isFrozen(found) && Object.isFrozen(found[0]));
	assert.deepEqual(Pipeline.steps('    runs-on: x'), []);
	assert.deepEqual(Pipeline.steps('      steps:\n      - run: x'), []);
	assert.deepEqual(Pipeline.steps('    steps:'), []);
	assert.equal(Pipeline.steps('    steps:\n      - run: a\n    # c\n      - run: b').length, 2);
});

test('steps the step checks cannot read are refused', () => {
	for (const [message, ...lines] of [
		["a step must start as '- key:' at six spaces, got '- \"run\": a'", '      - "run": a'],
		["a step must start as '- key:' at six spaces, got 'run: a'", '      run: a'],
		["a steps line at 7 spaces: 'if: a'", '      - run: a', '       if: a'],
		["a steps line at 5 spaces: '- run: a'", '     - run: a'],
		["'run: a' sits under steps: before the first step", '        run: a'],
		[
			"a step line the checks cannot read: ''if': a'; write each step key plain and on its own line",
			'      - run: a',
			"        'if': a"
		]
	])
		assert.throws(
			() => Pipeline.steps(text('    steps:', ...lines)),
			refused(message),
			lines.join(' / ')
		);
});

test('a step is found by its whole name, once', () => {
	assert.equal(Pipeline.step(STEPS, 'Two'), Pipeline.steps(STEPS)[1].body);
	assert.throws(() => Pipeline.step(STEPS, 'Tw'), refused("no step named 'Tw' in this job"));
	const twice = '    steps:\n      - name: A\n      - name: A';
	assert.throws(() => Pipeline.step(twice, 'A'), refused("step 'A' appears 2 times in one job"));
});

test('a step key is read at the head of the step or below it', () => {
	const step = text(
		'      - if: a',
		'        run: >',
		'          b',
		'          c',
		'        with:',
		'          if: d'
	);
	assert.deepEqual(
		['if', 'run', 'with', 'name'].map((key) => Pipeline.stepField(step, key)),
		['a', 'b c', 'if: d', null]
	);
	assert.equal(Pipeline.stepField('      - r.n: a', 'r.n'), 'a');
	assert.equal(Pipeline.stepField('      - run: a', 'r.n'), null);
	assert.throws(
		() => Pipeline.stepField('      - a: 1\n        a: 2', 'a'),
		refused("step key 'a' in one step appears 2 times")
	);
});

test('the script of a step, line by line', () => {
	assert.deepEqual(Pipeline.runOf(Pipeline.steps(STEPS)[1].body), ['one', '', '  two ']);
	assert.deepEqual(Pipeline.runOf('      - run: a b '), ['a b']);
	assert.deepEqual(Pipeline.runOf('      - if: x\n        run: a'), ['a']);
	assert.equal(Pipeline.runOf('      - uses: a\n          run: b'), null);
	assert.deepEqual(
		Pipeline.runOf(
			text(
				'      - run: |',
				'',
				'          # a',
				'          b',
				'          # c',
				'',
				'        if: x',
				'          d'
			)
		),
		['', '# a', 'b', '# c']
	);
	assert.throws(
		() => Pipeline.runOf('      - run: |\n\n        if: x'),
		refused("step '- run: |' has an empty run: script")
	);
});

test('a block of a script, and what it ends with', () => {
	const script = [
		'if (a) {',
		'  x',
		'  }',
		'',
		'}',
		'  if (b) { y; exit 1 }  ',
		'if (c) {',
		'  # exit 1',
		'}'
	];
	assert.deepEqual(Pipeline.scriptBlock(script, 'if (a) {'), script.slice(0, 5));
	assert.deepEqual(Pipeline.scriptBlock(script, 'if (b)'), [script[5]]);
	assert.throws(
		() => Pipeline.scriptBlock(script, 'if ('),
		refused("expected one script line starting with 'if (', found 3")
	);
	assert.throws(
		() => Pipeline.scriptBlock(['if (a) {', '  }'], 'if (a)'),
		refused("the block opened by 'if (a)' never closes at its own column")
	);
	const exits = (code, ...block) => Pipeline.blockExits(block, code);
	assert.ok(exits('1', 'if (a) {', '  x', '  exit 1  ', '', '  # said', '}'));
	assert.ok(exits('$e', '{ x;exit $e }'));
	assert.ok(exits('1', '{ exit 1 }'));
	for (const block of [
		['if (a) {', '  exit 1', '  x', '}'],
		['if (a) {', '  exit 10', '}'],
		['if (a) {', '  # exit 1', '}'],
		['if (a) {', '  echo exit 1', '}'],
		['if (a) {', '}'],
		['if (a) {', '  x', '} exit 1'],
		['exit 1', '  x', '}']
	])
		assert.equal(exits('1', ...block), false, block.join(' / '));
});
