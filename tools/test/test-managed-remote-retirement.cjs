// tools/test/test-managed-remote-retirement.cjs

/** Exercise the actual managed fixture accept/retirement bodies on owned TCP. */
'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { testPath } = require('../lib/drivers/driver-tests.cjs');
const { spawnSync } = require('node:child_process');

// Execute the actual C#-assembled PAC expressions without networking or certificates.
const vm = require('node:vm');
const fixtureSource = fs.readFileSync(
	path.join(
		__dirname,
		'../../apps/ergoptia/src/windows/tests/fixtures/core/managed_remote_transport.ps1'
	),
	'utf8'
);
function fixturePacExpression(name) {
	const matches = [
		...fixtureSource.matchAll(
			new RegExp(`string ${name} = ([\\s\\S]*?);\\s*\\n\\s*Reply\\(stream,`, 'g')
		)
	];
	assert.equal(matches.length, 1, 'The real fixture PAC assembly must be unique and present.');
	return matches[0][1];
}
const fixturePorts = {
	TlsPort: 45123,
	ProxyPort: 45124,
	SecondProxyPort: 45125,
	RefusalProxyPort: 45126
};
const fixtureAuthorities = {
	owned: `https://managed-fixture.invalid:${fixturePorts.TlsPort}`,
	origin: `https://managed-fixture.invalid:${fixturePorts.TlsPort}`,
	redirected: `https://updater-redirect.managed-fixture.invalid:${fixturePorts.TlsPort}`,
	refused: `https://updater-refusal.managed-fixture.invalid:${fixturePorts.TlsPort}`
};
for (const [name, rows] of [
	[
		'updaterScript',
		[
			['managed-fixture.invalid', fixtureAuthorities.owned, '/updater/start', 45124],
			[
				'updater-redirect.managed-fixture.invalid',
				fixtureAuthorities.redirected,
				'/updater/good?marker=staging-fixture',
				45125
			],
			['updater-refusal.managed-fixture.invalid', fixtureAuthorities.refused, '/updater/407', 45126]
		]
	],
	[
		'script',
		[
			[
				'managed-fixture.invalid',
				fixtureAuthorities.origin,
				'/v1/chat/completions?marker=managed-network-fixture',
				45124
			]
		]
	]
]) {
	// The vm bounds stop a runaway PAC only: on a loaded host the watchdog fired
	// after 100 ms even for a trivial script (2026-12-19).
	const emitted = vm.runInNewContext(
		fixturePacExpression(name),
		{
			...fixturePorts,
			...fixtureAuthorities
		},
		{ timeout: HANG_BOUND_MS }
	);
	assert.equal(typeof emitted, 'string');
	const context = vm.createContext({});
	vm.runInContext(emitted, context, { timeout: HANG_BOUND_MS });
	for (const [host, authority, suffix, port] of rows) {
		for (const url of [authority + '/', authority, authority + suffix]) {
			context.requestUrl = url;
			context.requestHost = host;
			assert.equal(
				vm.runInContext('FindProxyForURL(requestUrl, requestHost)', context, {
					timeout: HANG_BOUND_MS
				}),
				`PROXY 127.0.0.1:${port}`,
				`${name}: exact owned HTTPS authority must select its relay without a path`
			);
		}
		for (const [url, requestHost] of [
			[authority + suffix, 'foreign.invalid'],
			[authority.replace(':45123', ':45122') + suffix, host],
			[authority.replace('https:', 'http:') + suffix, host],
			[authority.replace('https://', 'https://user@') + suffix, host],
			[authority + '.foreign.invalid/', host],
			[`https://${host}.foreign.invalid:45123/`, host]
		]) {
			context.requestUrl = url;
			context.requestHost = requestHost;
			assert.equal(
				vm.runInContext('FindProxyForURL(requestUrl, requestHost)', context, {
					timeout: HANG_BOUND_MS
				}),
				'PROXY refused.invalid:9',
				`${name}: foreign authority cannot acquire an owned relay`
			);
		}
	}
}
const managedTransportTest = testPath(
	'windows/tests/unit/updater/engine/test_managed_transport.ahk'
);
const updaterSource = fs.readFileSync(managedTransportTest, 'utf8');
assert.ok(
	updaterSource.includes(
		'this.Path == "/updater/407" ? "updater-refusal.managed-fixture.invalid" : "managed-fixture.invalid"'
	)
);
for (const host of [
	'updater-redirect.managed-fixture.invalid',
	'updater-refusal.managed-fixture.invalid'
]) {
	assert.ok(
		fixtureSource.includes(`Encoding.ASCII.GetBytes("${host}")`),
		'Every updater authority has an exact certificate SAN.'
	);
}
assert.ok(fixtureSource.includes('Location: https://updater-redirect.managed-fixture.invalid:'));
assert.ok(fixtureSource.includes('CONNECT updater-redirect.managed-fixture.invalid:'));
assert.ok(fixtureSource.includes('CONNECT updater-refusal.managed-fixture.invalid:'));
assert.ok(fixtureSource.includes('first == "GET /updater/good?marker=staging-fixture HTTP/1.1"'));
assert.ok(fixtureSource.includes('first == "GET /updater/slow HTTP/1.1"'));
console.log(
	'PASS: real fixture PAC assemblies retain bounded HTTPS authorities and foreign refusal.'
);

