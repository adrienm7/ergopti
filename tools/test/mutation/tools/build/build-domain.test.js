// tools/test/mutation/tools/build/build-domain.test.js

/**
 * ==============================================================================
 * MODULE: Domain Build Pipeline Mutation Suite
 * DESCRIPTION:
 * Runs {tools.build}/build-domain.cjs with a fake child_process and filesystem:
 * every step's command, the drift and existence checks, and the exact report
 * and exit code. No script is ever spawned.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import products from '../../../../lib/product/products.cjs';
import { load } from './lib/load-module.js';

const ROOT = repoPaths.REPO_ROOT;
const ENV = { MARK: 'generator' };

const STEPS = [
	['build:manifest', 'build:manifest — generate features_manifest.{ahk,lua}'],
	['codegen:terminators', 'codegen:terminators — regenerate terminators.{ahk,lua}'],
	['codegen:prompt-builder:ahk', 'codegen:prompt-builder:ahk — regenerate prompt_builder.ahk'],
	[
		'codegen:feature-requirements',
		'codegen:feature-requirements — regenerate the feature requirements table'
	],
	[
		'codegen:llm-profiles-data:ahk',
		'codegen:llm-profiles-data:ahk — regenerate llm_profiles_data.ahk'
	],
	['codegen:keycode-data:js', 'codegen:keycode-data:js — regenerate keycode_data.js (DC-1)'],
	['build:menu', 'build:menu — emit menu_manifest.json from menu.toml [menu.*]'],
	['test:manifest-parity', 'test:manifest-parity — AHK ↔ HS codegen equivalence'],
	[
		'test:llm-legacy-basic-prompt-single-source',
		'test:llm-legacy-basic-prompt-single-source — legacy/basic-prompt parity'
	],
	['test:keycode-data-js-parity', 'test:keycode-data-js-parity — DC-1 parity'],
	['test:port-compliance', 'test:port-compliance — 13 port adapter contracts'],
	['test:config-schema', 'test:config-schema — config_template.toml vs config.schema.json'],
	['test:feature-read-sites', 'test:feature-read-sites — AHK Features[...] reads ⊆ manifest'],
	['linux', 'build:linux — assemble driver bundle + integrity check']
];

const SHARED = repoPaths.rel('ergoptia.shared');
const WINDOWS = repoPaths.rel('ergoptia.windows');
const MACOS = repoPaths.rel('ergoptia.macos');
const LINUX = repoPaths.rel('ergoptia.linux');
const GENERATED = [
	`${SHARED}/_generated/config_template.toml`,
	`${WINDOWS}/_generated/features_manifest.ahk`,
	`${WINDOWS}/_generated/config_template.toml`,
	`${MACOS}/_generated/features_manifest.lua`,
	`${MACOS}/_generated/config_template.toml`,
	`${LINUX}/_generated/config_template.toml`,
	`${WINDOWS}/_generated/terminators.ahk`,
	`${SHARED}/layouts/engine/layers/terminators_catalogue.lua`,
	`${WINDOWS}/_generated/prompt_builder.ahk`,
	repoPaths.rel('ergoptia.docs', 'design/feature-requirements.md'),
	`${WINDOWS}/_generated/llm_profiles_data.ahk`,
	repoPaths.rel('lab.ui', 'metrics_typing/_generated/keycode_data.js'),
	`${SHARED}/menu/data/menu_manifest.json`,
	`${SHARED}/menu/data/startup_tray_projection.ahk`
];

/**
 * Runs the pipeline.
 * @param {object} [behaviour] step: id to result; drift: files git reports;
 *   missing: files absent; gitThrows: whether git cannot run.
 * @returns {{out: string[], exit: number, calls: Array, checked: string[]}} What happened.
 */
