// tools/test/ci_readers/pipeline_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Pipeline Edges Tests
 * DESCRIPTION:
 * The columns where ci-pipeline.cjs stops: a line one space past a border belongs to the
 * block, and a comment or a script names no call.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { rel } = require('../../lib/repo-paths.cjs');
const Pipeline = require('../ci-pipeline.cjs');
const { trimTrailing } = require('../lib/workflow_lines.cjs');

const text = (...lines) => lines.join('\n');
const refused = (message) => ({ message: `[ci-pipeline] ${message}` });
const LOCAL = `./${rel('github')}/actions/build`;

test('a line one space past a border is inside', () => {
	assert.equal(Pipeline.field(text('    if: >-', '     one', '    then: x'), 'if'), 'one');
	assert.equal(
		Pipeline.stepField(text('      - if: >-', '         one', '        run: x'), 'if'),
		'one'
	);
	assert.deepEqual(Pipeline.needsOf(text('    needs:', '     - a', '    if: x')), ['a']);
	assert.deepEqual(Pipeline.runOf(text('      - run: |', '         one', '        if: x')), [
		'one'
	]);
	assert.deepEqual(Pipeline.runOf(text('      - run:', '          one')), ['one']);
});

test('a trailing comment belongs to what follows only at or before its column', () => {
	const body = (comment) =>
		Pipeline.jobsOfText(text('jobs:', '  a:', '    x: 1', comment, '  b:', '    y: 2'), 'w.yml')[0]
			.body;
	assert.equal(body('  # of b'), '    x: 1');
	assert.equal(body('   # of a'), text('    x: 1', '   # of a'));
	const step = (comment) =>
		Pipeline.steps(text('    steps:', '      - run: a', comment, '      - run: b'))[0].body;
	assert.equal(step('      # of the next'), '      - run: a');
	assert.equal(step('       # of this one'), text('      - run: a', '       # of this one'));
	assert.deepEqual(trimTrailing(['', '  # a', ' '], 2), []);
	assert.deepEqual(trimTrailing(['# a', ''], undefined), ['# a']);
});

test('steps that hold none, and a block that closes at once', () => {
	assert.deepEqual(Pipeline.steps(text('    steps:', '    if: x', '      - run: a')), []);
	assert.deepEqual(Pipeline.scriptBlock(['if (a) {', '}', '}'], 'if (a)'), ['if (a) {', '}']);
	assert.equal(Pipeline.blockExits(['if (a) {', '  exit 1', '}'], '1'), true);
});

/** Inlines one action into a job of one step. */
const inline = (action, ...lines) => Pipeline.inlineActions(text(...lines), 'w.yml', () => action);
const ACTION = text('runs:', '  using: composite', '  steps:', '    - run: b');
const CALLED = ['', `      # ci-pipeline: steps of ${LOCAL.slice(2)}/action.yml`, '      - run: b'];

test('the steps of an action come right after the whole step that calls it', () => {
	const call = `      - uses: ${LOCAL}`;
	assert.equal(inline(ACTION, call, call), text(call, ...CALLED, call, ...CALLED));
	const given = ['        with:', '', '          # why', '          x: 1'];
	assert.equal(
		inline(ACTION, call, ...given, '', '      # next', '      - run: c'),
		text(call, ...given, ...CALLED, '', '      # next', '      - run: c')
	);
	assert.equal(
		inline(ACTION, call, '       deeper', '    if: x'),
		text(call, '       deeper', ...CALLED, '    if: x')
	);
	const first = text('  steps:', '    - run: b', '   # kept', '  using: composite');
	assert.equal(inline(first, call), text(call, ...CALLED, '     # kept'));
	assert.equal(inline(text(ACTION, '   odd: 1'), call), text(call, ...CALLED, '     odd: 1'));
});

test('a local call that a script prints is data, wherever its block ends', () => {
	const said = `uses: ${LOCAL} # why`;
	const script = ['      - run: |', '          a', '', `          ${said}`];
	assert.equal(inline(ACTION, ...script), text(...script));
	assert.equal(
		inline(ACTION, '      - run: >-', `          ${said}`),
		text('      - run: >-', `          ${said}`)
	);
	for (const after of [`      ${said}`, `    ${said}`])
		assert.throws(
			() => inline(ACTION, ...script, after),
			refused(`w.yml:5: cannot follow the local call '${said}'`)
		);
	assert.throws(
		() => inline(ACTION, '        run: |', '          a', `        ${said}`),
		refused(`w.yml:3: cannot follow the local call '${said}'`)
	);
	assert.throws(
		() => inline(ACTION, '      - run: a', `        ${said}`),
		refused(`w.yml:2: cannot follow the local call '${said}'`)
	);
});
