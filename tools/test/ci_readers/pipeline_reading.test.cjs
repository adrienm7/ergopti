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
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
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

// ================================
// ================================
// ======= 1/ Whole checkouts =====
// ================================
// ================================

const RUN = '    runs-on: x\n    steps:\n';
const ACTION = text(
	'name: B',
	'runs:',
	"  using: 'composite'",
	'  steps:',
	'    # first',
	'    - name: Built',
	'      run: |',
	'        b',
	'',
	'    - run: c',
	'  # past',
	'other: 1'
);

/** Opens a checkout of the given files over a small whole one. */
function open(t, files = {}) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-pipeline-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const all = {
		'workflows/ci.yml': `jobs:\n  a:\n    uses: ./.github/workflows/one.yml\n  b:\n    uses: "./.github/workflows/two.yaml"\n  far:\n    uses: o/r/.github/workflows/far.yml@v1\n  again:\n    uses: ./.github/workflows/one.yml\n`,
		'workflows/one.yml': `jobs:\n  one:\n${RUN}      - name: Call\n        uses: ./.github/actions/build/\n        with:\n          x: 1\n\n      # of the next\n      - name: After\n        run: d\n`,
		'workflows/two.yaml': `jobs:\n  two:\n${RUN}      - name: Last\n        run: e\n  watch:\n    uses: ./.github/workflows/unstable-tests.yml\n`,
		'actions/build/action.yml': ACTION,
		...files
	};
	for (const [name, content] of Object.entries(all))
		if (content !== null) {
			const file = path.join(root, '.github', name);
			fs.mkdirSync(path.dirname(file), { recursive: true });
			fs.writeFileSync(file, content);
		}
	return Pipeline.open(root);
}
const W = '.github/workflows';

test('the pipeline is every workflow ci.yml calls, once, but those beside the lanes', (t) => {
	const ci = open(t);
	assert.deepEqual(
		ci.files().map(({ rel }) => rel),
		[`${W}/ci.yml`, `${W}/one.yml`, `${W}/two.yaml`]
	);
	assert.equal(
		ci.text(),
		ci
			.files()
			.map((entry) => entry.text)
			.join('\n')
	);
	assert.equal(ci.file(`${W}/two.yaml`), ci.files()[2].text);
	assert.throws(
		() => ci.file('x.yml'),
		refused(`x.yml is not part of the pipeline (${W}/ci.yml, ${W}/one.yml, ${W}/two.yaml)`)
	);
	assert.deepEqual(
		ci.jobs(`${W}/two.yaml`).map(({ id }) => id),
		['two', 'watch']
	);
	assert.deepEqual(ci.locate('two'), {
		id: 'two',
		file: `${W}/two.yaml`,
		line: 2,
		body: ci.job('two')
	});
	assert.deepEqual(
		ci.calls().map(({ id }) => id),
		['a', 'b', 'far', 'again']
	);
	assert.deepEqual(ci.calls(`${W}/one.yml`), []);
	// What a caller does to an answer reaches no other caller.
	ci.files()[0].text = '';
	assert.notEqual(ci.files()[0].text, '');
});

test('the steps of an action follow the step that runs it', (t) => {
	const ci = open(t);
	assert.equal(
		ci.file(`${W}/one.yml`),
		text(
			'jobs:',
			'  one:',
			'    runs-on: x',
			'    steps:',
			'      - name: Call',
			'        uses: ./.github/actions/build/',
			'        with:',
			'          x: 1',
			'',
			'      # ci-pipeline: steps of .github/actions/build/action.yml',
			'      # first',
			'      - name: Built',
			'        run: |',
			'          b',
			'',
			'      - run: c',
			'',
			'      # of the next',
			'      - name: After',
			'        run: d',
			''
		)
	);
	assert.deepEqual(ci.findStep('Built'), {
		file: `${W}/one.yml`,
		job: 'one',
		body: text('      - name: Built', '        run: |', '          b')
	});
	assert.deepEqual(ci.actions(), [{ rel: '.github/actions/build/action.yml', text: ACTION }]);
	assert.deepEqual(open(t).actions(), ci.actions());
	const last = open(t, {
		'workflows/one.yml': `jobs:\n  one:\n${RUN}      - uses: ./.github/actions/build\n        with: {}\n  two:\n    uses: x\n`
	});
	assert.deepEqual(
		Pipeline.steps(last.job('one')).map(({ name }) => name),
		['', 'Built', '']
	);
});