stagingCleanupControls();

// Execute only the parsed output-factory assignments, with an inert local helper.
// PowerShell closure scope is shared by both runtimes; no updater worker runs.
const closureRuntime =
	process.platform === 'win32'
		? path.join(process.env.SystemRoot, 'System32/WindowsPowerShell/v1.0/powershell.exe')
		: 'pwsh';
const closureResult = spawnSync(
	closureRuntime,
	[
		'-NoProfile',
		'-NonInteractive',
		'-File',
		path.join(__dirname, 'test_updater_staging_closure.ps1'),
		'-WorkerSourcePath',
		path.join(__dirname, '../../apps/ergoptia/src/windows/vendor/ergopti_updater_staging.ps1')
	],
	{ encoding: 'utf8', windowsHide: true, maxBuffer: 65536 }
);
assert.ifError(closureResult.error);
assert.equal(closureResult.status, 0, closureResult.stdout + closureResult.stderr);
assert.equal(closureResult.stderr, '');
assert.equal(
	closureResult.stdout.trim(),
	'PASS: actual staging closure checks=6 native=0 network=0 output_io=0'
);
console.log(closureResult.stdout.trim());

if (process.platform !== 'win32') {
	console.log('SKIP: managed fixture retirement requires Windows PowerShell and owned loopback.');
	process.exit(0);
}

const powershell = path.join(
	process.env.SystemRoot,
	'System32/WindowsPowerShell/v1.0/powershell.exe'
);
assert.ok(fs.existsSync(powershell), 'The real Windows PowerShell runtime is required.');
// The staging sidecar is exercised with actual generated source and explicit
// observation functions only; this does not qualify HTTP, TLS or certificate stores.
const os = require('node:os');
/** Retire only the exact fixture namespace after a known synchronous terminal. */
function retireStagingObservation(directory, terminal, files = fs, routeShapes = false) {
	if (
		!terminal ||
		terminal.error ||
		terminal.signal != null ||
		!Number.isInteger(terminal.status)
	) {
		return 'retained_unknown_terminal';
	}
	try {
		const directoryStat = files.lstatSync(directory);
		if (!directoryStat.isDirectory() || directoryStat.isSymbolicLink())
			return 'retained_unexpected_type';
		const entries = files.readdirSync(directory);
		if (typeof routeShapes !== 'boolean') return 'retained_unexpected_entries';
		const owned = ['pure-fact.json'];
		if (routeShapes) {
			// The six closed route-shape controls publish only these exclusive names.
			for (let ordinal = 1; ordinal <= 6; ordinal++) owned.push(`route-shape-${ordinal}.json`);
		}
		if (entries.length > owned.length || entries.some((name) => !owned.includes(name))) {
			return 'retained_unexpected_entries';
		}
		// Check the complete cohort before unlinking its first exact owned member.
		for (const name of entries) {
			const factStat = files.lstatSync(path.join(directory, name));
			if (!factStat.isFile() || factStat.isSymbolicLink()) return 'retained_unexpected_type';
		}
		for (const name of entries) files.unlinkSync(path.join(directory, name));
		files.rmdirSync(directory);
		return 'closed';
	} catch {
		return 'retained_cleanup_refused';
	}
}

