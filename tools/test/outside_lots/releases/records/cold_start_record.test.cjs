// tools/test/outside_lots/releases/records/cold_start_record.test.cjs

/**
 * ==============================================================================
 * MODULE: Cold Start Record Refusals Test
 * DESCRIPTION:
 * A Mac without any Python must install the local AI by itself. The record of
 * that proof says which programs were hidden, which sources ran and how the
 * worker ended; every field of it, changed alone, is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const {
	recordColdMac,
	verifyColdBootstrap,
	verifyColdBootstrapRecords,
	verifyMacCells
} = require('../../../desktop-ci-evidence.cjs');
const repoPaths = require('../../../../lib/repo-paths.cjs');
const roles = require('../../../../ci/verdicts/macos-stage-roles.cjs');
const {
	ABSENT,
	SHA,
	changed,
	digestOf,
	refusesEach,
	sha256
} = require('../../support/evidence_records.cjs');

const HIDDEN = [
	'/Library/Frameworks/Python.framework/Versions/Current/bin/python3',
	'/opt/homebrew/bin/python3',
	'/opt/homebrew/bin/uv',
	'/usr/bin/python3',
	'/usr/bin/uv',
	'/usr/local/bin/python3',
	'/usr/local/bin/uv'
];
const SOURCES = [
	'common/ai/data/managed_python_release.json',
	'common/core/lifecycle/engine/core/native_pty_receipt.lua',
	'common/core/network/adapters/python_network_proxy_policy.py',
	'common/core/network/data/download_retry.json',
	'common/core/network/data/proxy_policy.json',
	'common/core/text/data/identifiers.sh',
	'macos/ai/adapters/native_bootstrap_pty.lua',
	'macos/ai/adapters/python_interpreter.lua',
	'macos/ai/engine/ensure-mlx-deps.sh',
	'macos/ai/engine/local_servers/mlx_deps_checker.lua',
	'macos/ai/engine/managed-python-downloads.json',
	'macos/ai/engine/managed-python-release.sh',
	'macos/ai/engine/managed_bootstrap_http.py',
	'macos/ai/engine/network-retry.sh',
	'macos/ai/engine/uv-release.sh',
	'macos/core/network/adapters/native_http.py',
	'macos/pyproject.toml',
	'macos/uv.lock'
];
const DIAGNOSTICS = ['lua', 'py'].map((kind) =>
	repoPaths.expand(`{tools}/diagnostics/macos_cold_bootstrap.${kind}`)
);
const NONCE = '01234567-89ab-cdef-0123-456789abcdef';

/** The sandbox profile that hides these programs. */
const profileOf = (paths) =>
	`(version 1)\n(allow default)\n(deny file-read* process-exec\n${paths
		.map((one) => `  (literal ${JSON.stringify(one)})\n`)
		.join('')})\n`;

/** A program of the system that was hidden for real. */
const denial = (name = '/usr/bin/python3') => ({
	path: name,
	sha256: '3'.repeat(64),
	device: '27',
	inode: '123',
	bytes: 1234,
	read_denied: true,
	native: true,
	exec_denied: true
});