function run({ step = {}, drift = [], missing = [], gitThrows = false } = {}) {
	const calls = [];
	const checked = [];
	const spawnSync = (command, args, options) => {
		calls.push([command, args, options]);
		if (command === 'git') {
			if (gitThrows) throw new Error('no git');
			return { status: drift.includes(args[3].split(path.sep).join('/')) ? 1 : 0 };
		}
		const id = command === 'npm' ? args[2] : 'linux';
		const result = step[id] ?? { status: 0 };
		if (result.throws) throw new Error(result.throws);
		return result;
	};
	const tool = load('build-domain.cjs', {
		modules: {
			child_process: { spawnSync, execSync: () => assert.fail('execSync') },
			fs: {
				existsSync: (file) => {
					checked.push(file);
					return !missing.some((m) => file === path.resolve(ROOT, m));
				}
			},
			'./run-generator.cjs': { generatorEnvironment: () => ENV },
			'../lib/host/git-bash.cjs': { bashExecutable: () => '/fake/bash' }
		}
	});
	return { out: tool.out, exit: tool.exit, calls, checked };
}

const HEAD = [`\n${products.name('layout', 'display_plus')} Domain Build Pipeline`, '='.repeat(50)];
const passed = (count) => STEPS.slice(0, count).map(([, name]) => `  ✓  ${name}`);
const total = (pass, fail) => [
	'',
	`Total: ${pass + fail} step(s) — ${pass} passed, ${fail} failed`,
	''
];
const DRIFT_HEAD = ['', 'Drift detection', '-'.repeat(50)];

test('a clean run passes every step and the drift check, in order', () => {
	const result = run();
	assert.deepEqual(result.out, [
		...HEAD,
		...passed(14),
		...DRIFT_HEAD,
		`  ✓  drift-check — all generated files match HEAD (${GENERATED.length} file(s))`,
		...total(15, 0)
	]);
	assert.equal(result.exit, 0);
});

test('each step spawns its npm script, the last one the Linux build', () => {
	const { calls } = run();
	assert.deepEqual(
		calls.slice(0, 13),
		STEPS.slice(0, 13).map(([script]) => [
			'npm',
			['run', '--silent', script],
			{ cwd: ROOT, env: ENV, encoding: 'utf8', shell: true }
		])
	);
	assert.deepEqual(calls[13], [
		process.execPath,
		[
			repoPaths.abs('tools.build', 'while-progressing.cjs'),
			`--folder=${path.join(ROOT, 'build', 'linux')}`,
			'--',
			'/fake/bash',
			repoPaths.rel('tools.build', 'build-linux-driver.sh'),
			'--skip-smoke'
		],
		{ cwd: ROOT, encoding: 'utf8' }
	]);
});

test('every declared output is checked on disk then diffed against HEAD', () => {
	const { calls, checked } = run();
	assert.deepEqual(
		checked,
		GENERATED.map((file) => path.resolve(ROOT, file))
	);
	assert.deepEqual(
		calls.slice(14),
		GENERATED.map((file) => [
			'git',
			['diff', '--exit-code', '--', path.normalize(file)],
			{ cwd: ROOT, encoding: 'utf8' }
		])
	);
});

test('drifted files fail the run and are listed', () => {
	const drift = [GENERATED[0], GENERATED[13]];
	const result = run({ drift });
	assert.deepEqual(result.out.slice(HEAD.length + 14 + 3), [
		'  ✗  drift-check — 2 generated file(s) differ from HEAD:',
		...drift.map((file) => `       - ${path.normalize(file)}`),
		'       Run "npm run build:manifest" and commit the updated files.',
		...total(14, 1)
	]);
	assert.equal(result.exit, 1);
});

test('a declared output missing on disk fails before any diff', () => {
	const missing = [GENERATED[2], GENERATED[5]];
	const result = run({ missing });
	assert.deepEqual(result.out.slice(HEAD.length + 14 + 3), [
		'  ✗  drift-check — 2 declared generated file(s) missing on disk (phantom drift-gate entries):',
		...missing.map((file) => `       - ${file}`),
		'       Every PIPELINE[].generated path must be produced by its step — remove the phantom entry or fix the generator.',
		...total(14, 1)
	]);
	assert.equal(result.exit, 1);
	assert.equal(result.calls.length, 14);
});