/** A cleanup/report failure never replaces the exact original test failure. */
function finishStagingObservation(
	directory,
	terminal,
	assertions,
	report = console.error,
	files = fs,
	routeShapes = false
) {
	let failed = false;
	let primary;
	try {
		assertions();
	} catch (error) {
		failed = true;
		primary = error;
	}
	const cleanup = retireStagingObservation(directory, terminal, files, routeShapes);
	finishStagingObservation.lastCleanupStatus = cleanup;
	finishStagingObservation.lastReportStatus = 'not_required';
	if (cleanup !== 'closed') {
		try {
			report('STAGING_OBSERVATION_CLEANUP status=' + cleanup);
			finishStagingObservation.lastReportStatus = 'reported';
		} catch (reportFailure) {
			finishStagingObservation.lastReportStatus = 'unavailable';
			if (!failed) throw reportFailure;
		}
		if (!failed) throw new Error('Staging observation cleanup refused: ' + cleanup);
	}
	if (failed) throw primary;
}

// BEGIN owned-output inert controls
// Run the actual authenticated copy owner with MemoryStream and closed route ports.
const ownedOutputResult = spawnSync(
	powershell,
	[
		'-NoLogo',
		'-NoProfile',
		'-NonInteractive',
		'-File',
		path.join(__dirname, 'test_updater_owned_output.ps1'),
		'-Module',
		path.join(__dirname, '../../apps/ergoptia/src/windows/vendor/ergopti_updater_download.ps1')
	],
	{ encoding: 'utf8', windowsHide: true, maxBuffer: 65536, timeout: HANG_BOUND_MS }
);
assert.ifError(ownedOutputResult.error);
assert.equal(ownedOutputResult.status, 0, ownedOutputResult.stdout + ownedOutputResult.stderr);
assert.equal(ownedOutputResult.stderr, '');
assert.deepEqual(ownedOutputResult.stdout.trim().split(/\r?\n/), [
	'PASS default',
	'PASS owned',
	'PASS bad-identity',
	'PASS withdrawn',
	'PASS withdraw-before-copy',
	'PASS route-refused',
	'RESULT passed=6 failed=0 native_requests=0 filesystem_operations=0'
]);
// END owned-output inert controls

