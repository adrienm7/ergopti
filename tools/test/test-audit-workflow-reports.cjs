// tools/test/test-audit-workflow-reports.cjs

/**
 * ==============================================================================
 * MODULE: Audit Workflow Report Test
 * DESCRIPTION:
 * States which command lines and audit reports the workflow accepts, and with
 * which words it refuses every other one.
 *
 * FEATURES & RATIONALE:
 * 1. One broken field at a time: each refusal names what is wrong.
 * 2. In process, on a throwaway repository.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const Workflow = require('../audit/workflow.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { withAudit, finding, AUDITS } = require('./lib/audit-workflow-fixture.cjs');

const run = (fixture, ...argv) => Workflow.run([...argv, '--root', fixture.root]);

/** Scope spellings, and everything that is no scope. */
function scopes() {
	for (const [spelling, scope] of [
		['ahk', 'ahk'],
		['AutoHotkey', 'ahk'],
		['hs', 'hammerspoon'],
		['HammerSpoon', 'hammerspoon'],
		['macos', 'hammerspoon']
	])
		assert.equal(Workflow.normalizeScope(spelling), scope, spelling);
	for (const none of ['linux', '', undefined])
		assert.throws(
			() => Workflow.normalizeScope(none),
			{ message: 'scope must be ahk/autohotkey or hammerspoon/hs/macos' },
			String(none)
		);
}

/** A command line the tool does not understand is refused before it reads. */
function commandLine(fixture) {
	for (const argv of [[], ['nope'], ['--root', 'x']])
		assert.throws(() => Workflow.run(argv), /usage: workflow\.cjs <preflight\|validate-report/);
	for (const argv of [
		['status', 'report', 'x'],
		['status', '--report'],
		['status', '-report', 'x']
	])
		assert.throws(() => Workflow.run(argv), /unknown or incomplete argument: /);
	assert.throws(() => Workflow.run(['status', '--colour', 'x']), {
		message: 'unknown option: --colour'
	});
	assert.throws(() => run(fixture, 'preflight'), { message: 'preflight requires --scope' });
	assert.throws(() => run(fixture, 'extract'), { message: 'extract requires --id' });
	assert.throws(() => run(fixture, 'preflight', '--scope', 'linux'), /scope must be/);
	// Git's own words follow, in the host's language.
	assert.throws(
		() => Workflow.run(['preflight', '--scope', 'ahk', '--root', path.join(fixture.root, '.git')]),
		/git rev-parse --show-toplevel failed: [^\n]+/
	);
	fs.mkdirSync(path.join(fixture.root, 'sub'));
	assert.throws(
		() => Workflow.run(['preflight', '--scope', 'ahk', '--root', path.join(fixture.root, 'sub')]),
		{ message: `--root must name the main repository checkout: ${fixture.root}` }
	);
	// An option in two words reaches its camel-case name, and this one is none.
	assert.throws(() => Workflow.run(['status', '--re-port', 'x']), /unknown option: --re-port/);
}

/** Git that cannot run, or dies, is said so. */
function brokenGit(fixture) {
	const { PATH } = process.env;
	try {
		process.env.PATH = path.join(fixture.parent, 'empty');
		assert.throws(() => run(fixture, 'preflight', '--scope', 'ahk'), {
			message: 'git rev-parse could not run: spawnSync git ENOENT'
		});
		if (process.platform === 'win32') return;
		fixture.write('../bin/git', '#!/bin/sh\nkill -9 $$\n');
		fs.chmodSync(path.join(fixture.parent, 'bin', 'git'), 0o755);
		process.env.PATH = path.join(fixture.parent, 'bin');
		assert.throws(() => run(fixture, 'preflight', '--scope', 'ahk'), {
			message: 'git rev-parse could not run: no exit status'
		});
		// A silent failure is named without an empty diagnostic.
		fixture.write('../bin/git', '#!/bin/sh\nexit 3\n');
		assert.throws(() => run(fixture, 'preflight', '--scope', 'ahk'), {
			message: 'git rev-parse --show-toplevel failed'
		});
		fixture.write('../bin/git', '#!/bin/sh\necho out\nexit 3\n');
		assert.throws(() => run(fixture, 'preflight', '--scope', 'ahk'), {
			message: 'git rev-parse --show-toplevel failed: out'
		});
	} finally {
		process.env.PATH = PATH;
	}
}

