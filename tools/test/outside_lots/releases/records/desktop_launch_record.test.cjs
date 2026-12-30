// tools/test/outside_lots/releases/records/desktop_launch_record.test.cjs

/**
 * ==============================================================================
 * MODULE: Desktop Launch Record Refusals Test
 * DESCRIPTION:
 * A release leaves only when the packaged application was seen to start on every
 * Windows and macOS machine of the plan. Every field of these records, changed
 * alone, is refused with the sentence that names it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const roles = require('../../../../ci/verdicts/macos-stage-roles.cjs');
const {
	currentSchemaVersion,
	readColdBootstrapEvidence,
	readEvidence,
	readGuardianEvidence,
	recordGuardianMac,
	recordMac,
	recordWindows,
	recordWindowsUpgrade,
	verify,
	verifyGuardianReceipt,
	verifyGuardianRecords,
	verifyMacCells,
	verifyWindowsStartup
} = require('../../../desktop-ci-evidence.cjs');
const {
	ABSENT,
	EXECUTABLE,
	NONCE,
	PACKAGE,
	SHA,
	changed,
	guardian,
	karabiner,
	refusesEach,
	sha256,
	timer,
	upgrade,
	windowsStartup
} = require('../../support/evidence_records.cjs');

const OTHER = '7'.repeat(64);

/** Runs a case in a folder of its own, some variables of the environment set. */
function inFolder(variables, act) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-launch-record-'));
	const before = { ...process.env };
	Object.assign(process.env, variables);
	try {
		return act((name) => path.join(folder, name), folder);
	} finally {
		for (const name of Object.keys(variables))
			if (before[name] === undefined) delete process.env[name];
			else process.env[name] = before[name];
		fs.rmSync(folder, { recursive: true, force: true });
	}
}
const write = (file, value) => fs.writeFileSync(file, JSON.stringify(value));

test('a Windows start is the one of this package, by this program, to its end', () => {
	const observation = 'Malformed native Windows startup observation';
	const receipt = 'Malformed compiled readiness receipt';
	const foreign = (key) => `Incomplete or foreign compiled readiness: ${key}`;
	const identity = "Readiness does not identify this build's runtime bundle";
	const healthy = windowsStartup();
	const admit = (record) => verifyWindowsStartup(record, SHA, PACKAGE);
	const absolute = 'The exact launched executable path is required';
	refusesEach(admit, healthy, [
		['', null, 'Missing native Windows readiness evidence'],
		['', 'text', 'Missing native Windows readiness evidence'],
		...Object.keys(healthy).map((key) => [key, ABSENT, observation]),
		['more', 1, observation],
		['nonce', `x${NONCE}`, 'Invalid startup nonce'],
		['nonce', `${NONCE}x`, 'Invalid startup nonce'],
		...[0, -1, '42', 1.5].map((pid) => ['pid', pid, 'Invalid native startup PID']),
		['executable', 7, absolute],
		['executable', 'Ergoptia.exe', absolute],
		['executable', 'C:\\private\\Other.exe'],
		['launched_sha256', `x${PACKAGE}`, 'Missing launched package digest'],
		['launched_sha256', `${PACKAGE}x`, 'Missing launched package digest'],
		['launched_sha256', OTHER, 'Package bytes differ from the launched executable'],
		['exit_code', 1, 'The compiled readiness probe did not exit successfully'],
		...[0, -1, '1'].map((files) => ['log_files', files, 'Startup logs are missing']),
		['logged_errors', ['one'], 'Startup logged an error'],
		['receipt', null, 'The compiled process published no readiness receipt'],
		['receipt', 'text', 'The compiled process published no readiness receipt'],
		...Object.keys(healthy.receipt).map((key) => [`receipt.${key}`, ABSENT, receipt]),
		['receipt.more', 1, receipt],
		['receipt.schema_version', 2, foreign('schema_version')],
		['receipt.nonce', 'd'.repeat(32), foreign('nonce')],
		['receipt.pid', 43, foreign('pid')],
		['receipt.build_commit', 'f'.repeat(40), foreign('build_commit')],
		['receipt.phase', 'starting', foreign('phase')],
		...['compiled', 'driver_ready', 'menu_ready', 'logs_flushed'].map((key) => [
			`receipt.${key}`,
			false,
			foreign(key)
		]),
		['receipt.executable', 7],
		['receipt.executable', 'C:\\other\\Ergoptia.exe', 'Readiness came from another executable'],
		['receipt.bundle_identity', `__BUNDLE_VERSION__\n${SHA}`, identity],
		['receipt.bundle_identity', `\n${SHA}`, identity],
		['receipt.bundle_identity', `1.0\r\n${SHA}`, identity],
		['receipt.bundle_identity', `x\n1.0\n${SHA}`, identity],
		['receipt.bundle_identity', `1.0\n${SHA}0`, identity]
	]);
	for (const [field, value] of [
		['pid', 1],
		['log_files', 2]
	]) {
		const one = changed(healthy, field, value);
		if (field === 'pid') one.receipt.pid = value;
		admit(one);
	}
	const renamed = changed(healthy, 'executable', 'C:\\private\\Other.exe');
	renamed.receipt.executable = renamed.executable;
	assert.throws(() => admit(renamed), assert.AssertionError, 'another program than ours');
	admit(changed(healthy, 'receipt.executable', 'c:/x/../PRIVATE/ERGOPTIA.EXE'));
	admit(changed(healthy, 'executable', 'c:/private/ERGOPTIA.EXE'));
});

