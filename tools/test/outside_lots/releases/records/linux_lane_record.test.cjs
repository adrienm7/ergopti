// tools/test/outside_lots/releases/records/linux_lane_record.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Lane Record Refusals Test
 * DESCRIPTION:
 * The Linux lane is green once every job of the plan left the count of what it
 * ran. A record missing, doubled, borrowed or below its floor is refused with a
 * sentence that names the job; so is a plan or a record of another shape.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const repoPaths = require('../../../../lib/repo-paths.cjs');
const {
	recordScopedOut,
	validateManifest,
	verifyAggregate
} = require('../../../linux-ci-evidence.cjs');
const { ABSENT, SHA, changed } = require('../../support/evidence_records.cjs');

const TOOL = repoPaths.abs('tools', 'test', 'linux-ci-evidence.cjs');

/** A lane of three jobs: one alone, one in two rows, one that may be missing. */
const manifest = () => ({
	schema_version: 1,
	jobs: {
		lint: { classification: 'mandatory', subjects: { style: 2 } },
		unit: {
			classification: 'mandatory',
			shards: ['core', 'ui-2'],
			subjects: { a: 1, b: 3 },
			shard_subjects: { core: ['a'], 'ui-2': ['b'] }
		},
		extra: { classification: 'optional', subjects: { seen: 1 } }
	}
});

const record = (job, subjects, more = {}) => ({
	schema_version: 1,
	job,
	sha: SHA,
	architecture: 'amd64',
	distro: 'ubuntu',
	session: 'none',
	interpreter: 'LuaJIT 2.1',
	subjects,
	...more
});

/** A green run of that lane. */
const run = () => ({
	manifest: manifest(),
	needs: {
		lint: { result: 'success' },
		unit: { result: 'success' },
		extra: { result: 'skipped' }
	},
	evidence: [
		record('lint', { style: 2 }),
		record('unit', { a: 1 }, { shard: 'core' }),
		record('unit', { b: 4 }, { shard: 'ui-2' })
	],
	expectedSha: SHA
});

/** Each changed value stops the judge with one exact sentence. */
function stopsEach(judge, healthy, cases) {
	judge(structuredClone(healthy));
	for (const [field, value, message] of cases)
		assert.throws(() => judge(changed(healthy, field, value)), { message }, `${field}: ${message}`);
}

test('a plan of another shape is refused', () => {
	const whole = 'Linux CI coverage manifest must have schema_version 1 and a jobs object';
	const shards = 'unit declares invalid shards';
	const rows = 'unit declares invalid shard subjects';
	const kind = 'lint has an invalid coverage classification';
	stopsEach(validateManifest, manifest(), [
		['schema_version', 2, whole],
		['jobs', ABSENT, whole],
		['jobs', [], whole],
		['jobs.lint.classification', 'unknown', kind],
		['jobs.lint.classification', ABSENT, kind],
		['jobs.lint.subjects', ABSENT, 'lint declares no evidence subjects'],
		['jobs.lint.subjects', {}, 'lint declares no evidence subjects'],
		['jobs.lint.subjects', { style: 0 }, 'lint/style has an invalid assertion floor'],
		['jobs.lint.subjects', { style: 1.5 }, 'lint/style has an invalid assertion floor'],
		['jobs.lint.subjects', { style: '2' }, 'lint/style has an invalid assertion floor'],
		['jobs.lint.subjects', { '': 2 }, 'lint/ has an invalid assertion floor'],
		...[
			'core',
			[],
			['core', 'core'],
			['core', 7],
			['core', 'UI'],
			['core', '-ui'],
			['core', 'ui 2'],
			['core', '']
		].map((value) => ['jobs.unit.shards', value, shards]),
		...[
			null,
			['core', 'ui-2'],
			{ core: ['a'] },
			{ 'ui-2': ['b'], core: ['a'] },
			{ core: 'a', 'ui-2': ['b'] },
			{ core: [], 'ui-2': ['a', 'b'] },
			{ core: ['a', 'b'], 'ui-2': ['b'] },
			{ core: ['a'], 'ui-2': ['c'] },
			{ core: ['a', 'b'], 'ui-2': ['c'] }
		].map((value) => ['jobs.unit.shard_subjects', value, rows]),
		['jobs.unit.shards', ABSENT, rows]
	]);
	for (const classification of ['mandatory', 'optional', 'complete'])
		validateManifest(changed(manifest(), 'jobs.lint.classification', classification));
	// The order of the subjects in the two lists is no difference.
	validateManifest(
		changed(manifest(), 'jobs.unit', {
			classification: 'mandatory',
			shards: ['z', 'a'],
			subjects: { two: 1, one: 1, three: 1 },
			shard_subjects: { z: ['two', 'three'], a: ['one'] }
		})
	);
	validateManifest(changed(manifest(), 'jobs.lint.shards', ['0-a']));
});