/** The receipt of a cold start that installed the runtime by itself. */
function receipt() {
	const sources = Object.fromEntries(
		SOURCES.map((name) => [name, digestOf(repoPaths.expand(`{ergoptia}/src/${name}`))])
	);
	return {
		version: 1,
		status: 'passed',
		sha: SHA,
		build_commit: SHA,
		platform: 'darwin',
		architecture: 'arm64',
		runtime_environment: 'controlled isolated cold environment',
		signature_verified: true,
		uv: 'uv 0.13.17',
		python: '3.11.18',
		imports: 'passed',
		helpers_retired: true,
		cleanup: true,
		managed_runtime_isolated_exec: true,
		launcher_sha256: '1'.repeat(64),
		hammerspoon_sha256: '2'.repeat(64),
		official_hammerspoon: {
			version: '1.1.1',
			sha256: '11bb1c90faf5427f37c7bd4fe7eab9774ae43e1d5cb020c5b3088dac32849efa',
			bytes: 9704557
		},
		sources,
		diagnostics: Object.fromEntries(DIAGNOSTICS.map((name) => [name, digestOf(name)])),
		fingerprint: `${sources['macos/pyproject.toml']}:${sources['macos/uv.lock']}`,
		isolation: {
			profile_sha256: sha256(profileOf(HIDDEN)),
			paths: HIDDEN,
			host_files_preserved: true,
			observations: [denial()]
		},
		caller: {
			version: 1,
			success: true,
			state: 'ready',
			runtime_installed: true,
			runtime: 'native Hammerspoon',
			tasks: 1,
			absent_python_selected: true,
			python_resolver: 'unmodified production resolver',
			python_state: 'python_missing',
			native_python_candidates_count: 0,
			receipt_retired: true,
			receipt_removed: true,
			worker_status: 0,
			denied_runtime_paths: HIDDEN,
			source_sha256: sources['macos/ai/engine/ensure-mlx-deps.sh'],
			native_cli: ['--managed-pty-worker', '1800000'],
			worker_pid: 123,
			receipt_path: '/private/owned/receipt',
			nonce: NONCE,
			physical_receipt: {
				version: 1,
				nonce: NONCE,
				state: 'retired',
				group_retired: true,
				guardian_reaped: true,
				pty_eof: true,
				handles_closed: true,
				status_valid: true,
				exit_status: 0,
				worker_status: 0,
				source_admitted: true
			}
		}
	};
}

/** Changes the hidden programs everywhere the record names them. */
function hiding(paths) {
	const record = receipt();
	Object.assign(record.isolation, { paths, profile_sha256: sha256(profileOf(paths)) });
	record.caller.denied_runtime_paths = paths;
	return record;
}

const admit = (record) => verifyColdBootstrap(record, SHA);
/** A refusal by its first line. */
const saying = (sentence) => (error) =>
	error instanceof assert.AssertionError &&
	(sentence === undefined || error.message.split('\n')[0] === sentence);

test('the start, its sources and its programs are the ones of this commit', () => {
	const differs = (key) => `Native cold bootstrap differs: ${key}`;
	const census = 'Cold bundled source census differs';
	const diagnostics = 'Cold diagnostic source census differs';
	const healthy = receipt();
	const scalars = Object.keys(healthy).slice(0, 14);
	refusesEach(admit, healthy, [
		['', null, 'Missing native cold bootstrap receipt'],
		['', 'text', 'Missing native cold bootstrap receipt'],
		...scalars.map((key) => [key, 'other', differs(key)]),
		...['launcher_sha256', 'hammerspoon_sha256'].flatMap((key) => [
			[key, `x${'1'.repeat(64)}`],
			[key, `${'1'.repeat(64)}x`]
		]),
		['official_hammerspoon.version', '1.1.0'],
		['official_hammerspoon.sha256', '1'.repeat(64)],
		['official_hammerspoon.bytes', 1],
		['sources', { ...healthy.sources, more: '1' }, census],
		...SOURCES.flatMap((name) => {
			const { [name]: _dropped, ...rest } = healthy.sources;
			return [
				['sources', rest, census],
				['sources', { ...healthy.sources, [name]: '1' }, `Stale cold bundled source: ${name}`]
			];
		}),
		['diagnostics', { ...healthy.diagnostics, more: '1' }, diagnostics],
		...DIAGNOSTICS.flatMap((name) => {
			const { [name]: _dropped, ...rest } = healthy.diagnostics;
			return [
				['diagnostics', rest, diagnostics],
				['diagnostics', { ...healthy.diagnostics, [name]: '1' }, 'Stale cold diagnostic source']
			];
		}),
		[
			'fingerprint',
			`${healthy.sources['macos/uv.lock']}:${healthy.sources['macos/pyproject.toml']}`
		]
	]);
	for (const sha of [`${SHA}0`, `x${SHA}`])
		assert.throws(
			() => verifyColdBootstrap({ ...healthy, sha, build_commit: sha }, sha),
			assert.AssertionError
		);
});