/** Where a report may live, and that the newest one of its scope is the default. */
function location(fixture) {
	const validate = (...argv) => run(fixture, 'validate-report', ...argv);
	assert.throws(() => validate(), /scope must be/);
	assert.throws(() => validate('--scope', 'ahk'), {
		message: 'no audit directory for scope ahk'
	});
	fixture.write(`${AUDITS}/ahk/2026_01_01/note.md`, '');
	assert.throws(() => validate('--scope', 'ahk'), {
		message: `no findings.json under ${path.join(...AUDITS.split('/'), 'ahk')}`
	});
	const old = fixture.report(undefined, { date: '2026_08_21' });
	const newest = fixture.report(undefined, { date: '2026_08_23', ids: ['AHK-001', 'AHK-002'] });
	// Folders that are no date, a date without a report and a file named as one.
	fixture.write(`${AUDITS}/ahk/9999/findings.json`, '{}');
	fixture.write(`${AUDITS}/ahk/x2026_09_01/findings.json`, '{}');
	fixture.write(`${AUDITS}/ahk/2026_09_02x/findings.json`, '{}');
	fixture.write(`${AUDITS}/ahk/2026_09_03/note.md`, '');
	fixture.write(`${AUDITS}/ahk/2026_09_04`, '');
	assert.deepEqual(validate('--scope', 'ahk'), {
		valid: true,
		scope: 'ahk',
		report: newest,
		findings: 2,
		audited_sha: fixture.sha
	});
	assert.equal(validate('--report', old).report, old);
	assert.throws(() => validate('--report', '../outside.json'), {
		message: 'report must be inside the repository'
	});
	assert.throws(() => validate('--report', '.'), {
		message: 'report must be inside the repository'
	});
	assert.throws(() => validate('--report', fixture.parent), /report must be inside/);
	for (const elsewhere of [
		'findings.json',
		`x/${old}`,
		`${old}.bak`,
		`${AUDITS}/linux/2026_08_21/findings.json`,
		`${AUDITS}/ahk/2026-08-21/findings.json`
	]) {
		fixture.write(elsewhere, '{}');
		assert.throws(() => validate('--report', elsewhere), /findings\.json must live at/, elsewhere);
	}
}

