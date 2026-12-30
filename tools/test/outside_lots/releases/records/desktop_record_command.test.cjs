// tools/test/outside_lots/releases/records/desktop_record_command.test.cjs

/**
 * ==============================================================================
 * MODULE: Desktop Record Command Test
 * DESCRIPTION:
 * The workflows write and judge the launch records through one command. Each of
 * its verbs does its own work, takes exactly its words, and a refused record
 * fails the step.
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
const roles = require('../../../../ci/verdicts/macos-stage-roles.cjs');
const { currentSchemaVersion } = require('../../../desktop-ci-evidence.cjs');
const {
	PACKAGE,
	SHA,
	guardian,
	karabiner,
	timer,
	upgrade,
	windowsStartup
} = require('../../support/evidence_records.cjs');

const TOOL = repoPaths.abs('tools.test', 'desktop-ci-evidence.cjs');

/** Runs the command from the root of the repository, as the workflows do. */
function command(words, variables = {}) {
	const answer = spawnSync(process.execPath, [TOOL, ...words], {
		cwd: repoPaths.REPO_ROOT,
		encoding: 'utf8',
		env: { ...process.env, GITHUB_SHA: SHA, MATRIX_RUNNER: 'macos-15', ...variables }
	});
	return { status: answer.status, stdout: answer.stdout, stderr: answer.stderr };
}

/** Runs a case in a folder of its own. */
function inFolder(act) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-record-command-'));
	try {
		return act((...names) => path.join(folder, ...names));
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}
const write = (file, value) => {
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, JSON.stringify(value));
};

test('each verb writes its own record', () => {
	inFolder((at) => {
		write(at('guardian.json'), guardian());
		write(at('launch.json'), { scenario: 'other', failures: [] });
		fs.writeFileSync(at('app.zip'), 'package');
		const guard = ['record-guardian-macos', at('guardian.json'), 'clean', at('g.json')];
		const launch = ['record-macos', at('launch.json'), at('app.zip'), at('m.json')];
		for (const [words, output, field] of [
			[guard, 'g.json', 'lot'],
			[launch, 'm.json', 'scenario']
		]) {
			for (const wrong of [words.slice(0, -1), [...words, 'more']])
				assert.equal(command(wrong).status, 1, wrong.join(' '));
			assert.equal(fs.existsSync(at(output)), false);
			assert.deepEqual(command(words), { status: 0, stdout: '', stderr: '' });
			assert.ok(JSON.parse(fs.readFileSync(at(output), 'utf8'))[field]);
		}
	});
});

test('a verb refuses through its own check', () => {
	inFolder((at) => {
		write(at('result.json'), { marker_seen: false, status: 'failed' });
		write(at('record.json'), { sha: 'f'.repeat(40) });
		fs.writeFileSync(at('app.exe'), 'package');
		const cold = ['record-cold-macos', at('result.json'), at('out.json')];
		const start = ['record-windows', at('result.json'), at('app.exe'), at('out.json')];
		const upgraded = [
			'record-windows-upgrade',
			at('result.json'),
			at('app.exe'),
			at('record.json')
		];
		for (const [words, sentence] of [
			[cold, 'Cold receipt from a foreign runner'],
			[start, 'Bundle was not extracted'],
			[upgraded, 'Fresh startup evidence belongs to another commit']
		]) {
			const refused = command(words, { MACOS_STAGE_RUNNER: 'a stranger' });
			assert.equal(refused.status, 1);
			assert.ok(refused.stderr.includes(sentence), refused.stderr);
			for (const wrong of [words.slice(0, -1), [...words, 'more']]) {
				const other = command(wrong, { MACOS_STAGE_RUNNER: 'a stranger' });
				assert.equal(other.status, 1);
				assert.ok(!other.stderr.includes(sentence), 'the count of the words is judged first');
				assert.match(other.stderr, /AssertionError/);
			}
		}
		for (const words of [[], ['other'], ['other', 'windows', at('records')]])
			assert.match(command(words).stderr, /AssertionError[\s\S]*'verify'/);
	});
});