/** The records of a green Windows lane, from its one launch. */
function windowsLane() {
	return {
		platform: 'windows',
		needs: Object.fromEntries(
			['test-ahk', 'integration-ahk', 'e2e-ahk', 'package-windows', 'launch-windows'].map((job) => [
				job,
				{ result: 'success' }
			])
		),
		evidence: [
			{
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
			}
		],
		sha: SHA
	};
}

test('the Windows lane is green with its five jobs and its one launch', () => {
	const healthy = windowsLane();
	const launch = (field, ...rest) => [`evidence.0.${field}`, ...rest];
	const launches = 'Missing, duplicate or unexpected launch evidence';
	refusesEach(verify, healthy, [
		['platform', 'linux', 'Unknown desktop platform'],
		...Object.keys(healthy.needs).flatMap((job) => [
			[`needs.${job}`, ABSENT, 'Mandatory jobs differ'],
			[`needs.${job}.result`, 'skipped', `${job} did not succeed`]
		]),
		['needs.more', { result: 'success' }, 'Mandatory jobs differ'],
		['sha', `x${SHA}`, 'Invalid commit'],
		['sha', `${SHA}0`, 'Invalid commit'],
		['evidence', [], launches],
		['evidence', [healthy.evidence[0], healthy.evidence[0]], launches],
		launch('runner', 'windows-2019', launches),
		launch('scenario', 'clean', launches),
		launch('schema_version', 2, 'Unknown evidence schema'),
		launch('platform', 'macos', 'Foreign platform'),
		launch('sha', 'f'.repeat(40), 'Foreign commit'),
		launch('package_sha256', `x${PACKAGE}`, 'Invalid package digest'),
		launch('package_sha256', `${PACKAGE}x`, 'Invalid package digest'),
		launch('failures', ['one'], 'Launch reported failures'),
		launch('marker_seen', false, 'Bundle was not extracted'),
		launch('crashed_early', true, 'Application exited early'),
		launch('native_startup', null, 'Missing native Windows readiness evidence'),
		launch('compiled_upgrade', null, 'Missing compiled upgrade evidence'),
		launch(
			'native_startup',
			windowsStartup('d'.repeat(32)),
			'Upgrade borrowed the fresh-startup nonce'
		)
	]);
});

/** One launch lot of two scenarios on Intel, and a cell that launches nothing. */
const CELLS = [
	roles.testbuildCells(['clean', 'karabiner_config', 'third', 'fourth'])[0],
	{ role: 'build', architecture: 'arm64', runner: 'macos-15', scenario: 'unused' }
];

/** The records these cells leave. */
function macRecords() {
	const launch = (scenario) => ({
		schema_version: 1,
		platform: 'macos',
		sha: SHA,
		runner: CELLS[0].runner,
		scenario,
		package_sha256: PACKAGE,
		failures: []
	});
	return {
		evidence: [
			{ ...launch('clean'), native_delayed_timer: timer() },
			{ ...launch('karabiner_config'), native_karabiner_config: karabiner() }
		],
		coldBootstrap: [],
		guardian: [
			{
				schema_version: 1,
				platform: 'macos',
				sha: SHA,
				runner: CELLS[0].runner,
				lot: CELLS[0].scenario,
				receipt: guardian()
			}
		]
	};
}