// BEGIN Ollama acquisition inert controls
// The registered models invoke actual source bodies with closed native/route ports.
const ollamaModuleRoot = path.join(__dirname, '../../apps/ergoptia/src/windows/ai/engine');
const ollamaSourceFixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ollama-source-model-'));
try {
	for (const name of [
		'ergopti_updater_download.ps1',
		'ergopti_network_routes.ps1',
		'ergopti_windows_proxy_config.ps1',
		'ergopti_native_proxy_ex.ps1',
		'ergopti_network_pac.ps1',
		'ergopti_winhttp_transport.ps1'
	]) {
		fs.writeFileSync(
			path.join(ollamaSourceFixture, name),
			'function Read-TestSourceRoot { return $PSScriptRoot }\n'
		);
	}
	for (const [script, parameters, count, debt] of [
		[
			'test_ollama_managed_acquisition.ps1',
			['-Library', path.join(ollamaModuleRoot, 'ollama/ollama_managed_acquisition.ps1')],
			7,
			''
		],
		[
			'test_ollama_archive_progress.ps1',
			['-Library', path.join(ollamaModuleRoot, 'ollama/ollama_managed_acquisition.ps1')],
			3,
			''
		],
		[
			'test_ollama_acquisition_source.ps1',
			[
				'-Source',
				path.join(ollamaModuleRoot, 'ollama/ollama_download_archive.ps1'),
				'-FixtureRoot',
				ollamaSourceFixture
			],
			4,
			''
		],
		[
			'test_ollama_acquisition_owner.ps1',
			[
				'-Source',
				path.join(ollamaModuleRoot, 'ollama/ollama_download_archive.ps1'),
				'-ManagedSource',
				path.join(ollamaModuleRoot, 'ollama/ollama_managed_files.ps1')
			],
			8,
			[
				'Archive entry retains exact final closure debt.',
				'Archive entry original deadline expired after exact closure.'
			].join('\n')
		]
	]) {
		const observed = spawnSync(
			powershell,
			[
				'-NoLogo',
				'-NoProfile',
				'-NonInteractive',
				'-File',
				path.join(__dirname, script),
				...parameters
			],
			{ encoding: 'utf8', windowsHide: true, maxBuffer: 65536, timeout: HANG_BOUND_MS }
		);
		assert.ifError(observed.error);
		assert.equal(observed.status, 0, observed.stdout + observed.stderr);
		assert.equal(
			observed.stderr.trim().replace(/\r\n/g, '\n'),
			debt,
			'Only the injected exact closure refusal may emit its fixed diagnostic.'
		);
		const rows = observed.stdout.trim().split(/\r?\n/);
		assert.equal(rows.length, count + 1, 'Every registered inert case must execute exactly once.');
		assert.ok(rows.slice(0, -1).every((row) => row.startsWith('PASS ')));
		assert.equal(
			rows.at(-1),
			`RESULT passed=${count} failed=0` +
				(script === 'test_ollama_managed_acquisition.ps1' ? ' native=0 network=0 filesystem=0' : '')
		);
	}
} finally {
	const resolvedFixture = path.resolve(ollamaSourceFixture);
	assert.equal(path.dirname(resolvedFixture), path.resolve(os.tmpdir()));
	assert.ok(path.basename(resolvedFixture).startsWith('ergopti-ollama-source-model-'));
	fs.rmSync(resolvedFixture, { recursive: true, force: true });
}
// END Ollama acquisition inert controls

const stagingOwned = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-staging-observation-'));
const stagingResult = spawnSync(
	powershell,
	[
		'-NoProfile',
		'-NonInteractive',
		'-ExecutionPolicy',
		'Bypass',
		'-File',
		path.join(__dirname, 'test_updater_staging_observation.ps1'),
		'-WorkerSourcePath',
		path.join(__dirname, '../../apps/ergoptia/src/windows/vendor/ergopti_updater_staging.ps1'),
		'-FixturePath',
		managedTransportTest,
		'-HelperPath',
		path.join(
			__dirname,
			'../../apps/ergoptia/src/windows/tests/fixtures/updater/updater_staging_diagnostic.ps1'
		),
		'-OwnedDirectory',
		stagingOwned
	],
	{ encoding: 'utf8', windowsHide: true, maxBuffer: 65536 }
);
finishStagingObservation(
	stagingOwned,
	stagingResult,
	() => {
		assert.ifError(stagingResult.error);
		assert.equal(stagingResult.status, 0, stagingResult.stdout + stagingResult.stderr);
		assert.equal(stagingResult.stderr, '');
		assert.equal(
			stagingResult.stdout.trim(),
			'PASS: staging observation checks=18 native_watch=0 network=0 certificate=0'
		);
	},
	console.error,
	fs,
	true
);

// Exercise only the actual bundled digest/integrity region with module
// autoload disabled: no download, TLS, certificate store or resident driver.
const digestOwned = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-staging-digest-'));
const digestResult = spawnSync(
	powershell,
	[
		'-NoProfile',
		'-NonInteractive',
		'-ExecutionPolicy',
		'Bypass',
		'-File',
		path.join(__dirname, 'test_updater_staging_digest.ps1'),
		'-WorkerSourcePath',
		path.join(__dirname, '../../apps/ergoptia/src/windows/vendor/ergopti_updater_staging.ps1'),
		'-OwnedFilePath',
		path.join(digestOwned, 'pure-fact.json')
	],
	{ encoding: 'utf8', windowsHide: true, maxBuffer: 65536 }
);
finishStagingObservation(digestOwned, digestResult, () => {
	assert.ifError(digestResult.error);
	assert.equal(digestResult.status, 0, digestResult.stdout + digestResult.stderr);
	assert.equal(digestResult.stderr, '');
	assert.equal(
		digestResult.stdout.trim(),
		'PASS: actual staging digest checks=6 network=0 certificate=0'
	);
});