test('the programs of the system were hidden, all of them and nothing by mistake', () => {
	const healthy = receipt();
	const fixed = 'Missing fixed native runtime denial';
	const order = 'Runtime denial paths differ or duplicate';
	const isolation = (field, ...rest) => [`isolation.${field}`, ...rest];
	refusesEach(admit, healthy, [
		...Object.keys(healthy.isolation).map((key) => isolation(key, ABSENT)),
		isolation('more', 1),
		isolation('host_files_preserved', false, 'Host runtimes were not preserved'),
		isolation('paths', 'text'),
		isolation('paths', HIDDEN.toReversed(), order),
		isolation('profile_sha256', '1'.repeat(64), 'Native sandbox profile differs')
	]);
	assert.throws(
		() => admit(hiding(HIDDEN.slice(1))),
		saying('The expression evaluated to a falsy value:')
	);
	assert.throws(() => admit(hiding([HIDDEN[0], ...HIDDEN])), saying(order));
	for (const dropped of HIDDEN) {
		const others = [...HIDDEN.filter((one) => one !== dropped), '/zzz'].sort();
		assert.throws(() => admit(hiding(others)), saying(fixed), dropped);
	}
	for (const odd of ['relative', '/a\nb', '/a\rb', '/a\0b'])
		assert.throws(() => admit(hiding([...HIDDEN, odd].sort())), saying('Invalid denial path'), odd);
	assert.throws(() => admit(hiding([...HIDDEN, 7])), saying());
	admit(hiding([...HIDDEN, '/zzz "quoted"'].sort()));
});

test('each hidden program was tried, and its identity is exact', () => {
	const healthy = receipt();
	const seen = (field, ...rest) => [`isolation.observations.0.${field}`, ...rest];
	const none = 'No genuine runtime denial probes';
	const twice = 'Unknown or duplicated stock runtime';
	const missing = 'Missing physical stock runtime identity';
	const canonical = 'Noncanonical physical identity';
	const list = 'isolation.observations';
	refusesEach(admit, healthy, [
		[list, 'text', none],
		[list, [], none],
		[list, [denial(), denial()], twice],
		[list, [denial('/usr/bin/other')], twice],
		...Object.keys(denial()).map((key) => seen(key, ABSENT)),
		seen('more', 1),
		seen('sha256', `x${'3'.repeat(64)}`),
		seen('sha256', `${'3'.repeat(64)}x`),
		...[0, -1, '1'].map((bytes) => seen('bytes', bytes, missing)),
		...['device', 'inode'].flatMap((field) => [
			seen(field, 27, 'Physical identity must be exact decimal text'),
			...['027', '0', '', '1x', 'x1', `1${'0'.repeat(20)}`].map((value) =>
				seen(field, value, canonical)
			),
			seen(field, '18446744073709551616', 'Physical identity exceeds uint64')
		]),
		seen('read_denied', false, 'Actual stock runtime read was not denied'),
		seen('native', 'yes'),
		seen('exec_denied', false, 'Native stock runtime exec denial differs'),
		[
			list,
			[{ ...denial(), native: false, exec_denied: false }],
			'No actual native stock executable denied'
		]
	]);
	admit(changed(healthy, 'isolation.observations.0.inode', '18446744073709551615'));
	admit(changed(healthy, 'isolation.observations.0.bytes', 1));
	const word = { ...denial(), native: 'yes', exec_denied: 'yes' };
	assert.throws(() => admit(changed(healthy, list, [word])), saying());
	const script = { ...denial('/usr/bin/uv'), native: false, exec_denied: false };
	admit(changed(healthy, list, [script, denial()]));
});

test('the installed application started the worker and saw it end', () => {
	const healthy = receipt();
	const caller = (field, ...rest) => [`caller.${field}`, ...rest];
	const incomplete = (key) => `Incomplete cold native caller: ${key}`;
	const closure = 'Cold native PTY physical closure is incomplete';
	const [head, ...tail] = NONCE.split('-');
	refusesEach(admit, healthy, [
		...Object.keys(healthy.caller)
			.slice(0, 13)
			.map((key) => caller(key, 'other', incomplete(key))),
		caller('error', 'one', 'Cold caller reported an error'),
		caller('ui_failure', 'one', 'Cold caller reported an error'),
		caller('denied_runtime_paths', [], 'Hammerspoon inherited another sandbox'),
		caller('source_sha256', '1'.repeat(64)),
		caller('native_cli', ['--managed-pty-worker']),
		caller('native_cli', ['--managed-pty-worker', '1']),
		...[0, -1, '123'].map((pid) => caller('worker_pid', pid)),
		caller('receipt_path', 7),
		...['relative', '/a\nb', '/a\rb', '/a\0b'].map((value) => caller('receipt_path', value)),
		...[`x${NONCE}`, `${NONCE}x`, [`${head}0`, ...tail].join('-'), NONCE.replace(/-/g, '')].map(
			(value) => caller('nonce', value)
		),
		...Object.keys(healthy.caller.physical_receipt).flatMap((key) => [
			caller(`physical_receipt.${key}`, 'other', closure),
			caller(`physical_receipt.${key}`, ABSENT, closure)
		])
	]);
	admit(changed(healthy, 'caller.worker_pid', 1));
	for (const nonce of [`x${NONCE}`, `${NONCE}x`, 'text']) {
		const record = changed(healthy, 'caller.nonce', nonce);
		record.caller.physical_receipt.nonce = nonce;
		assert.throws(() => admit(record), saying(), nonce);
	}
	const loud = changed(healthy, 'caller.nonce', NONCE.toUpperCase());
	admit(changed(loud, 'caller.physical_receipt.nonce', NONCE.toUpperCase()));
});