test('a macOS cell leaves its launches, its measures and its guardian', () => {
	const healthy = macRecords();
	const measure = (index, name, field, ...rest) => [
		`evidence.${index}.native_${name}.${field}`,
		...rest
	];
	const late = (field, ...rest) => measure(0, 'delayed_timer', field, ...rest);
	const graph = (field, ...rest) => measure(1, 'karabiner_config', field, ...rest);
	const incomplete = (kind, key) => `Incomplete native ${kind} evidence: ${key}`;
	const graphs = 'Missing native Karabiner condition measurements';
	refusesEach((records) => verifyMacCells(CELLS, records, SHA), healthy, [
		['coldBootstrap', [{}], 'Unexpected cold bootstrap evidence'],
		['guardian', [], 'Missing, duplicate or unexpected guardian acceptance'],
		['guardian.0.runner', 'macos-15', 'Missing, duplicate or unexpected guardian acceptance'],
		['guardian.0.schema_version', 2, 'Unknown guardian evidence schema'],
		['guardian.0.platform', 'windows', 'Foreign platform'],
		['guardian.0.sha', 'f'.repeat(40), 'Foreign commit'],
		['guardian.0.receipt.kind', 'other', 'Not a guardian acceptance receipt'],
		['evidence.1.package_sha256', OTHER, 'Scenarios launched different packages'],
		['evidence.0.platform', 'windows', 'Foreign platform'],
		['evidence.0.native_delayed_timer', ABSENT, 'Missing native delayed-timer evidence'],
		['evidence.0.native_delayed_timer', 'text', 'Missing native delayed-timer evidence'],
		...Object.keys(timer()).map((key) =>
			late(key, ABSENT, 'Malformed native delayed-timer evidence')
		),
		...[
			['schema_version', 2],
			['contract', 'other'],
			['runtime', 'other'],
			['version', '0.0.0'],
			['complete', false],
			['checks', 17],
			['preference_restored', false],
			['executable', '/other']
		].map(([key, value]) => late(key, value, incomplete('delayed-timer', key))),
		late('nonce', `x${'a'.repeat(32)}`, 'Invalid native timer nonce'),
		late('nonce', `${'a'.repeat(32)}x`, 'Invalid native timer nonce'),
		...[0, -1, '42'].map((pid) => late('pid', pid, 'Invalid native timer PID')),
		['evidence.1.native_karabiner_config', ABSENT, 'Missing native Karabiner evidence'],
		['evidence.1.native_karabiner_config', 'text', 'Missing native Karabiner evidence'],
		...Object.keys(karabiner()).map((key) =>
			graph(key, ABSENT, 'Malformed native Karabiner evidence')
		),
		...[
			['complete', false],
			['version', '0.0.0'],
			['variant_count', 7],
			['preference_restored', false]
		].map(([key, value]) => graph(key, value, incomplete('Karabiner', key))),
		graph('nonce', `x${'a'.repeat(32)}`, 'Invalid native Karabiner nonce'),
		graph('nonce', `${'a'.repeat(32)}x`, 'Invalid native Karabiner nonce'),
		...[0, -1, '42'].map((pid) => graph('pid', pid, 'Invalid native Karabiner PID')),
		graph('manipulator_count', 239, graphs),
		graph('manipulator_count', '240', graphs),
		graph('executable', '/other')
	]);
	for (const index of [0, 1])
		for (const pid of [1, 2]) {
			const name = ['native_delayed_timer', 'native_karabiner_config'][index];
			verifyMacCells(CELLS, changed(healthy, `evidence.${index}.${name}.pid`, pid), SHA);
		}
	assert.throws(() => verifyMacCells([], { evidence: [], coldBootstrap: [], guardian: [] }, SHA), {
		message: 'No expected launch scenarios'
	});
});

