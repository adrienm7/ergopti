// tools/test/ci_readers/full_default_refusals.test.cjs

/**
 * ==============================================================================
 * MODULE: Full CI Graph Refusal Tests
 * DESCRIPTION:
 * ci-full-default.cjs admits one pipeline only: one real change of its workflows per case, and
 * the exact refusal it meets.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const Full = require('../ci-full-default.cjs');
const Raw = require('../ci-pipeline.cjs');

const files = Raw.files();
const refused = (message) => ({ message: `[ci-full-default] ${message}` });

/** The text with its only `from` replaced. */
function once(text, from, to) {
	assert.equal(text.split(from).length, 2, `one '${from}'`);
	return text.replace(from, () => to);
}

/** The pipeline with one passage of a job, or of a step of it, replaced. */
function changed([id, step], from, to) {
	const job = Raw.locate(id);
	const part = step ? Raw.step(job.body, step) : job.body;
	const body = once(job.body, part, once(part, from, to));
	return files.map((file) =>
		file.rel === job.file ? { ...file, text: once(file.text, job.body, body) } : file
	);
}

/** The line of a step that names it. */
const found = (body) => body.split('\n').find((text) => text.includes('name:'));

/** The pipeline with a step of a job moved right before another one. */
function moved(id, step, before) {
	const job = Raw.locate(id);
	const own = `${Raw.step(job.body, step)}\n`;
	const next = Raw.step(job.body, before);
	const body = once(once(job.body, own, ''), next, `${own}${next}`);
	return files.map((file) =>
		file.rel === job.file ? { ...file, text: once(file.text, job.body, body) } : file
	);
}

const refuses = (title, rows) =>
	test(title, () => {
		for (const [message, where, from, to] of rows)
			assert.throws(() => Full.validateRaw(changed(where, from, to)), refused(message), message);
	});

const TOML = 'Check hotstring TOML files are sorted and formatted';
const PRODUCER = 'Build the clean native source asset';
const SEAL = 'Seal the clean native source build for its receiving cell';
const ADMISSION = 'Receive and admit the clean native source asset from its build cell';
const MODEL = 'Receive actual native model create, pull, inference and retirement';
const SELECTED = 'Receive selected-release shell corpus and native guardian cancellation';
const RECORD = 'Record mandatory package evidence';
const UPLOAD = 'Upload mandatory package evidence';

refuses('a job that may be skipped, or may fail, is refused', [
	[
		'macos full job condition',
		['macos'],
		"if: needs.validate.outputs.lane_macos == 'true'",
		'if: false'
	],
	[
		'common-build full job condition',
		['common-build'],
		'    runs-on:',
		'    if: false\n    runs-on:'
	],
	[
		'common-build job failure must remain fatal',
		['common-build'],
		'    runs-on:',
		'    continue-on-error: true\n    runs-on:'
	]
]);

refuses('a mandatory step that may be skipped, or may fail, is refused', [
	...[RECORD, UPLOAD].flatMap((name) =>
		[
			['if: false', 'full step condition'],
			['continue-on-error: true', 'failure must remain fatal']
		].map(([line, label]) => [
			`package-linux/${name} ${label}`,
			['package-linux', name],
			`- name: ${name}`,
			`- name: ${name}\n        ${line}`
		])
	),
	[
		`e2e-hs/${SELECTED} full step condition`,
		['e2e-hs', SELECTED],
		"env.MACOS_STAGE_SCENARIO != 'xctest'",
		"env.MACOS_STAGE_SCENARIO == 'xctest'"
	]
]);

refuses('the TOML check keeps its identity and its command', [
	['mandatory TOML step identity', ['shared-validation', TOML], 'id: hotstrings-format', 'id: x'],
	['mandatory TOML check command', ['shared-validation', TOML], ' --all --check', ' --all'],
	[
		'mandatory TOML check command',
		['shared-validation', TOML],
		/run: .*--all --check/.exec(Raw.job('shared-validation'))[0],
		/run: .*--all --check/
			.exec(Raw.job('shared-validation'))[0]
			.replace('run: ', 'run: |\n          ')
			.replace('--check', '--che\n          ck')
	]
]);

refuses('the native source build and its admission keep their ids and commands', [
	[
		'native producer exact build id',
		['e2e-ollama-build', PRODUCER],
		'id: ollama-native-producer',
		'id: x'
	],
	[
		'native producer unique build id',
		['e2e-ollama-build'],
		'id: stage-admission',
		'id: ollama-native-producer'
	],
	['native admission build id', ['e2e-hs', ADMISSION], 'id: ollama-native-build', 'id: x'],
	[
		'native admission exact command',
		['e2e-hs', ADMISSION],
		'managed-ollama-handoff.cjs receive',
		'managed-ollama-handoff.cjs admit'
	],
	[
		'native admission unique build id',
		['e2e-hs'],
		'id: stage-admission',
		'id: ollama-native-build'
	],
	['selected-release receiver exact shell', ['e2e-hs', SELECTED], 'shell: bash', 'shell: sh'],
	[
		'selected-release receiver exact command',
		['e2e-hs', SELECTED],
		'macos_release_stage_native_receiving.cjs \\',
		'macos_release_stage_native_receiving.cjs --dry \\'
	]
]);

test('the native source build comes before what receives it', () => {
	for (const [message, ...order] of [
		['native producer precedes its sealed handoff', 'e2e-ollama-build', SEAL, PRODUCER],
		['native admission precedes model receiving', 'e2e-hs', MODEL, ADMISSION]
	])
		assert.throws(() => Full.validateRaw(moved(...order)), refused(message));
});