test('a git that cannot run is skipped silently', () => {
	const result = run({ gitThrows: true });
	assert.equal(result.exit, 0);
	assert.ok(result.out.includes(`  ✓  drift-check — all generated files match HEAD (14 file(s))`));
});

/**
 * The report of a run whose step fails.
 * @param {number} index Step index.
 * @param {object} result spawnSync result.
 * @returns {string[]} The indented detail lines.
 */
function failure(index, result) {
	const [id, name] = STEPS[index];
	const run_ = run({ step: { [id]: result } });
	const head = [...HEAD, ...passed(index), `  ✗  ${name}`];
	const tail = [`\n  Pipeline aborted after failed step: ${name}`, ...total(index, 1)];
	assert.deepEqual(run_.out.slice(0, head.length), head);
	assert.deepEqual(run_.out.slice(-tail.length), tail);
	assert.equal(run_.exit, 1);
	assert.equal(run_.calls.length, index + 1);
	return run_.out.slice(head.length, -tail.length);
}

const indent = (...lines) => lines.map((line) => `       ${line}`);

test('a failed generator shows its whole standard error', () => {
	for (let index = 0; index < 7; index++) {
		assert.deepEqual(
			failure(index, { status: 1, stdout: 'ignored', stderr: '\none\ntwo\n\n' }),
			indent('one', 'two')
		);
		assert.deepEqual(failure(index, { status: 2 }), []);
	}
});

test('a failed parity test shows the last non-empty line of both streams', () => {
	for (let index = 7; index < 11; index++) {
		assert.deepEqual(
			failure(index, { status: 1, stdout: 'a\n', stderr: 'b\n\nsummary\n   \n' }),
			indent('summary')
		);
		assert.deepEqual(failure(index, { status: 1, stdout: 'only' }), indent('only'));
		assert.deepEqual(failure(index, { status: 1, stderr: 'err' }), indent('err'));
		assert.deepEqual(failure(index, { status: 1 }), []);
	}
});

test('a failed schema test shows every violation line', () => {
	assert.deepEqual(
		failure(11, { status: 1, stdout: 'x ✗ one\ny\n  - two\nnot - three -\n', stderr: 'end\n \n' }),
		indent('x ✗ one', '  - two')
	);
	assert.deepEqual(failure(11, { status: 1, stdout: 'a\nb\n\n  \n' }), indent('b'));
	assert.deepEqual(failure(11, { status: 1 }), []);
});

test('a failed read-site test shows the offending sites', () => {
	assert.deepEqual(
		failure(12, {
			status: 1,
			stdout: '✗ bad\n  Features["a"]\nsee Features[ -\n',
			stderr: 'end\n \n'
		}),
		indent('✗ bad', '  Features["a"]')
	);
	assert.deepEqual(failure(12, { status: 1, stderr: 'a\nb\n \n' }), indent('b'));
	assert.deepEqual(failure(12, { status: 1 }), []);
});

test('a failed Linux build shows its missing and error lines, else its tail', () => {
	assert.deepEqual(
		failure(13, { status: 1, stdout: 'noise\nMISSING: a\n', stderr: 'ERROR: b\nmore\n' }),
		indent('MISSING: a', 'ERROR: b')
	);
	const long = `${'a'.repeat(100)}${'b'.repeat(200)}`;
	assert.deepEqual(failure(13, { status: null, stdout: long }), indent('b'.repeat(200)));
	assert.deepEqual(failure(13, { status: 1, stderr: 'tail' }), indent('tail'));
	assert.deepEqual(
		failure(13, {
			status: 124,
			stdout: long,
			stderr: '\nERROR: stopped after 60 s without progress; its last line: b\n'
		}),
		indent('ERROR: stopped after 60 s without progress; its last line: b')
	);
	assert.deepEqual(failure(13, { status: 1 }), []);
});

test('a step that throws is reported with the error', () => {
	assert.deepEqual(failure(0, { throws: 'boom' }), indent('Error: boom'));
});