test('the Windows lane is judged from its folder', () => {
	inFolder((at) => {
		const needs = Object.fromEntries(
			['test-ahk', 'integration-ahk', 'e2e-ahk', 'package-windows', 'launch-windows'].map((job) => [
				job,
				{ result: 'success' }
			])
		);
		write(at('records', 'evidence.json'), {
			schema_version: 1,
			platform: 'windows',
			sha: SHA,
			runner: 'windows-latest',
			scenario: 'startup',
			package_sha256: PACKAGE,
			marker_seen: true,
			crashed_early: false,
			failures: [],
			native_startup: windowsStartup(),
			compiled_upgrade: upgrade(currentSchemaVersion())
		});
		const words = ['verify', 'windows', at('records')];
		const given = { RELEASE: 'false', NEEDS: JSON.stringify(needs) };
		const green = {
			status: 0,
			stdout: 'windows: all mandatory jobs and packaged launch scenarios passed.\n',
			stderr: ''
		};
		assert.deepEqual(command(words, given), green);
		assert.deepEqual(command(words, { ...given, RELEASE: 'true' }), green);
		// Neither Python nor the records of a Mac are asked for.
		assert.deepEqual(command(words, { ...given, PATH: '/nowhere' }), green);
		for (const name of ['cold-bootstrap-evidence.json', 'guardian-evidence.json'])
			fs.writeFileSync(at('records', name), 'text');
		assert.deepEqual(command(words, given), green);
		assert.match(command(words, { ...given, RELEASE: '' }).stderr, /Invalid release profile/);
		for (const wrong of [words.slice(0, -1), [...words, 'more']])
			assert.match(command(wrong, given).stderr, /AssertionError/);
		assert.match(
			command(words, { ...given, NEEDS: JSON.stringify({ ...needs, 'e2e-ahk': {} }) }).stderr,
			/e2e-ahk did not succeed/
		);
	});
});

test('the macOS lane is judged on the scenarios of its profile', () => {
	const needs = Object.fromEntries(
		['test-hs', 'integration-hs', 'e2e-hs', 'package-macos', 'launch', 'managed-ollama-native'].map(
			(job) => [job, { result: 'success' }]
		)
	);
	/** The scenarios the launch gate names for a profile. */
	const scenariosOf = (profile) => {
		const gate = repoPaths.abs('tools', 'diagnostics/macos_launch_gate.py');
		const { stdout } = spawnSync('python3', ['-B', gate, '--print-matrix', profile], {
			encoding: 'utf8'
		});
		return JSON.parse(stdout.slice(stdout.indexOf('[')));
	};
	const [ci, release] = ['ci', 'release'].map(scenariosOf);
	assert.notDeepEqual(ci, release, 'a release launches more');
	for (const [profile, scenarios, other] of [
		['false', ci, 'true'],
		['true', release, 'false']
	])
		inFolder((at) => {
			for (const cell of roles.testbuildCells(scenarios)) {
				if (cell.role !== 'launch') continue;
				const facts = { schema_version: 1, platform: 'macos', sha: SHA, runner: cell.runner };
				const lot = cell.scenario;
				write(at('records', lot, 'guardian-evidence.json'), { ...facts, lot, receipt: guardian() });
				for (const scenario of roles.lotScenarios(lot))
					write(at('records', lot, scenario, 'evidence.json'), {
						...facts,
						scenario,
						package_sha256: PACKAGE,
						failures: [],
						...(scenario === 'clean' && { native_delayed_timer: timer() }),
						...(scenario === 'karabiner_config' && { native_karabiner_config: karabiner() })
					});
			}
			const words = ['verify', 'macos', at('records')];
			const given = { RELEASE: profile, NEEDS: JSON.stringify(needs) };
			assert.deepEqual(command(words, given), {
				status: 0,
				stdout: 'macos: all mandatory jobs and packaged launch scenarios passed.\n',
				stderr: ''
			});
			assert.equal(command(words, { ...given, RELEASE: other }).status, 1);
			write(at('records', 'late', 'cold-bootstrap-evidence.json'), { runner: 'a stranger' });
			assert.match(command(words, given).stderr, /Unexpected cold bootstrap evidence/);
		});
});