test('a guardian was registered, read back, refused to a stranger and retired', () => {
	const exit = (verb) => `Guardian ${verb} exit differs`;
	const healthy = guardian();
	const verbs = Object.keys(healthy).filter((key) => healthy[key]?.exit !== undefined);
	assert.equal(verbs.length, 7);
	const absent = 'The guardian job was not proved absent';
	refusesEach(verifyGuardianReceipt, healthy, [
		['kind', 'other', 'Not a guardian acceptance receipt'],
		['primary_error', null, 'Guardian acceptance reported an error'],
		...verbs.flatMap((verb) => [
			[verb, ABSENT, exit(verb)],
			[`${verb}.exit`, healthy[verb].exit === 64 ? 0 : 64, exit(verb)]
		]),
		['observed.stdout', 'ready', 'Guardian readiness was not read back'],
		['unregistered.stdout', '', 'Guardian removal was not acknowledged'],
		['job_status_after_rejected_unregister', 113, 'A refused removal dropped the job'],
		['initial_job_status', 0],
		['initial_job_status', ABSENT],
		['job_status_after_unregister', 0, absent],
		['job_status_after_repeated_unregister', 0, absent],
		['final_job_status', 0, absent],
		['unregistration_verified', false, 'Guardian retirement was not verified'],
		['job_absent_after_cleanup', false, 'The guardian job outlived the collector'],
		['cleanup_errors', ['one'], 'Guardian cleanup reported errors']
	]);
	/** The absent job as launchctl says it, everywhere the receipt reads it. */
	const absentAs = (status) =>
		Object.fromEntries(
			[
				'initial_job_status',
				'job_status_after_unregister',
				'job_status_after_repeated_unregister',
				'final_job_status'
			].map((key) => [key, status])
		);
	for (const status of [0, '113', undefined])
		assert.throws(
			() => verifyGuardianReceipt({ ...healthy, ...absentAs(status) }),
			assert.AssertionError,
			`a job said absent by ${status}`
		);
	verifyGuardianReceipt({ ...healthy, ...absentAs(1) });
	const lots = ['b', 'a'];
	const records = lots.map((lot) => ({
		schema_version: 1,
		platform: 'macos',
		sha: SHA,
		runner: 'r',
		lot,
		receipt: guardian()
	}));
	const expected = Object.freeze(['r/b', 'r/a']);
	verifyGuardianRecords(records, SHA, expected);
});

test('the macOS lane is green with its six jobs, whatever the Apple cells left', () => {
	const needs = Object.fromEntries(
		['test-hs', 'integration-hs', 'e2e-hs', 'package-macos', 'launch', 'managed-ollama-native'].map(
			(job) => [job, { result: 'success' }]
		)
	);
	const scenarios = ['clean', 'first', 'karabiner_config', 'second'];
	const intel = roles.testbuildCells(scenarios);
	const guardians = (cells) =>
		cells
			.filter((cell) => cell.role === 'launch')
			.map((cell) => ({
				schema_version: 1,
				platform: 'macos',
				sha: SHA,
				runner: cell.runner,
				lot: cell.scenario,
				receipt: guardian()
			}));
	const launches = (cells) =>
		cells
			.filter((cell) => cell.role === 'launch')
			.flatMap((cell) =>
				roles.lotScenarios(cell.scenario).map((scenario) => ({
					schema_version: 1,
					platform: 'macos',
					sha: SHA,
					runner: cell.runner,
					scenario,
					package_sha256: PACKAGE,
					failures: [],
					...(scenario === 'clean' && { native_delayed_timer: timer() }),
					...(scenario === 'karabiner_config' && { native_karabiner_config: karabiner() })
				}))
			);
	const lane = (cells) => ({
		platform: 'macos',
		needs,
		sha: SHA,
		scenarios,
		evidence: launches(cells),
		guardian: guardians(cells),
		coldBootstrap: []
	});
	verify(lane(intel));
	const apple = roles.appleLaunches(scenarios);
	verify({ ...lane([...apple, ...intel]), coldBootstrap: [{ runner: apple.at(-1).runner }] });
	for (const job of Object.keys(needs))
		assert.throws(() => verify(changed(lane(intel), `needs.${job}`, ABSENT)), /Mandatory jobs/);
	assert.throws(() => verify(lane(intel.slice(1))), /guardian acceptance/);
	assert.throws(() => verify({ ...lane(intel), evidence: [] }), /launch evidence/);
	assert.throws(
		() => verify({ ...lane(intel), coldBootstrap: [{ runner: 'a stranger' }] }),
		/Unexpected cold bootstrap evidence/
	);
});

