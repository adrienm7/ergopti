// tools/test/ci_readers/pipeline_checkouts.test.cjs

/**
 * ==============================================================================
 * MODULE: Whole Pipelines Tests
 * DESCRIPTION:
 * What ci-pipeline.cjs reads of a checkout: every workflow ci.yml calls, the steps of the
 * actions they run, and the refusal of one that is absent, empty or found twice.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { REPO_ROOT, rel: placeOf } = require('../../lib/repo-paths.cjs');
const Pipeline = require('../ci-pipeline.cjs');

const GITHUB = placeOf('github');
const text = (...lines) => lines.join('\n');
const refused = (message) => ({ message: `[ci-pipeline] ${message}` });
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
		'workflows/ci.yml': `jobs:\n  a:\n    uses: ./${GITHUB}/workflows/one.yml\n  b:\n    uses: "./${GITHUB}/workflows/two.yaml"\n  far:\n    uses: o/r/${GITHUB}/workflows/far.yml@v1\n  again:\n    uses: ./${GITHUB}/workflows/one.yml\n`,
		'workflows/one.yml': `jobs:\n  one:\n${RUN}      - name: Call\n        uses: ./${GITHUB}/actions/build/\n        with:\n          x: 1\n\n      # of the next\n      - name: After\n        run: d\n`,
		'workflows/two.yaml': `jobs:\n  two:\n${RUN}      - name: Last\n        run: e\n  watch:\n    uses: ./${GITHUB}/workflows/unstable-tests.yml\n`,
		'actions/build/action.yml': ACTION,
		...files
	};
	for (const [name, content] of Object.entries(all))
		if (content !== null) {
			const file = path.join(root, GITHUB, name);
			fs.mkdirSync(path.dirname(file), { recursive: true });
			fs.writeFileSync(file, content);
		}
	return Pipeline.open(root);
}
const W = `${GITHUB}/workflows`;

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
			`        uses: ./${GITHUB}/actions/build/`,
			'        with:',
			'          x: 1',
			'',
			`      # ci-pipeline: steps of ${GITHUB}/actions/build/action.yml`,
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
	assert.deepEqual(ci.actions(), [{ rel: `${GITHUB}/actions/build/action.yml`, text: ACTION }]);
	assert.deepEqual(open(t).actions(), ci.actions());
	const last = open(t, {
		'workflows/one.yml': `jobs:\n  one:\n${RUN}      - uses: ./${GITHUB}/actions/build\n        with: {}\n  two:\n    uses: x\n`
	});
	assert.deepEqual(
		Pipeline.steps(last.job('one')).map(({ name }) => name),
		['', 'Built', '']
	);
});

test('an action that is absent, empty or not composite is refused', (t) => {
	const action = (content) => () => open(t, { 'actions/build/action.yml': content }).files();
	const rel = `${GITHUB}/actions/build/action.yml`;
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
			ACTION.replace('- run: c', `- uses: ./${GITHUB}/actions/x`)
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
	// A job of another file that reads the same is another job.
	const twin = `jobs:\n  one:\n${RUN}      - run: d\n`;
	const twins = open(t, {
		'workflows/one.yml': twin,
		'workflows/two.yaml': twin.replace('one:', 'two:')
	});
	const [, kept] = twins.files().map((each) => each.text);
	assert.ok(twins.textWithout('two').includes(kept));
});

test('the files are read once, at the first lookup', (t) => {
	const ci = open(t, {
		'workflows/one.yml': `jobs:\n  one:\n${RUN}      - uses: ./${GITHUB}/actions/build\n      - uses: ./${GITHUB}/actions/build\n`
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
	assert.equal(Pipeline.ROOT, REPO_ROOT);
	assert.equal(Pipeline.ENTRY_REL, `${W}/ci.yml`);
	assert.equal(Pipeline.files()[0].rel, Pipeline.ENTRY_REL);
	assert.equal(Pipeline.locate('publication').file, Pipeline.ENTRY_REL);
});