test('an action that is absent, empty or not composite is refused', (t) => {
	const action = (content) => () => open(t, { 'actions/build/action.yml': content }).files();
	const rel = '.github/actions/build/action.yml';
	for (const [message, content] of [
		[`${rel} (run from ${W}/one.yml) does not exist`, null],
		[`${rel} (run from ${W}/one.yml) is empty`, ' \n'],
		[`${rel} is not a composite action`, ACTION.replace("'composite'", 'node20')],
		[`${rel} has no runs.steps block at two spaces`, ACTION.replace('  steps:', '    steps:')],
		[
			`${rel} declares no step`,
			text('runs:', '  using: composite', '  steps:', '    # none', '  other:', '    - run: x')
		],
		[
			`${rel} runs another local action; the loader inlines one level only`,
			ACTION.replace('- run: c', '- uses: ./.github/actions/x')
		]
	])
		assert.throws(action(content), refused(message));
});

test('a called workflow that is absent, empty or without a job is refused', (t) => {
	const from = (rel, content) => () => open(t, { [rel]: content }).files();
	for (const [message, rel, content] of [
		[`${W}/one.yml (called from ${W}/ci.yml) does not exist`, 'workflows/one.yml', null],
		[`${W}/one.yml (called from ${W}/ci.yml) is empty`, 'workflows/one.yml', '\n'],
		[`${W}/one.yml has no top-level jobs: block`, 'workflows/one.yml', 'name: x\n  jobs:\n'],
		[`${W}/ci.yml (called from the repository) does not exist`, 'workflows/ci.yml', null],
		[
			`${W}/ci.yml calls no reusable workflow; the layout changed`,
			'workflows/ci.yml',
			'jobs:\n  a:\n    uses: o/r@v1\n'
		]
	])
		assert.throws(from(rel, content), refused(message));
});

test('a job or a step is found once in the whole pipeline', (t) => {
	const ci = open(t, {
		'workflows/two.yaml': `jobs:\n  one:\n${RUN}      - name: After\n        run: e\n`
	});
	assert.throws(
		() => ci.locate('one'),
		refused(`job 'one' is defined 2 times: ${W}/one.yml:2, ${W}/two.yaml:2`)
	);
	assert.throws(() => ci.locate('none'), refused("no job 'none' in the pipeline"));
	assert.throws(
		() => ci.findStep('After'),
		refused(`step 'After' appears 2 times: ${W}/one.yml one, ${W}/two.yaml one`)
	);
	assert.throws(() => ci.findStep('none'), refused("no step named 'none' in the pipeline"));
});

test('the pipeline without one job keeps every other line', (t) => {
	const ci = open(t);
	const [entry, one, two] = ci.files().map((each) => each.text);
	assert.equal(ci.textWithout('two'), [entry, one, two.replace(ci.job('two'), '')].join('\n'));
});

test('the files are read once, at the first lookup', (t) => {
	const ci = open(t, {
		'workflows/one.yml': `jobs:\n  one:\n${RUN}      - uses: ./.github/actions/build\n      - uses: ./.github/actions/build\n`
	});
	const read = fs.readFileSync;
	const seen = [];
	fs.readFileSync = (file, ...rest) => {
		seen.push(path.basename(file));
		return read(file, ...rest);
	};
	try {
		ci.text();
		ci.files();
		ci.actions();
	} finally {
		fs.readFileSync = read;
	}
	assert.deepEqual(seen.sort(), ['action.yml', 'ci.yml', 'one.yml', 'two.yaml']);
});

test('the module answers for this checkout', () => {
	assert.equal(Pipeline.ROOT, path.resolve(__dirname, '..', '..', '..'));
	assert.equal(Pipeline.ENTRY_REL, `${W}/ci.yml`);
	assert.equal(Pipeline.files()[0].rel, Pipeline.ENTRY_REL);
	assert.equal(Pipeline.locate('publication').file, Pipeline.ENTRY_REL);
});