test('a guardian record names its commit, its machine and its lot, once', () => {
	inFolder({ GITHUB_SHA: SHA, MATRIX_RUNNER: 'macos-15' }, (at, folder) => {
		write(at('receipt.json'), guardian());
		const output = at('guardian-evidence.json');
		const record = (lot = 'clean') => recordGuardianMac(at('receipt.json'), lot, output);
		assert.throws(() => record('Not A Lot'), /Invalid launch lot/);
		for (const [name, value, message] of [
			['GITHUB_SHA', `${SHA}0`, 'Invalid commit'],
			['GITHUB_SHA', `x${SHA}`, 'Invalid commit'],
			['GITHUB_SHA', '', 'Invalid commit'],
			['MATRIX_RUNNER', '', 'Missing runner']
		])
			inFolder({ [name]: value }, () => assert.throws(() => record(), { message }));
		write(at('bad.json'), { ...guardian(), kind: 'other' });
		assert.throws(() => recordGuardianMac(at('bad.json'), 'clean', output), /Not a guardian/);
		assert.equal(fs.existsSync(output), false);
		record();
		const wanted = {
			schema_version: 1,
			platform: 'macos',
			sha: SHA,
			runner: 'macos-15',
			lot: 'clean',
			receipt: guardian()
		};
		assert.equal(fs.readFileSync(output, 'utf8'), `${JSON.stringify(wanted)}\n`);
		assert.throws(() => record(), { code: 'EEXIST' });
		assert.deepEqual(readGuardianEvidence(folder), [wanted]);
	});
});

test('a macOS launch record keeps the measures of its scenario alone', () => {
	inFolder({ GITHUB_SHA: SHA, MATRIX_RUNNER: 'macos-15' }, (at, folder) => {
		fs.writeFileSync(at('app.zip'), 'package');
		const measures = { native_delayed_timer: timer(), native_karabiner_config: karabiner() };
		const record = (result) => {
			write(at('result.json'), result);
			recordMac(at('result.json'), at('app.zip'), at('evidence.json'));
			return fs.readFileSync(at('evidence.json'), 'utf8');
		};
		for (const [scenario, kept] of [
			['clean', { native_delayed_timer: timer() }],
			['karabiner_config', { native_karabiner_config: karabiner() }],
			['other', {}]
		]) {
			const wanted = {
				schema_version: 1,
				platform: 'macos',
				sha: SHA,
				runner: 'macos-15',
				scenario,
				package_sha256: sha256('package'),
				failures: [],
				...kept
			};
			assert.equal(record({ scenario, failures: [], ...measures }), `${JSON.stringify(wanted)}\n`);
			assert.deepEqual(readEvidence(folder), [wanted]);
		}
		assert.ok(
			record({ scenario: 'other', failures: [] }).includes('"other"'),
			'it measures nothing'
		);
		for (const [result, message] of [
			[{ scenario: 'clean', failures: ['one'], ...measures }, 'Launch reported failures'],
			[{ failures: [], ...measures }, 'Missing scenario'],
			[{ scenario: 'clean', failures: [] }, 'Missing native delayed-timer evidence'],
			[{ scenario: 'karabiner_config', failures: [] }, 'Missing native Karabiner evidence']
		])
			assert.throws(
				() => record(result),
				(error) => error.message.split('\n')[0] === message
			);
	});
});

/** A Windows package at the path the start names, as this host spells it. */
function windowsResult(at) {
	const archive = at('Ergoptia.exe');
	fs.writeFileSync(archive, 'package');
	const startup = windowsStartup();
	for (const owner of [startup, startup.receipt]) owner.executable = `C:${archive}`;
	startup.launched_sha256 = sha256('package');
	return { archive, startup };
}