const script = path.join(__dirname, 'test_managed_remote_retirement.ps1');
const result = spawnSync(
	powershell,
	['-NoLogo', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', script],
	{ encoding: 'utf8', windowsHide: true }
);
assert.ifError(result.error);
assert.equal(result.status, 0, result.stdout + result.stderr);
assert.equal(result.stderr, '', 'The real fixture body compilation and execution must be quiet.');
assert.deepEqual(result.stdout.trim().split(/\r?\n/), [
	'PASS admitted-client exact close and retirement',
	'PASS late-client admission refusal and retirement'
]);
console.log(
	'PASS: actual fixture bodies retire admitted clients and reject late accepted clients.'
);

const tlsPhaseResult = spawnSync(
	powershell,
	[
		'-NoLogo',
		'-NoProfile',
		'-NonInteractive',
		'-ExecutionPolicy',
		'Bypass',
		'-File',
		path.join(__dirname, 'test_managed_remote_tls_initialization.ps1'),
		'-FixturePath',
		path.join(
			__dirname,
			'../../apps/ergoptia/src/windows/tests/fixtures/core/managed_remote_transport.ps1'
		)
	],
	{ encoding: 'utf8', windowsHide: true }
);
assert.ifError(tlsPhaseResult.error);
assert.equal(tlsPhaseResult.status, 0, tlsPhaseResult.stdout + tlsPhaseResult.stderr);
assert.equal(tlsPhaseResult.stderr, '', 'The actual native TLS phase producer must be quiet.');
assert.deepEqual(tlsPhaseResult.stdout.trim().split(/\r?\n/), [
	'PASS native TLS phase is read-only and initially unentered',
	'PASS native TLS precondition refusal retains its phase and original error'
]);
console.log(
	'PASS: actual native TLS initialization reports its closed phase without changing refusal.'
);

/** Exercise the actual cleanup owner without a process or filesystem mutation. */
function stagingCleanupControls() {
	const directory = '/owned-staging-control';
	const terminal = { status: 0, signal: null, error: null };
	const cohort = [
		'pure-fact.json',
		...Array.from({ length: 6 }, (_, i) => `route-shape-${i + 1}.json`)
	];
	function files(entries, wrongType) {
		const removed = [];
		return {
			removed,
			lstatSync(filename) {
				return {
					isDirectory: () => filename === directory,
					isFile: () => filename !== directory && filename !== wrongType,
					isSymbolicLink: () => false
				};
			},
			readdirSync: () => entries,
			unlinkSync: (filename) => removed.push(filename),
			rmdirSync: (filename) => removed.push(filename)
		};
	}
	let port = files(cohort);
	assert.equal(retireStagingObservation(directory, terminal, port, true), 'closed');
	assert.deepEqual(port.removed, [...cohort.map((name) => path.join(directory, name)), directory]);
	port = files(cohort);
	assert.equal(retireStagingObservation(directory, terminal, port), 'retained_unexpected_entries');
	assert.equal(
		port.removed.length,
		0,
		'the digest owner cannot acquire route-shape deletion authority'
	);
	port = files([...cohort, 'foreign.json']);
	assert.equal(
		retireStagingObservation(directory, terminal, port, true),
		'retained_unexpected_entries'
	);
	assert.equal(port.removed.length, 0, 'unexpected entries preserve the complete namespace');
	port = files(cohort, path.join(directory, cohort[6]));
	assert.equal(
		retireStagingObservation(directory, terminal, port, true),
		'retained_unexpected_type'
	);
	assert.equal(port.removed.length, 0, 'late wrong type refuses before the first unlink');
	port = files(cohort);
	assert.equal(
		retireStagingObservation(directory, { status: null }, port, true),
		'retained_unknown_terminal'
	);
	assert.equal(port.removed.length, 0, 'unknown terminal cannot authorize cleanup');
	const primary = new Error('controlled primary');
	assert.throws(
		() =>
			finishStagingObservation(
				directory,
				terminal,
				() => {
					throw primary;
				},
				() => {},
				files(cohort),
				true
			),
		(error) => error === primary,
		'physical cleanup cannot replace the primary assertion'
	);
}
