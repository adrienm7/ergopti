'use strict';

/** Raw full-default controls; source models never qualify skipped native work. */
const assert = require('node:assert/strict');
const { asRun } = require('../ci/runner/paths-env.cjs');
const fs = require('node:fs');
const { expand: repoPath } = require('#paths');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const Full = require('./ci-full-default.cjs');
const Raw = require('./ci-pipeline.cjs');
const macRole = require('./fixtures/macos-stage-source.cjs');
const Publication = require('../ci/release/publication-plan.cjs');
const source = Raw.files();
const MAC = repoPath('{github.workflows}/ci-macos.yml');
const ENTRY = repoPath('{github.workflows}/ci.yml');
let passed = 0;
function check(name, fn) {
	fn();
	passed++;
}
function changed(rel, before, after) {
	return source.map((entry) => {
		if (entry.rel !== rel) return { ...entry };
		assert.equal(entry.text.split(before).length, 2, `one genuine mutation seam: ${before}`);
		return { ...entry, text: entry.text.replace(before, () => after) };
	});
}
function assertNativeHTTPClockWorkflow(workflow, expected) {
	const job = workflow.jobs['e2e-hs'];
	assert.ok(job && Array.isArray(job.steps), 'Actual managed native clock owner must exist.');
	const owners = job.steps.filter(
		(step) => step.name === 'Receive actual independent managed HTTP native clients'
	);
	assert.equal(owners.length, 1, 'Actual independent client must have one source-owned step.');
	assert.equal(
		job.steps.filter((step) => step.name === 'Retain independent native HTTP clock receiving')
			.length,
		1,
		'Clock artifact transport must have one source-owned step.'
	);
	const index = job.steps.indexOf(owners[0]);
	assert.deepEqual(
		job.steps.slice(index, index + 2),
		expected.jobs['managed-ollama-native'].steps.map((step) =>
			macRole.metadata(
				{
					...step,
					if: macRole.condition('managed-ollama-native', step.if),
					env: {
						GOTOOLCHAIN: 'local',
						ERGOPTI_RELEASE: "${{ inputs.release && 'true' || 'false' }}",
						ERGOPTI_RELEASE_TAG: '${{ inputs.tag }}',
						ERGOPTI_RELEASE_VERSION: '${{ inputs.version }}',
						ERGOPTI_RELEASE_CHANNEL: '${{ inputs.channel }}',
						ERGOPTI_OLLAMA_EXPECTED_ARCHITECTURE: '${{ matrix.architecture }}'
					}
				},
				'managed-ollama-native'
			)
		),
		'Actual two clock steps must equal the fixed reviewed producer input.'
	);
	assert.equal(
		job.steps.filter((step) => step.id === 'native_http_clock').length,
		1,
		'Clock output authority must have one unique step ID.'
	);
	const packages = workflow.jobs['e2e-hs'].steps.filter(
		(step) => step.name === 'Receive actual managed HTTP native clients'
	);
	assert.deepEqual(
		packages,
		[
			{
				name: 'Receive actual managed HTTP native clients',
				if: macRole.condition('launcher-native'),
				run: repoPath(
					'set -euo pipefail\nstatus=0\n"$ERGOPTI_NATIVE_HTTP_PYTHON" {tools}/diagnostics/macos/processes/tests/macos_owned_process_native_test.py || status=1\n"$ERGOPTI_NATIVE_HTTP_PYTHON" {ergoptia.macos}/tests/support/core/native_http_receiving_test.py --client-only || status=1\n"$ERGOPTI_NATIVE_HTTP_PYTHON" {ergoptia.macos}/tests/support/core/native_http_wire_client_receiving.py || status=1\nexit "$status"\n'
				),
				'timeout-minutes': 5
			}
		],
		'Package original three mandatory controls must stay exact.'
	);
}
function receiveClockWorkflow(files) {
	const YAML = require('yaml');
	const actual = files.find((entry) => entry.rel === MAC);
	assert.ok(actual, 'Actual macOS workflow source must be present.');
	const expected = YAML.parse(
		readSpelled(`${Raw.ROOT}/${repoPath('{tools.test}')}/fixtures/native_http_clock_workflow.yml`)
	);
	assertNativeHTTPClockWorkflow(YAML.parse(actual.text), expected);
}
check('actual independent clock wiring equals the fixed producer and the package controls', () => {
	receiveClockWorkflow(source);
});
for (const [name, before, after] of [
	[
		'clock upload absence',
		'      - name: Retain independent native HTTP clock receiving\n',
		'      - name: Omitted independent native HTTP clock receiving\n'
	],
	[
		'clock output authority identity',
		'        id: native_http_clock\n',
		'        id: foreign_native_http_clock\n'
	],
	[
		'clock artifact without its step must remain skipped',
		"        if: ${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'managed-ollama-native' && (always() && steps.native_http_clock.outputs.clock_expected == 'true') }}\n",
		'        if: always()\n'
	],
	[
		'clock exact five-minute command cap',
		'        timeout-minutes: 5\n      - name: Retain independent native HTTP clock receiving\n',
		'        timeout-minutes: 6\n      - name: Retain independent native HTTP clock receiving\n'
	],
	[
		'clock artifact attempt binding',
		'          name: native-http-clock-${{ env.MACOS_STAGE_ARCHITECTURE }}-${{ github.run_id }}-${{ github.run_attempt }}\n',
		'          name: native-http-clock-${{ env.MACOS_STAGE_ARCHITECTURE }}-${{ github.run_id }}\n'
	],
	[
		'clock capture status remains independently fatal',
		'          for code in "${owned_status[@]}" "${public_status[@]}" "${client_status[@]}"; do\n',
		'          for code in "${owned_status[0]}" "${public_status[0]}" "${client_status[0]}"; do\n'
	],
	[
		'clock source-after judge cannot be omitted',
		repoPath('          node {tools.ci}/verdicts/native_http_clock_evidence.cjs judge '),
		'          true omitted_clock_judge '
	],
	[
		'Package keeps its owned-process command',
		repoPath(
			"      - name: Receive actual managed HTTP native clients\n        if: ${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}\n        run: |\n          set -euo pipefail\n          status=0\n          \"$ERGOPTI_NATIVE_HTTP_PYTHON\" {tools}/diagnostics/macos/processes/tests/macos_owned_process_native_test.py || status=1\n"
		),
		"      - name: Receive actual managed HTTP native clients\n        if: ${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launcher-native' }}\n        run: |\n          set -euo pipefail\n          status=0\n          true omitted_package_owned_process\n"
	]
]) {
	check(name + ' is refused by actual live equality', () => {
		assert.throws(() => receiveClockWorkflow(changed(MAC, before, after)), /clock|Clock|Package/);
	});
}
check('raw loader and full view retain every exact source byte', () => {
	const view = Full.fromFiles(source);
	assert.deepEqual(view.rawFiles(), source);
	for (const entry of source) {
		// Every byte of the file, plus the steps of each local composite action
		// it runs, inlined after the step that calls it.
		const disk = asRun(fs.readFileSync(`${Raw.ROOT}/${entry.rel}`, 'utf8'));
		assert.equal(
			entry.text,
			Raw.inlineActions(disk, entry.rel, (rel) =>
				asRun(fs.readFileSync(`${Raw.ROOT}/${rel}`, 'utf8'))
			)
		);
		assert.equal(entry.text === disk, !/uses: \.\/\.github\/actions\//.test(disk));
		assert.equal(view.file(entry.rel), entry.text);
	}
	assert.equal(
		view.text(),
		view
			.files()
			.map((entry) => entry.text)
			.join('\n')
	);
	assert.deepEqual(view.calls(), Raw.calls());
	assert.equal(Raw.field(Raw.job('core'), 'if'), null);
	assert.equal(Raw.field(Raw.job('shared-validation'), 'if'), null);
	assert.equal(
		Raw.field(Raw.job('e2e-hs'), 'if'),
		require('./fixtures/macos-stage-source.cjs').E2E_CONDITION
	);
});
check('mandatory default predicates are the actual workflow predicates', () => {
	assert.equal(Full.field(Full.job('core'), 'if'), null);
	assert.equal(Full.field(Full.job('shared-validation'), 'if'), null);
	assert.equal(
		Full.field(Full.job('e2e-hs'), 'if'),
		require('./fixtures/macos-stage-source.cjs').E2E_CONDITION
	);
	assert.equal(
		Full.field(Full.job('release'), 'if'),
		"github.event_name == 'push' && needs.publication-plan.outputs.release == 'true'"
	);
	assert.equal(
		Full.stepField(
			Full.step(
				Full.job('e2e-hs'),
				'Qualify actual SDK accepted-owner and deadline XCTest controls'
			),
			'if'
		),
		macRole.condition('managed-ollama-native', "${{ matrix.scenario != 'runtime' }}")
	);
	assert.equal(
		Full.stepField(
			Full.step(Full.job('e2e-hs'), 'Qualify actual native PAC and WPAD XCTest controls'),
			'if'
		),
		macRole.condition(
			'managed-ollama-native',
			"${{ !cancelled() && matrix.scenario != 'runtime' }}"
		)
	);
});
check('Common TOML receiving retains its owned step, identity and check command', () => {
	const rel = repoPath('{github.workflows}/ci-common.yml');
	const original = source.find((entry) => entry.rel === rel);
	const job = Raw.jobsOfText(original.text, rel).find((entry) => entry.id === 'shared-validation');
	const step = Raw.step(job.body, 'Check hotstring TOML files are sorted and formatted');
	for (const mutant of [
		'',
		step.replace('id: hotstrings-format', 'id: foreign-format'),
		step.replace('--hotstrings --all --check', '--hotstrings --all')
	]) {
		assert.notEqual(mutant, step, 'each TOML control changes the actual registered step');
		assert.throws(() => Full.fromFiles(changed(rel, step, mutant)));
	}
});
check('Unit refuses withdrawn, deferred, foreign or late human-lot selection', () => {
	const original = source.find((entry) => entry.rel === MAC);
	const job = Raw.jobsOfText(original.text, MAC).find((entry) => entry.id === 'test-hs');
	const step = Raw.step(job.body, 'Admit the authored unit lot');
	for (const mutant of [
		'',
		step + '\n' + step,
		step.replace('select unit', 'select e2e'),
		step.replace('id: stage-selection', 'id: foreign-selection'),
		step.replace('id: stage-selection', 'id: stage-selection\n        if: false'),
		step.replace('id: stage-selection', 'id: stage-selection\n        continue-on-error: true'),
		'      - run: echo premature product work\n' + step
	]) {
		assert.notEqual(mutant, step, 'each Unit selection control changes the actual step');
		assert.throws(() => Full.fromFiles(changed(MAC, step, mutant)));
	}
	const record = Raw.step(job.body, 'Record actual stage role outcome');
	const foreign = record.replace('steps.stage-selection.outputs.cell', 'matrix.lot');
	assert.notEqual(foreign, record);
	assert.throws(() => Full.fromFiles(changed(MAC, record, foreign)));
});
for (const [id, prior, predecessor, output] of [
	['integration-hs', 'integration', null, null],
	['e2e-hs', 'e2e', 'integration-hs', 'e2e'],
	['package-macos', 'build', null, null],
	['launch', 'testbuild', 'package-macos', 'testbuild']
]) {
	check(`${id} preserves the genuine receiver admission before products`, () => {
		const original = source.find((entry) => entry.rel === MAC);
		const job = Raw.jobsOfText(original.text, MAC).find((entry) => entry.id === id);
		const step = Raw.step(job.body, 'Admit complete successful predecessor stage');
		for (const mutant of [
			'',
			step + '\n' + step,
			step.replace(`admit ${prior}`, 'admit foreign'),
			step.replace('${{ toJSON(needs) }}', '${{ toJSON(github) }}'),
			step.replace('id: stage-admission', 'id: stage-admission\n        if: false'),
			step.replace('id: stage-admission', 'id: stage-admission\n        continue-on-error: true'),
			'      - run: echo premature product work\n' + step
		]) {
			assert.notEqual(mutant, step, 'each predecessor control changes the actual step');
			assert.throws(() => Full.fromFiles(changed(MAC, step, mutant)));
		}
		if (predecessor) {
			const binding = `      MACOS_STAGE_METADATA: \${{ needs.${predecessor}.outputs.${output}_metadata }}`;
			for (const replacement of [
				'',
				binding.replace(predecessor, 'foreign'),
				binding.replace(`${output}_metadata`, `${output}_matrix`),
				binding.replace(' }}', '[matrix.lot] }}')
			]) {
				const mutant = job.body.replace(binding, replacement);
				assert.notEqual(mutant, job.body, 'the whole-map binding mutation is effective');
				assert.throws(() => Full.fromFiles(changed(MAC, job.body, mutant)));
			}
		}
	});
}
for (const entry of source) {
	for (const [name, fragment] of [
		['public input', '      fast_prerelease: true\n'],
		['environment authority', '  ERGOPTI_FAST_PRERELEASE: true\n'],
		[
			'selector',
			repoPath('        run: node {tools.ci}/dev-release-qualification.cjs --fast-action select\n')
		],
		[
			'admission',
			repoPath('        run: node {tools.ci}/dev-release-qualification.cjs --fast-action admit\n')
		],
		[
			'receipt',
			repoPath(
				'        run: node {tools.ci}/dev-release-qualification.cjs --fast-action receipt --lane macos\n'
			)
		]
	])
		check(`${entry.rel} refuses retired ${name}`, () => {
			const mutated = source.map((file) =>
				file.rel === entry.rel ? { ...file, text: file.text + fragment } : { ...file }
			);
			assert.throws(() => Full.fromFiles(mutated), /retired fast route/);
		});
	for (const job of Raw.jobsOfText(entry.text, entry.rel)) {
		check(`${job.id} cannot acquire a skipping predicate`, () => {
			const condition = Raw.field(job.body, 'if');
			const body =
				condition === null
					? '    if: false\n' + job.body
					: job.body.replace(`    if: ${condition}\n`, '    if: false\n');
			assert.notEqual(body, job.body);
			assert.throws(() => Full.fromFiles(changed(entry.rel, job.body, body)), /full job condition/);
		});
		// The Apple silicon jobs are forgiven already, by a verdict that judges them:
		// losing that would let a Mac GitHub does not have fail the run.
		check(`${job.id} cannot change whether its failure is forgiven`, () => {
			const bare = job.body.replace(/^ {4}continue-on-error: .*\n/m, '');
			const forgiven = bare === job.body ? '    continue-on-error: true\n' + bare : bare;
			assert.throws(
				() => Full.fromFiles(changed(entry.rel, job.body, forgiven)),
				/failure must remain fatal/
			);
		});
	}
}
for (const [name, files] of [
	['duplicate workflow', [...source, { ...source[0] }]],
	['missing workflow', source.slice(1)],
	[
		'foreign workflow',
		source.map((entry, index) => (index === 0 ? { ...entry, rel: 'foreign.yml' } : { ...entry }))
	]
])
	check(`refuse ${name}`, () => assert.throws(() => Full.fromFiles(files)));
for (const lane of ['macos', 'windows', 'linux']) {
	const job = Raw.jobsOfText(source.find((entry) => entry.rel === ENTRY).text, ENTRY).find(
		(entry) => entry.id === lane
	);
	check(`${lane} cannot substitute a foreign caller`, () => {
		const body = job.body.replace(
			`uses: ./${repoPath('{github.workflows}')}/ci-${lane}.yml`,
			'uses: foreign/workflow@main'
		);
		assert.notEqual(body, job.body);
		assert.throws(() => Full.fromFiles(changed(ENTRY, job.body, body)), /actual caller/);
	});
	for (const key of ['release', 'prerelease', 'channel', 'tag', 'version'])
		check(`${lane} retains source-bound ${key}`, () => {
			const expression =
				key === 'release'
					? "needs.validate.outputs.release == 'true'"
					: `needs.validate.outputs.${key}`;
			const body = job.body.replace(
				`      ${key}: \${{ ${expression} }}\n`,
				`      ${key}: true\n`
			);
			assert.notEqual(body, job.body);
			assert.throws(() => Full.fromFiles(changed(ENTRY, job.body, body)), /source binding/);
		});
}
for (const [rel, id, name] of [
	[
		repoPath('{github.workflows}/ci-common.yml'),
		'shared-validation',
		'Check hotstring TOML files are sorted and formatted'
	],
	[
		repoPath('{github.workflows}/ci-common.yml'),
		'common-build',
		'Build and seal production site — ${{ matrix.lot }}'
	],
	[
		repoPath('{github.workflows}/ci-common.yml'),
		'common-testbuild',
		'Test received production site — ${{ matrix.lot }}'
	],
	[MAC, 'e2e-hs', 'Qualify actual selected number-row Carbon XCTest controls'],
	[MAC, 'e2e-hs', 'Retain selected number-row Carbon XCTest diagnostics'],
	[MAC, 'e2e-hs', 'Qualify native input-source and launcher XCTest controls'],
	[MAC, 'e2e-hs', 'Retain native input-source and launcher XCTest diagnostics'],
	[MAC, 'e2e-hs', 'Observe the actual no-prompt SDK permission API independently'],
	[MAC, 'e2e-hs', 'Qualify actual SDK accepted-owner and deadline XCTest controls'],
	[MAC, 'e2e-hs', 'Qualify actual native PAC and WPAD XCTest controls'],
	[MAC, 'macos-ok', 'Verify mandatory jobs and launch scenarios'],
	[
		repoPath('{github.workflows}/ci-windows.yml'),
		'windows-ok',
		'Verify mandatory jobs and launch scenarios'
	],
	[
		repoPath('{github.workflows}/ci-linux.yml'),
		'linux-ok',
		'Assert all mandatory subjects ran and passed'
	]
]) {
	const job = Raw.jobsOfText(source.find((entry) => entry.rel === rel).text, rel).find(
		(entry) => entry.id === id
	);
	const step = Raw.step(job.body, name);
	check(`${id}/${name} cannot skip`, () => {
		const condition = Raw.stepField(step, 'if');
		const body =
			condition === null
				? step.replace(`      - name: ${name}\n`, `      - name: ${name}\n        if: false\n`)
				: step.replace(`        if: ${condition}\n`, '        if: false\n');
		assert.notEqual(body, step);
		assert.throws(() => Full.fromFiles(changed(rel, step, body)), /full step condition/);
	});
	check(`${id}/${name} cannot forgive failure`, () => {
		const body = step.replace(
			`      - name: ${name}\n`,
			`      - name: ${name}\n        continue-on-error: true\n`
		);
		assert.notEqual(body, step);
		assert.throws(() => Full.fromFiles(changed(rel, step, body)), /failure must remain fatal/);
	});
}
check(
	'actual no-prompt SDK observation keeps its full default condition and cannot disappear',
	() => {
		const name = 'Observe the actual no-prompt SDK permission API independently';
		const job = Raw.jobsOfText(source.find((entry) => entry.rel === MAC).text, MAC).find(
			(entry) => entry.id === 'e2e-hs'
		);
		const body = Raw.step(job.body, name);
		assert.equal(
			Full.stepField(Full.step(Full.job('e2e-hs'), name), 'if'),
			macRole.condition('item36-native', '${{ !cancelled() }}')
		);
		assert.ok(
			body.includes('sdk_permission_xctest_evidence.cjs judge'),
			'actual SDK observation is judged'
		);
		assert.throws(() => Full.fromFiles(changed(MAC, body, '')), {
			message: `[ci-pipeline] no step named '${name}' in this job`
		});
	}
);
check('unknown step conditions stay visible to existing mandatory guards', () => {
	const name = 'Admit the canonical native toolchain and public inputs';
	const before = Raw.step(Raw.job('e2e-hs'), name);
	const after = before.replace(
		'        if: ' + macRole.condition('managed-ollama-native'),
		'        if: false'
	);
	assert.notEqual(after, before);
	const view = Full.fromFiles(changed(MAC, before, after));
	assert.equal(view.stepField(view.step(view.job('e2e-hs'), name), 'if'), 'false');
});
check('release keeps real full predicates and implicit successful dependency admission', () => {
	const expression = Raw.field(Raw.job('release'), 'if');
	assert.equal(
		expression,
		"github.event_name == 'push' && needs.publication-plan.outputs.release == 'true'"
	);
	const evaluate = new Function(
		'needs',
		'github',
		'return (' + expression.replaceAll('needs.publication-plan', "needs['publication-plan']") + ');'
	);
	// The preflight runs in ci-release.yml; ci.yml's publication caller owns
	// its lane needs and its always-run predicate.
	const preflight = Raw.job('publication-plan');
	const publication = Raw.job('publication');
	assert.equal(Raw.field(preflight, 'if'), null);
	assert.deepEqual(Raw.needsOf(preflight), []);
	assert.equal(Raw.field(publication, 'if'), 'always() && !cancelled()');
	assert.deepEqual(Raw.needsOf(publication), ['macos', 'windows', 'linux', 'core', 'complete']);
	assert.equal(Raw.field(publication, 'uses'), repoPath('./{github.workflows}/ci-release.yml'));
	assert.deepEqual(Raw.needsOf(Raw.job('release')), [
		'publication-plan',
		'promo-film',
		'android-apk',
		'macos-update'
	]);
	const names = ['validate', 'core', 'macos', 'windows', 'linux', 'complete'];
	let cases = 0;
	for (const failure of names)
		for (const status of ['success', 'failure', 'cancelled', 'skipped', 'unknown', null])
			for (const event of ['push', 'workflow_dispatch'])
				for (const release of ['true', 'false'])
					for (const cancelled of [false, true]) {
						const jobs = Object.fromEntries(
							names.map((name) => [name, { result: name === failure ? status : 'success' }])
						);
						const env = {
							GITHUB_REPOSITORY: 'Test/ergopti',
							GITHUB_SHA: 'a'.repeat(40),
							GITHUB_RUN_ID: '123',
							GITHUB_RUN_ATTEMPT: '1',
							GITHUB_EVENT_NAME: event,
							GITHUB_REF: 'refs/heads/dev',
							CI_OS_SELECTION: 'all',
							CI_PLAN_RELEASE: release,
							CI_PLAN_CHANNEL: 'dev',
							CI_PLAN_LINUX_BUNDLE: 'ergopti-linux.tar.gz',
							...require('./fixtures/full-run-plan.cjs'),
							CI_PLAN_VERSION: release === 'true' ? '0.0.0-dev.200' : '',
							CI_PLAN_TAG: release === 'true' ? 'v0.0.0-dev.200' : '',
							CI_PLAN_TITLE: release === 'true' ? 'Ergopti v0.0.0-dev.200' : '',
							CI_PLAN_PRERELEASE: release === 'true' ? 'true' : ''
						};
						let admission = { result: cancelled ? 'cancelled' : 'failure', outputs: {} };
						if (!cancelled) {
							try {
								// A failed Validate cannot produce its terminal retained artifact.
								const record =
									jobs.validate.result === 'success' ? Publication.create(env) : undefined;
								const lanes = Object.fromEntries(names.slice(1).map((name) => [name, jobs[name]]));
								admission = { result: 'success', outputs: Publication.receive(record, env, lanes) };
							} catch (error) {
								assert.ok(error instanceof Error);
							}
						}
						assert.equal(
							admission.result === 'success' &&
								evaluate({ 'publication-plan': admission }, { event_name: event }),
							!cancelled &&
								event === 'push' &&
								release === 'true' &&
								names.every((name) => jobs[name].result === 'success')
						);
						cases++;
					}
	assert.equal(cases, 288);
});
check('a released Linux package keeps the strict chain and no manual receiving allowance', () => {
	const seam = require('./fixtures/lane-start-conditions.cjs')['package-linux'];
	assert.equal(Raw.field(Raw.job('package-linux'), 'if'), seam);
	const LINUX = repoPath('{github.workflows}/ci-linux.yml');
	for (const condition of [
		'${{ !cancelled() }}',
		"${{ !cancelled() && (needs.e2e-linux.result == 'success' || github.event_name == 'workflow_dispatch') }}",
		'always()'
	])
		assert.throws(() => Full.fromFiles(changed(LINUX, seam, condition)), undefined, condition);
});
// The same closed manual receiver now owns two real matrix cells in E2E.
{
	const sourceMac = source.find((entry) => entry.rel === MAC).text;
	const job = Raw.jobsOfText(sourceMac, MAC).find((job) => job.id === 'e2e-hs');
	const lease = macRole.selected(job.body, 'lease-silence-native');
	const first = lease[0].body;
	const command = Raw.step(job.body, 'Execute the actual paired native silence control');
	const parser = Raw.step(job.body, 'Receive closed lease silence transcript controls');
	const retained = Raw.step(job.body, 'Retain exact paired-process native receiving');
	for (const [label, before, after] of [
		['role absent', first, ''],
		['role duplicate', first, first + '\n' + first],
		['role coupled', '    needs:\n      - test-hs\n', '    needs:\n      - package-macos\n'],
		['role forgiven', '  e2e-hs:\n', '  e2e-hs:\n    continue-on-error: true\n'],
		['release output', '  e2e-hs:\n', '  e2e-hs:\n    outputs:\n      assets: fake\n'],
		['secret inherited', '  e2e-hs:\n', '  e2e-hs:\n    secrets: inherit\n'],
		[
			'automatic/release admission',
			first,
			first.replace(macRole.condition('lease-silence-native'), 'always()')
		],
		[
			'ARM host authority wrong',
			job.body,
			job.body.replace(
				'runs-on: ${{ fromJSON(needs.integration-hs.outputs.e2e_metadata)[matrix.lot].runner }}',
				'runs-on: ubuntu-latest'
			)
		],
		[
			'Intel plan absent',
			job.body,
			job.body.replace('needs.integration-hs.outputs.e2e_matrix', 'inputs.foreign')
		],
		[
			'source runner wrong',
			command,
			command.replace('run_lease_silence_native.sh', 'foreign_native.sh')
		],
		[
			'closed parser control omitted',
			parser,
			parser.replace(
				repoPath('node {tools.test}/test-lease-silence-xctest-evidence.cjs'),
				'echo omitted'
			)
		],
		[
			'artifact missing status',
			retained,
			retained.replace('            ${{ runner.temp }}/lease-silence-native/swift-status.txt\n', '')
		],
		[
			'artifact missing forbidden',
			retained,
			retained.replace('if-no-files-found: error', 'if-no-files-found: ignore')
		],
		[
			'native budget widened',
			job.body,
			job.body.replace(
				'timeout-minutes: ${{ fromJSON(needs.integration-hs.outputs.e2e_metadata)[matrix.lot].timeout_minutes }}',
				'timeout-minutes: 360'
			)
		]
	])
		check('lease silence: ' + label, () => {
			assert.notEqual(after, before, 'one real source mutation');
			assert.throws(() => Full.fromFiles(changed(MAC, before, after)));
		});
}

check('the dispatch-only Item36 cohort runs whole', () => {
	const entry = source.find((file) => file.rel === MAC);
	const item = Raw.jobsOfText(entry.text, MAC).find((job) => job.id === 'e2e-hs');
	assert.equal(
		Raw.stepField(
			Raw.step(item.body, 'Qualify scoped item 36 native archive XCTest controls'),
			'if'
		),
		macRole.condition('item36-native')
	);
	const itemCode = Raw.runOf(
		Raw.step(item.body, 'Qualify scoped item 36 native archive XCTest controls')
	).join('\n');
	assert.equal(itemCode.includes('--skip'), false);
	assert.ok(
		itemCode.includes("SparkleArchiveUpdateAcceptanceTests|HomebrewArchiveAcceptanceTests'")
	);
	assert.equal(itemCode.includes('HomebrewAutomationConsent'), false);
});

console.log(
	`PASS: raw full-default and retired-route source controls=${passed}; native execution UNRUN.`
);