const record = (runner) => ({
	schema_version: 1,
	contract: 'macos-native-cold-bootstrap-v1',
	runner,
	sha: SHA,
	receipt: receipt()
});

test('each planned Mac leaves one cold record, no other does', () => {
	const [first, second] = roles.launchRunners();
	const runners = Object.freeze([second, first]);
	const planned = 'Invalid expected cold bootstrap runners';
	const listed = 'Missing, duplicate or unexpected cold bootstrap evidence';
	verifyColdBootstrapRecords([record(first), record(second)], SHA, runners);
	for (const given of [undefined, 'text', [], [first, first], [first, 'a stranger']])
		assert.throws(
			() => verifyColdBootstrapRecords([record(first)], SHA, given),
			saying(planned),
			String(given)
		);
	const judge = (records) => verifyColdBootstrapRecords(records, SHA, [first]);
	refusesEach(
		judge,
		[record(first)],
		[
			['', undefined, 'Missing cold bootstrap evidence'],
			['', [], listed],
			['', [null], listed],
			['', [record(first), record(first)], listed],
			['', [record(second)], listed],
			['0.more', 1],
			...['schema_version', 'contract', 'sha'].flatMap((key) => [
				[`0.${key}`, ABSENT],
				[`0.${key}`, 'other']
			]),
			['0.receipt', ABSENT],
			['0.receipt.status', 'failed', 'Native cold bootstrap differs: status']
		]
	);
	const cell = {
		role: 'cold-bootstrap-native',
		architecture: 'arm64',
		runner: first,
		scenario: ''
	};
	assert.throws(
		() => verifyMacCells([cell], { evidence: [], coldBootstrap: [], guardian: [] }, SHA),
		saying(listed)
	);
	assert.throws(
		() =>
			verifyMacCells([cell], { evidence: [], coldBootstrap: [record(first)], guardian: [] }, SHA),
		saying('No expected launch scenarios')
	);
});

test('a cold record is written for a planned Mac, once its receipt is admitted', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-cold-record-'));
	const names = ['GITHUB_SHA', 'MACOS_STAGE_RUNNER'];
	const before = names.map((name) => process.env[name]);
	const [source, output] = ['receipt.json', 'cold.json'].map((name) => path.join(folder, name));
	try {
		const [runner] = roles.launchRunners();
		Object.assign(process.env, { GITHUB_SHA: SHA, MACOS_STAGE_RUNNER: 'a stranger' });
		fs.writeFileSync(source, JSON.stringify(receipt()));
		assert.throws(
			() => recordColdMac(source, output),
			saying('Cold receipt from a foreign runner')
		);
		process.env.MACOS_STAGE_RUNNER = runner;
		fs.writeFileSync(source, JSON.stringify({ ...receipt(), cleanup: false }));
		assert.throws(
			() => recordColdMac(source, output),
			saying('Native cold bootstrap differs: cleanup')
		);
		assert.equal(fs.existsSync(output), false);
		fs.writeFileSync(source, JSON.stringify(receipt()));
		recordColdMac(source, output);
		assert.equal(fs.readFileSync(output, 'utf8'), `${JSON.stringify(record(runner))}\n`);
	} finally {
		names.forEach((name, index) => {
			if (before[index] === undefined) delete process.env[name];
			else process.env[name] = before[index];
		});
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