/** Each field of the manifest, broken in turn. */
function manifest(fixture) {
	const refuses = (edit, message, argv = []) => {
		const file = fixture.report(edit);
		assert.throws(() => run(fixture, 'validate-report', '--report', file, ...argv), message);
	};
	const file = fixture.report();
	fixture.write(file, '{');
	assert.throws(
		() => run(fixture, 'validate-report', '--report', file),
		new RegExp(`cannot parse ${file.replace(/\//g, '\\/')}: .*JSON`)
	);
	for (const other of ['null', '[]', '"text"']) {
		fixture.write(file, other);
		assert.throws(() => run(fixture, 'validate-report', '--report', file), {
			message: 'report manifest must be a JSON object'
		});
	}
	refuses((m) => (m.schema_version = '1'), { message: 'schema_version must be 1' });
	refuses((m) => (m.scope = 'hs'), { message: 'manifest scope must match its directory' });
	refuses(() => {}, { message: 'manifest scope does not match --scope' }, ['--scope', 'hs']);
	for (const sha of [undefined, 'a'.repeat(39), 'a'.repeat(41), 'A'.repeat(40)])
		refuses((m) => (m.audited_sha = sha), /audited_sha must be a full 40-character lowercase/);
	for (const date of [undefined, '22-08-2026', 'x2026-08-22', '2026-08-22x'])
		refuses((m) => (m.created_at = date), { message: 'created_at must use YYYY-MM-DD' });
	refuses((m) => (m.created_at = '2026-08-23'), {
		message: 'created_at must match the dated directory'
	});
	for (const empty of [undefined, ' ', 3])
		refuses((m) => (m.report_path = empty), {
			message: 'manifest.report_path must be a non-empty string'
		});
	refuses((m) => (m.report_path = 'elsewhere.md'), {
		message: `report_path must be ${AUDITS}/ahk/2026_08_22/report.md`
	});
	const windows = fixture.report((m) => (m.report_path = m.report_path.replace(/\//g, '\\')));
	assert.equal(run(fixture, 'validate-report', '--report', windows).valid, true);
	fs.rmSync(path.join(fixture.root, windows.replace('findings.json', 'report.md')));
	assert.throws(() => run(fixture, 'validate-report', '--report', windows), {
		message: `human report is missing: ${AUDITS}/ahk/2026_08_22/report.md`
	});
	refuses((m) => (m.findings = {}), { message: 'findings must be an array' });
}

/** Each field of a finding, broken in turn. */
function findings(fixture) {
	const refuses = (list, message) => {
		const file = fixture.report((m) => (m.findings = list));
		assert.throws(() => run(fixture, 'validate-report', '--report', file), { message });
	};
	for (const other of [null, 'text', []])
		refuses([finding('AHK-001'), other], 'findings[1] must be an object');
	for (const field of [
		'id',
		'title',
		'severity',
		'confidence',
		'reproduction',
		'root_cause',
		'silent_failure',
		'regression_test'
	])
		refuses(
			[finding('AHK-001', { [field]: ' ' })],
			`findings[0].${field} must be a non-empty string`
		);
	for (const id of ['HS-001', 'AHK-1', 'xAHK-001', 'AHK-0001'])
		refuses([finding(id)], 'findings[0].id must match AHK-NNN');
	refuses([finding('AHK-001'), finding('AHK-001')], 'duplicate finding id: AHK-001');
	refuses([finding('AHK-001', { severity: 'huge' })], 'findings[0].severity is invalid');
	refuses([finding('AHK-001', { confidence: 'none' })], 'findings[0].confidence is invalid');
	for (const guarantees of [undefined, 'G1', [], ['G6'], ['G1', 'G0']])
		refuses(
			[finding('AHK-001', { guarantees })],
			'findings[0].guarantees must contain only G1..G5'
		);
	const all = ['critical', 'high', 'medium', 'low'].map((severity, i) =>
		finding(`AHK-00${i}`, {
			severity,
			confidence: ['high', 'medium', 'low', 'high'][i],
			guarantees: ['G1', 'G2', 'G3', 'G4', 'G5']
		})
	);
	const file = fixture.report((m) => (m.findings = all));
	assert.equal(run(fixture, 'validate-report', '--report', file).findings, 4);
	assert.deepEqual(run(fixture, 'extract', '--report', file, '--id', 'ahk-002'), {
		scope: 'ahk',
		audited_sha: fixture.sha,
		report: file,
		finding: all[2]
	});
	assert.throws(() => run(fixture, 'extract', '--report', file, '--id', 'AHK-009'), {
		message: 'finding is not in the manifest: AHK-009'
	});
}

/** The command: this checkout by default, one JSON line, and a failure of one. */
function command(fixture) {
	const checkout = path.resolve(REPO_ROOT);
	assert.equal(Workflow.run(['preflight', '--scope', 'ahk']).root, checkout);
	const script = require.resolve('../audit/workflow.cjs');
	const node = (args) => spawnSync(process.execPath, args, { encoding: 'utf8' });
	const good = node([script, 'preflight', '--scope', 'ahk', '--root', fixture.root]);
	assert.equal(good.status, 0, good.stderr);
	assert.equal(JSON.parse(good.stdout).state, 'missing');
	const bad = node([script, 'preflight', '--root', fixture.root]);
	assert.deepEqual(
		[bad.status, bad.stdout, bad.stderr],
		[1, '', 'audit-workflow: preflight requires --scope\n']
	);
	const loaded = node(['-e', `require(${JSON.stringify(script)})`]);
	assert.deepEqual([loaded.status, loaded.stdout, loaded.stderr], [0, '', '']);
}

scopes();
for (const scenario of [commandLine, brokenGit, location, manifest, findings, command])
	withAudit(scenario);
console.log('audit workflow reports: ok');