test('a record of another shape or another commit is refused', () => {
	const missing = (field) => `evidence is missing ${field}`;
	const first = (field, ...rest) => [`evidence.0.${field}`, ...rest];
	const count = 'lint/style has no positive executed assertion count';
	const shard = 'unit evidence has an invalid shard';
	assert.deepEqual(verifyAggregate(run()), { scoped_out: [] });
	stopsEach(verifyAggregate, run(), [
		first('schema_version', 2, 'evidence has an unsupported schema_version'),
		...['job', 'sha', 'architecture', 'distro', 'session', 'interpreter'].flatMap((field) =>
			[ABSENT, 7, '', ' '].map((value) => first(field, value, missing(field)))
		),
		first('sha', 'b'.repeat(40), `lint evidence belongs to ${'b'.repeat(40)}, expected ${SHA}`),
		first('subjects', ABSENT, 'lint evidence has no subjects object'),
		first('subjects', [], 'lint evidence has no subjects object'),
		...[0, -1, 1.5, '2'].map((value) => first('subjects', { style: value }, count)),
		first('subjects', { '': 1 }, 'lint/ has no positive executed assertion count'),
		...[7, 'UI', '-ui', 'ui 2', ''].map((value) => ['evidence.1.shard', value, shard])
	]);
});

test('each job of the plan left its records once, above its floor', () => {
	const evidence = run().evidence;
	stopsEach(verifyAggregate, run(), [
		['needs', null, 'needs must be an object'],
		['needs', [], 'needs must be an object'],
		['evidence.1.shard', 'other', 'unit evidence names undeclared shard other'],
		['evidence.1.shard', ABSENT, 'unit evidence names undeclared shard undefined'],
		['evidence.0.shard', 'core', 'lint evidence names undeclared shard core'],
		['evidence.2.shard', 'core', 'duplicate evidence document for unit shard core'],
		['evidence.0.job', 'other', 'evidence names unclassified job other'],
		[
			'evidence.0.subjects',
			{ style: 2, toString: 1 },
			'evidence names unclassified subject lint/toString'
		],
		['evidence.1.subjects', { b: 3 }, "unit shard core recorded another row's subject b"],
		['evidence', [evidence[0], ...evidence], 'duplicate evidence for lint/style'],
		['needs.lint', ABSENT, 'mandatory job lint is missing from needs'],
		['needs.lint.result', 'failure', 'mandatory job lint concluded failure'],
		['needs.lint', {}, 'mandatory job lint concluded without a result'],
		['needs.extra.result', 'failure', 'optional job extra concluded failure'],
		['needs.extra.result', 'cancelled', 'optional job extra concluded cancelled'],
		['needs.extra.result', 'success', 'successful job extra has no evidence for seen'],
		['needs.more', { result: 'success' }, 'needs contains unclassified Linux job more'],
		['evidence', [evidence[0], evidence[1]], 'successful job unit has no evidence from shard ui-2'],
		['evidence', evidence.slice(1), 'successful job lint has no evidence for style'],
		['evidence.0.subjects.style', 1, 'lint/style recorded 1 assertion(s), expected at least 2'],
		[
			'evidence.1.scoped_out',
			true,
			'unit shard core is scoped out without the persisted plan leaving it out'
		]
	]);
	verifyAggregate(changed(run(), 'needs.extra', ABSENT));
	const seen = [...evidence, record('extra', { seen: 1 })];
	verifyAggregate({ ...changed(run(), 'needs.extra.result', 'success'), evidence: seen });
});