test('a Windows launch record is the start of the downloaded package', () => {
	inFolder({ GITHUB_SHA: SHA }, (at) => {
		const { archive, startup } = windowsResult(at);
		const output = at('evidence.json');
		const result = {
			marker_seen: true,
			crashed_early: false,
			marker_seconds: 3,
			native_startup: startup
		};
		// The path of this host has no drive: the resolved one is given one, as on Windows.
		const { resolve } = path;
		const record = (value) => {
			write(at('result.json'), value);
			path.resolve = (...words) => (words[0] === archive ? `C:${archive}` : resolve(...words));
			try {
				recordWindows(at('result.json'), archive, output);
			} finally {
				path.resolve = resolve;
			}
		};
		const foreign = structuredClone(result);
		for (const owner of [foreign.native_startup, foreign.native_startup.receipt])
			owner.executable = EXECUTABLE;
		for (const [value, message] of [
			[{ ...result, marker_seen: false }, 'Bundle was not extracted'],
			[{ ...result, crashed_early: true }, 'Startup failed before readiness'],
			[{ ...result, native_startup: null }, 'Missing native Windows readiness evidence'],
			[foreign, 'The recorded package was not the launched executable']
		])
			assert.throws(
				() => record(value),
				(error) => error.message.split('\n')[0] === message,
				message
			);
		for (const sha of [`${SHA}0`, `x${SHA}`])
			inFolder({ GITHUB_SHA: sha }, () =>
				assert.throws(() => record(result), { message: 'Invalid commit' })
			);
		assert.equal(fs.existsSync(output), false);
		record(result);
		const wanted = {
			schema_version: 1,
			platform: 'windows',
			sha: SHA,
			runner: 'windows-latest',
			scenario: 'startup',
			package_sha256: sha256('package'),
			marker_seen: true,
			crashed_early: false,
			marker_seconds: 3,
			failures: [],
			native_startup: startup
		};
		assert.equal(fs.readFileSync(output, 'utf8'), `${JSON.stringify(wanted)}\n`);

		// The upgrade joins the record of this same start, once.
		const summary = upgrade(currentSchemaVersion());
		for (const { native_startup: one, full_save: save } of summary.launches) {
			Object.assign(one, { launched_sha256: sha256('package'), executable: `C:${archive}` });
			one.receipt.executable = `C:${archive}`;
			save.executable = `C:${archive}`;
		}
		const join = (upgraded, existing = wanted) => {
			write(at('upgrade.json'), upgraded);
			write(output, existing);
			path.resolve = (...words) => (words[0] === archive ? `C:${archive}` : resolve(...words));
			try {
				recordWindowsUpgrade(at('upgrade.json'), archive, output);
			} finally {
				path.resolve = resolve;
			}
		};
		const elsewhere = changed(wanted, 'native_startup', foreign.native_startup);
		const borrowed = windowsStartup('d'.repeat(32));
		for (const owner of [borrowed, borrowed.receipt]) owner.executable = `C:${archive}`;
		borrowed.launched_sha256 = sha256('package');
		for (const [existing, message] of [
			[{ ...wanted, sha: 'f'.repeat(40) }, 'Fresh startup evidence belongs to another commit'],
			[{ ...wanted, package_sha256: OTHER }, 'Upgrade uses a different packaged executable'],
			[{ ...wanted, failures: ['one'] }, undefined],
			[{ ...wanted, native_startup: null }, 'Missing native Windows readiness evidence'],
			[elsewhere, 'The upgrade package was not the admitted executable'],
			[{ ...wanted, native_startup: borrowed }, 'Upgrade borrowed the fresh-startup nonce'],
			[{ ...wanted, compiled_upgrade: {} }, 'Compiled upgrade evidence is already owned']
		]) {
			assert.throws(
				() => join(summary, existing),
				(error) =>
					error instanceof assert.AssertionError &&
					(message === undefined || error.message.split('\n')[0] === message),
				message
			);
			assert.equal(fs.readFileSync(output, 'utf8'), JSON.stringify(existing));
		}
		assert.throws(() => join({ ...summary, launches: [] }), /warm launches are required/);
		for (const sha of [`${SHA}0`, `x${SHA}`])
			inFolder({ GITHUB_SHA: sha }, () =>
				assert.throws(() => join(summary), { message: 'Invalid commit' })
			);
		join(summary);
		assert.equal(
			fs.readFileSync(output, 'utf8'),
			`${JSON.stringify({ ...wanted, compiled_upgrade: summary })}\n`
		);
	});
});

test('records are read one by one from every folder, by their exact name', () => {
	inFolder({}, (at, folder) => {
		for (const name of ['b/deep', 'a']) fs.mkdirSync(at(name), { recursive: true });
		write(at('a/evidence.json'), 1);
		write(at('b/deep/evidence.json'), 2);
		write(at('b/cold-bootstrap-evidence.json'), 3);
		write(at('b/guardian-evidence.json'), 4);
		write(at('other.json'), 5);
		assert.deepEqual(readEvidence(folder), [1, 2]);
		assert.deepEqual(readColdBootstrapEvidence(folder), [3]);
		assert.deepEqual(readGuardianEvidence(folder), [4]);
	});
});