test('a stage of the macOS lane that differs from its contract is refused', () => {
	const RECEIPT = 'Record actual stage role outcome';
	const LOT = 'Admit the authored unit lot';
	const PRIOR = 'Admit complete successful predecessor stage';
	const second = (id, name) => [
		[id],
		`- name: ${name}\n`,
		`- name: ${name}\n        run: true\n      - name: ${name}\n`
	];
	for (const [message, where, from, to] of [
		[/^Mac stage metadata differs\./, ['test-hs'], 'timeout-minutes: 360', 'timeout-minutes: 361'],
		[/unit x/, ['test-hs', LOT], 'select unit', 'select unit x'],
		[/^Unit keeps one actual receipt writer/, ...second('test-hs', RECEIPT)],
		[/'success'/, ['test-hs', RECEIPT], '${{ job.status }}', 'success'],
		[/^Integration keeps one actual receipt writer/, ...second('integration-hs', RECEIPT)],
		[/'success'/, ['integration-hs', RECEIPT], '${{ job.status }}', 'success'],
		...[
			['integration-hs', 'integration'],
			['e2e-hs', 'e2e'],
			['package-macos', 'build'],
			['launch', 'testbuild']
		].map(([id, prior]) => [
			new RegExp(`admit ${prior} x`),
			[id, PRIOR],
			`admit ${prior}`,
			`admit ${prior} x`
		]),
		[
			/^lease silence native exact source\/artifact owner/,
			['e2e-hs', 'Retain exact paired-process native receiving'],
			'retention-days: 7',
			'retention-days: 8'
		]
	])
		assert.throws(() => Full.validateRaw(changed(where, from, to)), {
			name: 'AssertionError',
			message
		});
	const later = { 'test-hs': LOT, 'e2e-hs': PRIOR };
	for (const [id, step] of Object.entries(later)) {
		const name = `- name: ${step}\n`;
		const pushed = changed([id], name, `- run: true\n      ${name}`);
		assert.throws(() => Full.validateRaw(pushed), {
			message: new RegExp(
				step === LOT ? '^Unit selects before products' : `^${id} admits before products`
			)
		});
	}
});

test('the silence control keeps its hosts, architectures and timeout', (t) => {
	const plans = require('../../ci/verdicts/macos-stage-roles.cjs');
	const { plan } = plans;
	t.mock.method(plans, 'plan', (...given) =>
		plan(...given).map((cell) =>
			cell.role === 'lease-silence-native' ? { ...cell, timeout_minutes: 21 } : cell
		)
	);
	assert.throws(() => Full.validateRaw(files), {
		message: /^lease silence exact host, architecture and timeout owner/
	});
});

refuses(
	'each lane is called with what the validation decided',
	['macos', 'windows', 'linux'].flatMap((lane) => [
		[`${lane} actual caller`, [lane], `/ci-${lane}.yml`, `/ci-${lane}s.yml`],
		...['release', 'prerelease', 'channel', 'tag', 'version'].map((key) => [
			`${lane} exact ${key} source binding`,
			[lane],
			`      ${key}: \${{ needs`,
			`      ${key}: \${{ inputs.x || needs`
		])
	])
);

test('a retired route cut over two lines is not one', () => {
	const [entry, ...others] = files;
	Full.validateRaw([{ ...entry, text: `${entry.text}\nx: --fast-\naction: 1\n` }, ...others]);
});

test('a step no run plays is refused, whether it is listed or not', () => {
	for (const condition of [false, 0, '', 'false', '${{ false }}', "'a.b' == 'c(d'", '1 == 2'])
		assert.equal(Full.neverRuns(condition), true, String(condition));
	for (const condition of [
		'false && always()',
		'${{ (github.x && false) }}',
		'${{ false && github.x }}',
		'a.b && false && c.d'
	])
		assert.equal(Full.neverRuns(condition), true, condition);
	for (const condition of [
		true,
		'true',
		'${{ true }}',
		'always()',
		'${{ !inputs.release }}',
		"github.ref == 'x'"
	])
		assert.equal(Full.neverRuns(condition), false, String(condition));
	for (const condition of ['inputs.x == false && always()', "needs['a'].result == 'success'"])
		assert.equal(Full.neverRuns(condition), false, condition);
	const [entry, ...others] = files;
	const [id, step] = files
		.filter(({ rel }) => rel === entry.rel)
		.flatMap(({ text, rel }) => Raw.jobsOfText(text, rel))
		.flatMap((job) => Raw.steps(job.body).map((found) => [job, found]))
		.find(([, found]) => found.name && Raw.stepField(found.body, 'if') === null);
	const line = found(step.body);
	const text = once(entry.text, step.body, step.body.replace(line, `${line}\n        if: false`));
	assert.throws(
		() => Full.validateRaw([{ ...entry, text }, ...others]),
		refused(`${entry.rel} ${id.id}/${step.name} never runs`)
	);
});

test('the lookups are given for an admitted pipeline only', () => {
	assert.throws(
		() => Full.fromFiles(changed(['common-build'], '    runs-on:', '    if: false\n    runs-on:')),
		refused('common-build full job condition')
	);
});

test('a job is taken out of its own file only', () => {
	const { file, body } = Raw.locate('validate');
	const twin = files.map((entry) =>
		entry.rel.endsWith('/ci-linux.yml') ? { ...entry, text: `${entry.text}\nx:\n${body}\n` } : entry
	);
	assert.notEqual(file, twin.find((entry) => entry.text.includes('\nx:\n')).rel);
	assert.equal(Full.fromFiles(twin).textWithout('validate').split(body).length, 2);
});