/** Runs a case in a folder of its own. */
function inFolder(act) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-linux-lane-'));
	try {
		return act((...names) => path.join(folder, ...names));
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

test('a row left out says so, and nothing more', () => {
	inFolder((at) => {
		const output = at('deep', 'row.json');
		const given = {
			job: 'test-linux',
			shard: 'core',
			sha: SHA,
			architecture: 'amd64',
			output,
			subjects: []
		};
		for (const [field, value] of [
			['job', 'unit'],
			['output', ABSENT],
			['sha', ABSENT],
			['architecture', ABSENT],
			['subjects', ['a=1']],
			['shard', ABSENT],
			['shard', 'UI']
		])
			assert.throws(() => recordScopedOut(changed(given, field, value)), {
				message: 'Invalid scoped-out record request.'
			});
		assert.equal(fs.existsSync(output), false);
		recordScopedOut(given);
		recordScopedOut(given);
		assert.equal(
			fs.readFileSync(output, 'utf8'),
			`${JSON.stringify(
				{
					schema_version: 1,
					job: 'test-linux',
					shard: 'core',
					sha: SHA,
					architecture: 'amd64',
					distro: 'ubuntu',
					session: 'not-run-scoped-out',
					interpreter: 'not-run-scoped-out',
					subjects: {},
					scoped_out: true
				},
				null,
				2
			)}\n`
		);
	});
});

const command = (...words) => {
	const answer = spawnSync(process.execPath, [TOOL, ...words], { encoding: 'utf8' });
	return [answer.status, answer.stdout, answer.stderr];
};
const failure = (message) => [1, '', `Linux CI evidence error: ${message}\n`];

test('the command records what a job ran', () => {
	inFolder((at) => {
		const output = at('deep', 'unit.json');
		const words = {
			job: 'unit',
			output,
			sha: SHA,
			architecture: 'amd64',
			distro: 'ubuntu',
			session: 'none',
			interpreter: 'lua'
		};
		const spell = (options) =>
			Object.entries(options).flatMap(([key, value]) => [`--${key}`, value]);
		const whole = ['record', ...spell(words)];
		for (const field of Object.keys(words)) {
			const { [field]: _dropped, ...rest } = words;
			assert.deepEqual(
				command('record', ...spell(rest), '--subject', 'a=1'),
				failure(`record requires --${field}`)
			);
		}
		for (const value of ['a', 'a=0', 'a=01', 'a=1x', '=1', 'a=b=1'])
			assert.deepEqual(
				command(...whole, '--subject', value),
				failure(`invalid --subject value: ${value}`)
			);
		assert.deepEqual(command(...whole), failure('record requires at least one --subject'));
		assert.deepEqual(
			command(...whole, '--subject', 'a=1', '--subject', 'a=2'),
			failure('duplicate subject: a')
		);
		assert.deepEqual(
			command(...whole, '--subject', 'a=1', '--shard', 'UI'),
			failure('invalid --shard value')
		);
		assert.deepEqual(command('record', 'word'), failure('unexpected argument: word'));
		for (const rest of [['--job'], ['--job', '--sha']])
			assert.deepEqual(command('record', ...rest), failure('missing value for --job'));
		assert.equal(fs.existsSync(output), false);
		const { output: _output, ...facts } = words;
		const wanted = (shard) =>
			`${JSON.stringify(
				{ schema_version: 1, job: facts.job, ...shard, ...facts, subjects: { a: 10, 'b c': 2 } },
				null,
				2
			)}\n`;
		const subjects = ['--subject', 'a=10', '--subject', 'b c=2'];
		assert.deepEqual(command(...whole, ...subjects), [0, '', '']);
		assert.equal(fs.readFileSync(output, 'utf8'), wanted({}));
		assert.deepEqual(command(...whole, ...subjects, '--shard', 'core'), [0, '', '']);
		assert.equal(fs.readFileSync(output, 'utf8'), wanted({ shard: 'core' }));
		assert.deepEqual(
			command('record-scoped-out', '--job', 'unit'),
			failure('Invalid scoped-out record request.')
		);
	});
	const usage = failure('usage: linux-ci-evidence.cjs <record|verify> [options]');
	assert.deepEqual(command(), usage);
	assert.deepEqual(command('other'), usage);
});

test('the command judges the records of a folder', () => {
	inFolder((at) => {
		const { manifest: plan, needs, evidence } = run();
		fs.mkdirSync(at('records', 'deep'), { recursive: true });
		fs.writeFileSync(at('plan.json'), JSON.stringify(plan));
		evidence.forEach((one, index) =>
			fs.writeFileSync(
				at('records', ...(index ? ['deep'] : []), `${index}.json`),
				JSON.stringify(one)
			)
		);
		fs.writeFileSync(at('records', 'notes.txt'), 'not a record');
		const words = {
			manifest: at('plan.json'),
			needs: JSON.stringify(needs),
			'evidence-dir': at('records'),
			sha: SHA
		};
		const judge = (more = {}) =>
			command(
				'verify',
				...Object.entries({ ...words, ...more })
					.filter(([, value]) => value !== null)
					.flatMap(([key, value]) => [`--${key}`, value])
			);
		assert.deepEqual(judge(), [0, '', '']);
		for (const field of Object.keys(words))
			assert.deepEqual(judge({ [field]: null }), failure(`verify requires --${field}`));
		assert.deepEqual(
			judge({ 'evidence-dir': at('none') }),
			failure(`evidence directory does not exist: ${at('none')}`)
		);
		assert.match(
			judge({ manifest: at('none') })[2],
			/error: manifest is not readable JSON: ENOENT/
		);
		fs.writeFileSync(at('records', 'deep', '1.json'), '{');
		assert.match(judge()[2], /error: evidence deep\/1\.json is not readable JSON: /);
	});
});
