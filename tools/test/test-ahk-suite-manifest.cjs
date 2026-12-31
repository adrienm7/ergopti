// tools/test/test-ahk-suite-manifest.cjs

'use strict';

const { expand: repoPath, abs: repoAbs, rel: repoRel } = require('#paths');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { validateAhkSuiteManifest } = require('./validate-ahk-suite-manifest.cjs');
const pipeline = require('./ci-pipeline.cjs');
const { partitionLocalShadowOutput } = require('./support/ahk-local-shadow-output.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

// Hosted logs may be unavailable independently of check-run annotations.
// A source-contract or fixture assertion must remain diagnosable as well.
process.on('uncaughtException', (error) => {
	if (process.env.GITHUB_ACTIONS === 'true') {
		const message = String(error.stack || error.message)
			.replaceAll('%', '%25')
			.replaceAll('\r', '%0D')
			.replaceAll('\n', '%0A');
		console.log(`::error::AHK suite contract failed: ${message}`);
	}
	console.error(error);
	process.exitCode = 1;
});

// A completed TAP receipt cannot compensate for a missing native exit receipt.
// Start-Process without -Wait must retain its handle before the child exits.
// The shared TAP writer permits the explicit incremental follower. Raw readers
// remain prohibited while it is alive; only final decoder drain waits for exit.
function assertPostExitTranscript(script, name) {
	const code = script.replace(/^\s*#.*$/gm, '');
	const launch = code.indexOf('$proc = Start-Process');
	const joined = code.indexOf('$proc.WaitForExit()', launch);
	assert.ok(launch >= 0 && joined > launch, `${name}: join the owned writer before reading`);
	assert.doesNotMatch(
		code.slice(0, joined),
		/Get-Content|FileStream|StreamReader|ReadLine|ReadAll|OpenRead/i,
		`${name}: no transcript reader may own the live receipt`
	);
	assert.match(
		code.slice(joined),
		/try \{ \$tapFollower\.Finish\(\) \| ForEach-Object \{ Write-Host \$_ \} \}/,
		`${name}: drain the remaining UTF-8 transcript after native exit`
	);
	assert.equal(code.split('$tapFollower.Finish()').length, 2, `${name}: drain exactly once`);
	assert.ok(code.indexOf('$tapFollower.Finish()') > joined, `${name}: no premature final drain`);
	assert.match(code, /New-AhkTapFollower -Path \$resultsFile/, `${name}: follow the original TAP`);
	assert.match(code, /try \{ \$tapFollower\.Poll\(\) \| ForEach-Object \{ Write-Host \$_ \} \}/);
	assert.match(
		code,
		/if \(\$null -ne \$tapFailure\) \{[\s\S]*?exit 2\n\}/,
		`${name}: progress read failures remain fatal after native evidence`
	);
}

// Native console output must not retain the hosted runner's undrained pipe.
function assertOwnedFileOutput(script, name, prefix) {
	const code = script.replace(/^\s*#.*$/gm, '');
	const launch = /\$proc = Start-Process[^\n]+/.exec(code);
	assert.ok(launch, `${name}: the exact asynchronous launch remains owned`);
	assert.match(
		launch[0],
		/-RedirectStandardOutput \$stdoutFile(?:\s|$)/,
		`${name}: stdout owns its capture`
	);
	assert.match(
		launch[0],
		/-RedirectStandardError \$stderrFile(?:\s|$)/,
		`${name}: stderr owns its capture`
	);
	for (const [variable, extension] of [
		['stdoutFile', 'stdout'],
		['stderrFile', 'stderr']
	]) {
		const assignment = `$${variable} = Join-Path $env:RUNNER_TEMP '${prefix}.${extension}.log'`;
		assert.ok(code.includes(assignment), `${name}: distinct private ${extension} capture path`);
		assert.ok(
			code.indexOf(assignment) < launch.index,
			`${name}: capture is assigned before launch`
		);
		assert.equal(
			[...code.matchAll(new RegExp('\\$' + variable + '\\s*=', 'g'))].length,
			1,
			`${name}: the capture owner is not rebound`
		);
	}
	assertPostExitTranscript(script, name);
	const joined = code.indexOf('$proc.WaitForExit()');
	assert.ok(
		code.indexOf('Get-Content -LiteralPath $stderrFile -Encoding utf8') > joined,
		`${name}: diagnostics are replayed only after native exit`
	);
}

const processReceipts = [];
for (const [job, name] of [
	['test-ahk', 'Run AHK test suite'],
	['e2e-ahk', 'Run E2E suite (Strategy A — pure engine injection)']
]) {
	const script = pipeline.runOf(pipeline.step(pipeline.job(job), name)).join('\n');
	const start =
		/\$proc = Start-Process[^\n]+\n([\s\S]*?)(?=\s*while \(-not \$proc\.HasExited\))/.exec(script);
	assert.ok(start, `${name}: asynchronous process start must exist`);
	assert.match(
		start[1],
		/\$null = \$proc\.Handle/,
		`${name}: retain the native handle before polling`
	);
	const finish = /\$proc\.WaitForExit\(\)\s*\n\s*\$exit = \$proc\.ExitCode/.exec(script);
	assert.ok(finish, `${name}: join the process before reading its exit receipt`);
	const prefix = job === 'test-ahk' ? 'windows-ahk-suite' : 'windows-ahk-e2e';
	assertOwnedFileOutput(script, name, prefix);
	const artifact = pipeline.step(
		pipeline.job(job),
		job === 'test-ahk' ? 'Publish AHK execution manifest' : 'Retain E2E native streams'
	);
	assert.equal(pipeline.stepField(artifact, 'if'), 'always()', `${name}: retain failed captures`);
	for (const extension of ['stdout', 'stderr'])
		assert.ok(
			artifact
				.replace(/^\s*#.*$/gm, '')
				.split('\n')
				.some((line) => line.trim() === '${{ runner.temp }}/' + prefix + '.' + extension + '.log'),
			`${name}: retain the complete ${extension} capture`
		);
	assertPostExitTranscript(script, name);
	processReceipts.push({ name, start: start[0], finish: finish[0] });
}

// Supplemental capture debt cannot bypass the mandatory full suite or lose failed bytes.
function assertSnapshot16Retention(jobBody) {
	const script = pipeline.runOf(pipeline.step(jobBody, 'Run AHK test suite')).join('\n');
	const supplemental = `node "\${{ github.workspace }}\\${repoRel('tools.test').replaceAll('/', '\\')}\\test-ahk-suite-manifest.cjs" --ahk $ahk`;
	assert.ok(script.includes(supplemental), 'Snapshot16: the actual preflight remains mandatory');
	assert.ok(
		script.includes(supplemental + '\nif ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }'),
		'Snapshot16: a supplemental refusal stops the native suite'
	);
	assert.ok(
		script.indexOf('$proc = Start-Process') > script.indexOf(supplemental),
		'Snapshot16: supplemental evidence never replaces the full native suite'
	);
	const artifact = pipeline.step(jobBody, 'Publish AHK execution manifest');
	assert.equal(pipeline.stepField(artifact, 'if'), 'always()', 'Snapshot16: retain early failures');
	assert.equal(pipeline.stepField(artifact, 'uses'), 'actions/upload-artifact@v4');
	assert.match(artifact, /^ {10}overwrite: true$/m);
	assert.match(artifact, /^ {10}if-no-files-found: warn$/m);
	const paths = /^ {10}path: \|\n((?: {12}[^\n]*\n?)*)/m.exec(artifact);
	assert.ok(paths, 'Snapshot16: retention belongs to the real upload path scalar');
	assert.equal(
		paths[1]
			.split('\n')
			.filter((line) => line === '            ${{ runner.temp }}/ergopti-snapshot16-*/**').length,
		1,
		'Snapshot16: retain all owned TAP, stdout, stderr, prefix and receipt files'
	);
}

{
	const jobBody = pipeline.job('test-ahk');
	assertSnapshot16Retention(jobBody);
	const changes = [
		['            ${{ runner.temp }}/ergopti-snapshot16-*/**\n', ''],
		[
			'${{ runner.temp }}/ergopti-snapshot16-*/**',
			'${{ github.workspace }}/ergopti-snapshot16-*/**'
		],
		['${{ runner.temp }}/ergopti-snapshot16-*/**', '${{ runner.temp }}/foreign-snapshot16-*/**'],
		[
			'      - name: Publish AHK execution manifest\n        if: always()\n',
			'      - name: Publish AHK execution manifest\n'
		],
		[
			'      - name: Publish AHK execution manifest\n        if: always()',
			'      - name: Publish AHK execution manifest\n        if: success()'
		],
		['      - name: Publish AHK execution manifest', '      - name: Foreign execution manifest'],
		['test-ahk-suite-manifest.cjs" --ahk $ahk', 'foreign-manifest.cjs" --ahk $ahk'],
		[
			'test-ahk-suite-manifest.cjs" --ahk $ahk\n          if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }',
			'test-ahk-suite-manifest.cjs" --ahk $ahk'
		]
	];
	for (const [before, after] of changes) {
		const changed = jobBody.replace(before, after);
		assert.notEqual(changed, jobBody, 'Snapshot16 retention inverse must alter the actual owner');
		assert.throws(() => assertSnapshot16Retention(changed));
	}
	assertSnapshot16Retention(jobBody);
	console.log(
		'Snapshot16 retention: same-job capture and mandatory-suite guards passed; 8 withdrawals refused.'
	);
}

// Isolated runners must not overwrite the main suite's canonical TAP receipt.
const isolatedScript = pipeline
	.runOf(pipeline.step(pipeline.job('test-ahk'), 'Run isolated AHK LLM suites'))
	.join('\n');
assert.match(
	isolatedScript,
	/\$env:ERGOPTI_AHK_RESULTS_FILE = Join-Path \$env:RUNNER_TEMP "windows-ahk-isolated-\$name\.txt"/,
	'isolated runners must own distinct canonical result paths'
);
assert.ok(
	isolatedScript.indexOf('$env:ERGOPTI_AHK_RESULTS_FILE =') <
		isolatedScript.indexOf('$proc = Start-Process'),
	'assign the isolated receipt before starting each native child'
);
assert.match(
	isolatedScript,
	/validate-ahk-suite-manifest\.cjs[\s\S]*--input \$env:ERGOPTI_AHK_RESULTS_FILE/,
	'isolated native exits also require complete execution receipts'
);

for (const [job, name] of [
	['test-ahk', 'Run AHK test suite'],
	['e2e-ahk', 'Run E2E suite (Strategy A — pure engine injection)']
]) {
	const script = pipeline.runOf(pipeline.step(pipeline.job(job), name)).join('\n');
	for (const reader of [
		'Get-Content -LiteralPath $resultsFile',
		'$reader = [System.IO.FileStream]::new($resultsFile)'
	]) {
		for (const boundary of ['$proc = Start-Process', '$proc.WaitForExit()']) {
			const mutated = script.replace(boundary, `${reader}\n${boundary}`);
			assert.throws(
				() => assertPostExitTranscript(mutated, name),
				/no transcript reader may own the live receipt/,
				'a restored live reader must fail the actual workflow contract'
			);
		}
	}
	assert.throws(
		() => assertPostExitTranscript(script.replace('$tapFollower.Finish()', '$null'), name),
		/drain the remaining UTF-8 transcript/,
		'retiring the writer cannot silently drop its transcript'
	);
}

for (const [job, name] of [
	['test-ahk', 'Run AHK test suite'],
	['e2e-ahk', 'Run E2E suite (Strategy A — pure engine injection)']
]) {
	const script = pipeline.runOf(pipeline.step(pipeline.job(job), name)).join('\n');
	const prefix = job === 'test-ahk' ? 'windows-ahk-suite' : 'windows-ahk-e2e';
	for (const flag of ['-RedirectStandardOutput $stdoutFile', '-RedirectStandardError $stderrFile'])
		assert.throws(
			() => assertOwnedFileOutput(script.replace(flag, ''), name, prefix),
			/owns its capture/
		);
	assert.throws(
		() =>
			assertOwnedFileOutput(
				script.replace(`'${prefix}.stderr.log'`, `'${prefix}.stdout.log'`),
				name,
				prefix
			),
		/distinct private stderr/
	);
	assert.throws(
		() =>
			assertOwnedFileOutput(
				script.replace('-RedirectStandardError $stderrFile', '-RedirectStandardError $stdoutFile'),
				name,
				prefix
			),
		/stderr owns/
	);
	for (const variable of ['stdoutFile', 'stderrFile'])
		assert.throws(
			() =>
				assertOwnedFileOutput(
					script.replace(
						'$proc.WaitForExit()',
						`Get-Content -LiteralPath $${variable}\n$proc.WaitForExit()`
					),
					name,
					prefix
				),
			/no transcript reader/
		);
}

const ahkIndex = process.argv.indexOf('--ahk');
if (ahkIndex >= 0) {
	assert.equal(process.platform, 'win32', 'native exit receipt probes require Windows');
	const ahk = process.argv[ahkIndex + 1];
	assert.ok(ahk && fs.existsSync(ahk), 'native exit receipt probes require the actual AHK binary');
	const probeRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-exit-'));
	const quote = (value) => `'${value.replaceAll("'", "''")}'`;
	const captureSetup = (runner) =>
		`$stdoutFile = ${quote(runner + '.stdout.log')}; $stderrFile = ${quote(runner + '.stderr.log')}`;
	try {
		// The real exclusive FileAppend must refuse the former held reader and
		// succeed once the workflow waits for native exit before reading.
		for (const receipt of processReceipts) {
			for (const heldReader of [true, false]) {
				const resultPath = path.join(probeRoot, `append-${heldReader}.txt`);
				const runner = path.join(probeRoot, `append-${heldReader}.ahk`);
				const literal = resultPath.replaceAll('`', '``').replaceAll('"', '`"');
				const line = 'owned Unicode receipt é🙂\r\n';
				fs.writeFileSync(resultPath, '');
				fs.writeFileSync(
					runner,
					[
						'\uFEFF#Requires AutoHotkey v2.0',
						'#NoTrayIcon',
						'#SingleInstance Off',
						`try FileAppend("owned Unicode receipt é🙂\`r\`n", "${literal}", "UTF-8")`,
						'catch OSError as failure {',
						' if failure.Number = 32',
						'  ExitApp(32)',
						' throw failure',
						'}',
						'ExitApp(0)',
						''
					].join('\n')
				);
				const command = [
					"$ErrorActionPreference = 'Stop'",
					`$ahk = ${quote(ahk)}; $runner = ${quote(runner)}; $resultsFile = ${quote(resultPath)}`,
					'$proc = $null; $reader = $null',
					'try {',
					...(heldReader
						? [
								'$reader = [IO.FileStream]::new($resultsFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)'
							]
						: []),
					captureSetup(runner),
					receipt.start,
					'$clock = [Diagnostics.Stopwatch]::StartNew()',
					'while (-not $proc.HasExited) { if ($clock.ElapsedMilliseconds -ge 5000) { throw "Owned append child did not retire" }; Start-Sleep -Milliseconds 10 }',
					receipt.finish,
					`if ($null -eq $exit -or $exit -ne ${heldReader ? 32 : 0}) { throw "Exclusive append ownership verdict was refused" }`,
					...(heldReader
						? [
								'if ([IO.FileInfo]::new($resultsFile).Length -ne 0) { throw "Refused append changed the receipt" }'
							]
						: [
								`if ([IO.File]::ReadAllText($resultsFile, [Text.Encoding]::UTF8) -cne ${quote(line)}) { throw "Retired append lost UTF-8 or CRLF bytes" }`
							]),
					'Write-Output "OWNED_APPEND_CONTRACT_PASS"',
					'} finally {',
					' if ($null -ne $reader) { $reader.Dispose() }',
					' if ($null -ne $proc) {',
					'  try { if (-not $proc.HasExited) { $proc.Kill(); if (-not $proc.WaitForExit(5000)) { throw "Owned append child cleanup was refused" } } } finally { $proc.Dispose() }',
					' }',
					'}'
				].join('\n');
				const probe = spawnSync('pwsh', ['-NoProfile', '-NonInteractive', '-Command', command], {
					encoding: 'utf8',
					timeout: HANG_BOUND_MS
				});
				assert.equal(
					probe.status,
					0,
					`${receipt.name}: native append ownership ${probe.stderr || probe.error || probe.stdout}`
				);
				assert.equal(probe.stderr, '', 'the exact owned native append control must emit no errors');
				assert.equal(probe.stdout.trim(), 'OWNED_APPEND_CONTRACT_PASS');
			}
		}
		for (const receipt of processReceipts) {
			for (const expected of [0, 7]) {
				const runner = path.join(probeRoot, `exit-${expected}.ahk`);
				fs.writeFileSync(
					runner,
					`\uFEFF#Requires AutoHotkey v2.0\nSleep(200)\nExitApp(${expected})\n`
				);
				const command = [
					"$ErrorActionPreference = 'Stop'",
					`$ahk = ${quote(ahk)}; $runner = ${quote(runner)}`,
					captureSetup(runner),
					receipt.start,
					'while (-not $proc.HasExited) { Start-Sleep -Milliseconds 10 }',
					receipt.finish,
					'if ($null -eq $exit) { throw "Native exit receipt is unavailable" }',
					'Write-Output $exit'
				].join('\n');
				const probe = spawnSync('pwsh', ['-NoProfile', '-NonInteractive', '-Command', command], {
					encoding: 'utf8',
					timeout: HANG_BOUND_MS
				});
				assert.equal(
					probe.status,
					0,
					`${receipt.name}: ${probe.stderr || probe.error || probe.stdout}`
				);
				assert.equal(
					probe.stdout.trim(),
					String(expected),
					`${receipt.name}: preserve native exit ${expected}`
				);
			}
		}
	} catch (error) {
		if (process.env.GITHUB_ACTIONS === 'true') {
			const message = error.message
				.replaceAll('%', '%25')
				.replaceAll('\r', '%0D')
				.replaceAll('\n', '%0A');
			console.log(`::error::AHK native exit probe failed: ${message}`);
		}
		throw error;
	} finally {
		fs.rmSync(probeRoot, { recursive: true, force: true });
	}
}

const beforeSlowTail = [
	'\uFEFF1..3',
	'RUNNING 1/3 - fast head',
	'ok 1 - fast head',
	'RUNNING 2/3 - ordinary middle',
	'ok 2 - ordinary middle',
	'# 2 passed, 0 failed.'
].join('\n');
const early = validateAhkSuiteManifest(beforeSlowTail);
assert.equal(
	early.complete,
	false,
	'a green-looking footer must not complete before the slow tail'
);
assert.match(early.errors.join('\n'), /planned test 3\/3 never started/);

const afterSlowTail = [
	'1..3',
	'RUNNING 1/3 - fast head',
	'ok 1 - fast head',
	'RUNNING 2/3 - ordinary middle',
	'ok 2 - ordinary middle',
	'RUNNING 3/3 - deliberately slow tail',
	'ok 3 - deliberately slow tail',
	'# 3 passed, 0 failed.'
].join('\n');
const complete = validateAhkSuiteManifest(afterSlowTail);
assert.equal(complete.complete, true, complete.errors.join('\n'));
assert.deepEqual(
	complete.executed.map((entry) => entry.index),
	[1, 2, 3]
);

// A declared plan cannot turn a tiny malformed receipt into plan-sized work.
// Observe the genuine Map lookup boundary without supplying any parser answers.
function validateWithinTranscriptWork(source) {
	const descriptor = Object.getOwnPropertyDescriptor(Map.prototype, 'get');
	const original = descriptor.value;
	const exceeded = new Error('Manifest validation work exceeded its input size.');
	let reads = 0;
	let failure;
	let result;
	try {
		Object.defineProperty(Map.prototype, 'get', {
			...descriptor,
			value: function (...args) {
				reads += 1;
				if (reads > source.length) throw exceeded;
				return Reflect.apply(original, this, args);
			}
		});
		result = validateAhkSuiteManifest(source);
	} catch (error) {
		failure = error;
	} finally {
		Object.defineProperty(Map.prototype, 'get', descriptor);
	}
	assert.notEqual(failure, exceeded, 'TAP validation must be bounded by actual transcript records');
	assert.ifError(failure);
	assert.equal(Map.prototype.get, original, 'the observer must retire its exact native boundary');
	return result;
}
assert.equal(validateWithinTranscriptWork(afterSlowTail).complete, true);
for (const declared of ['1000000000', '9007199254740993', '9'.repeat(309)]) {
	const missing = validateWithinTranscriptWork(`1..${declared}\n# 0 passed, 0 failed.\n`);
	assert.equal(missing.complete, false, 'an impossible declared plan must remain refused');
	assert.match(missing.errors.join('\n'), /available execution records/);
	if (declared !== '1000000000') assert.match(missing.errors.join('\n'), /not a safe integer/);
}
const oversizedPartial = validateWithinTranscriptWork(
	'1..1000000000\nRUNNING 1/1000000000 - owned\nok 1 - owned\n# 1 passed, 0 failed.\n'
);
assert.equal(oversizedPartial.complete, false);
assert.equal(oversizedPartial.planned, 1000000000, 'refusal retains the original declared count');
assert.equal(oversizedPartial.executed_count, 1, 'refusal retains the actual terminal observation');
assert.equal(oversizedPartial.executed[0].name, 'owned');

for (const [status, detail] of [
	['ok', 'a different case'],
	['ok', 'fast head — unexpected suffix'],
	['not ok', 'a different case — injected failure'],
	['not ok', 'fast header — injected failure']
]) {
	const source = afterSlowTail
		.replace('ok 1 - fast head', `${status} 1 - ${detail}`)
		.replace(
			'# 3 passed, 0 failed.',
			status === 'ok' ? '# 3 passed, 0 failed.' : '# 2 passed, 1 failed.'
		);
	const mismatch = validateAhkSuiteManifest(source);
	assert.equal(
		mismatch.complete,
		false,
		`terminal identity mismatch must fail: ${status} ${detail}`
	);
	assert.match(mismatch.errors.join('\n'), /result ordinal 1.*name/);
}

const punctuationName = 'case — with diagnostic-like punctuation';
const punctuationSource = afterSlowTail.replaceAll('fast head', punctuationName);
assert.equal(
	validateAhkSuiteManifest(punctuationSource).complete,
	true,
	'a delimiter inside a passing test name is part of its identity'
);
const punctuationFailure = punctuationSource
	.replace(`ok 1 - ${punctuationName}`, `not ok 1 - ${punctuationName} — injected failure`)
	.replace('# 3 passed, 0 failed.', '# 2 passed, 1 failed.');
assert.equal(
	validateAhkSuiteManifest(punctuationFailure).complete,
	true,
	'failed results must match the full registered name before diagnostic text'
);

const missingTerminal = validateAhkSuiteManifest(
	afterSlowTail.replace('ok 3 - deliberately slow tail\n', '')
);
assert.equal(
	missingTerminal.complete,
	false,
	'RUNNING without a terminal result must fail the manifest'
);

assert.equal(complete.timed_count, 0, 'legacy transcripts have no measured cases');
assert.deepEqual(
	complete.executed.map((entry) => entry.duration_ms),
	[null, null, null]
);

const timedSource = afterSlowTail
	.replace('ok 1 - fast head', 'ok 1 - fast head\n# duration_ms 1 0')
	.replace('ok 2 - ordinary middle', 'ok 2 - ordinary middle\n# duration_ms 2 12.375')
	.replace(
		'ok 3 - deliberately slow tail',
		'ok 3 - deliberately slow tail\n# duration_ms 3 2500.00'
	);
const timed = validateAhkSuiteManifest(timedSource);
assert.equal(timed.complete, true, timed.errors.join('\n'));
assert.equal(timed.timed_count, 3);
assert.deepEqual(
	timed.executed.map((entry) => entry.duration_ms),
	[0, 12.375, 2500]
);

function rejectsTiming(source, label) {
	const result = validateAhkSuiteManifest(source);
	assert.equal(result.complete, false, label);
	assert.ok(result.errors.length > 0, `${label}: rejection must explain the failure`);
}
rejectsTiming(timedSource.replace('# duration_ms 2 12.375\n', ''), 'mixed timed and untimed cases');
rejectsTiming(`${timedSource}\n# duration_ms 1 0`, 'duplicate timing');
rejectsTiming(`${timedSource}\n# duration_ms 4 1`, 'timing outside the plan');
rejectsTiming(`${timedSource}\n# duration_ms 0 1`, 'zero timing ordinal');
rejectsTiming(
	timedSource.replace('ok 2 - ordinary middle\n', ''),
	'timing without a terminal result'
);
rejectsTiming(
	timedSource.replace(
		'ok 2 - ordinary middle\n# duration_ms 2 12.375',
		'# duration_ms 2 12.375\nok 2 - ordinary middle'
	),
	'timing before its terminal result'
);
for (const value of [
	'NaN',
	'Infinity',
	'-1',
	'-0.5',
	'1e3',
	'1ms',
	'',
	'1 2',
	'.5',
	'1.',
	'9'.repeat(400)
]) {
	rejectsTiming(
		timedSource.replace('# duration_ms 2 12.375', `# duration_ms 2 ${value}`),
		`invalid duration ${value}`
	);
}
for (const comment of [
	'# duration_ms',
	'# duration_ms x 1',
	'# duration_ms 1.5 1',
	'# duration_ms 2'
]) {
	rejectsTiming(
		`${afterSlowTail}\n${comment}`,
		`malformed timing must not enable legacy mode: ${comment}`
	);
}
const failedTimed = validateAhkSuiteManifest(
	timedSource
		.replace('ok 2 - ordinary middle', 'not ok 2 - ordinary middle — injected failure')
		.replace('# 3 passed, 0 failed.', '# 2 passed, 1 failed.')
);
assert.equal(failedTimed.complete, true, failedTimed.errors.join('\n'));
assert.equal(failedTimed.failed, 1);
assert.equal(failedTimed.executed[1].duration_ms, 12.375, 'failed cases are measured too');

require('./support/ahk-timing-runtime.cjs')(ahkIndex >= 0 ? process.argv[ahkIndex + 1] : undefined);
if (ahkIndex >= 0) {
	require('./support/ahk-menu-lifecycle-runtime.cjs')(process.argv[ahkIndex + 1]);
}

const diagnosticFixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-diagnostics-'));
try {
	const input = path.join(diagnosticFixture, 'results.tap');
	const output = path.join(diagnosticFixture, 'manifest.json');
	fs.writeFileSync(
		input,
		[
			'1..1',
			'RUNNING 1/1 - name with 100% identity',
			'ok 1 - a different identity',
			'# 1 passed, 0 failed.'
		].join('\n')
	);
	const result = spawnSync(
		process.execPath,
		[path.join(__dirname, 'validate-ahk-suite-manifest.cjs'), '--input', input, '--json', output],
		{ encoding: 'utf8', env: { ...process.env, GITHUB_ACTIONS: 'true' } }
	);
	assert.equal(result.status, 1, 'a green test count cannot override an invalid execution receipt');
	assert.match(
		result.stdout,
		/^::error::AHK execution manifest incomplete/m,
		'GitHub annotations must expose the actual receipt failure without downloading logs'
	);
	assert.match(
		result.stdout,
		/^::error::.*result ordinal 1.*100%25 identity/m,
		'the exact mismatching identity must be annotated, with reserved percent signs escaped'
	);
	const manifest = JSON.parse(fs.readFileSync(output, 'utf8'));
	assert.equal(manifest.complete, false);
	assert.equal(manifest.passed, 1);
	assert.equal(manifest.failed, 0);
	assert.match(manifest.errors.join('\n'), /result ordinal 1/);
	const longName = `long receipt ${'x'.repeat(131072)} 100% identity`;
	fs.writeFileSync(
		input,
		`1..1\nRUNNING 1/1 - ${longName}\nok 1 - mismatch\n# 1 passed, 0 failed.\n`
	);
	const buffered = spawnSync(
		process.execPath,
		[path.join(__dirname, 'validate-ahk-suite-manifest.cjs'), '--input', input],
		{
			encoding: 'utf8',
			env: { ...process.env, GITHUB_ACTIONS: 'true' }
		}
	);
	assert.equal(buffered.status, 1, 'a large diagnostic must retain its failing exit');
	assert.ok(
		buffered.stdout.includes(longName.replaceAll('%', '%25')),
		'the complete annotation must drain before the process exits'
	);
} finally {
	fs.rmSync(diagnosticFixture, { recursive: true, force: true });
}

const contractFixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ahk-contract-'));
try {
	const preload = path.join(contractFixture, 'broken-workflow.cjs');
	for (const [removed, expected] of [
		['$null = $proc.Handle', 'retain the native handle'],
		[
			'$env:ERGOPTI_AHK_RESULTS_FILE = Join-Path',
			'isolated runners must own distinct canonical result paths'
		]
	]) {
		fs.writeFileSync(
			preload,
			[
				"const fs = require('node:fs');",
				"const path = require('node:path');",
				'const read = fs.readFileSync;',
				'fs.readFileSync = function(file, ...args) {',
				'  const result = read.call(this, file, ...args);',
				"  if (path.basename(String(file)) === 'ci-windows.yml' && typeof result === 'string') {",
				`    return result.replace(${JSON.stringify(removed)}, '# missing native receipt owner');`,
				'  }',
				'  return result;',
				'};'
			].join('\n')
		);
		const failedContract = spawnSync(process.execPath, ['--require', preload, __filename], {
			encoding: 'utf8',
			env: { ...process.env, GITHUB_ACTIONS: 'true' },
			timeout: HANG_BOUND_MS
		});
		assert.equal(failedContract.status, 1, 'a native source contract must still fail the gate');
		assert.ok(
			failedContract.stdout
				.split('\n')
				.some(
					(line) =>
						line.startsWith('::error::AHK suite contract failed:') && line.includes(expected)
				),
			'failed native ownership contract exposes its exact annotation'
		);
	}
} finally {
	fs.rmSync(contractFixture, { recursive: true, force: true });
}

console.log('AHK suite execution manifest: completeness and per-case timing guards passed.');

// Exercise the actual file-backed transport with real portable child processes.
// These validate transport and manifests, never Windows menus or AutoHotkey.
const {
	runFileBackedNative,
	describeNativeCapture
} = require('./support/file-backed-native-runner.cjs');
const transportRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-native-capture-contract-'));
const transportCase = (name) => {
	const directory = path.join(transportRoot, name);
	fs.mkdirSync(directory);
	return directory;
};
const nativeNames = [
	'hotstring-personal-menu-owner: releases owned descendants and preserves foreign detached menus',
	'hotstring-personal-menu-owner: command 1 preserves state after refusal 1',
	'hotstring-personal-menu-owner: command 1 preserves state after refusal 0',
	'hotstring-personal-menu-owner: command 0 preserves state after refusal 1',
	'hotstring-personal-menu-owner: command 0 preserves state after refusal 0'
];
const fiveCaseManifest = [
	'1..5',
	...nativeNames.flatMap((name, index) => [
		`RUNNING ${index + 1}/5 - ${name}`,
		`ok ${index + 1} - ${name}`,
		`# duration_ms ${index + 1} 0.125`
	]),
	'# 5 passed, 0 failed.'
].join('\n');
const streamSize = 2 * 1024 * 1024;
const streamProgram = [
	"const fs = require('node:fs');",
	`fs.writeSync(1, Buffer.alloc(${streamSize}, 65));`,
	`fs.writeSync(2, Buffer.alloc(${streamSize}, 66));`,
	'if (process.env.ERGOPTI_AHK_RESULTS_FILE) fs.writeFileSync(process.env.ERGOPTI_AHK_RESULTS_FILE, process.env.MODELED_TAP);',
	'process.exit(Number(process.env.MODELED_EXIT || 0));'
].join('\n');
try {
	// Causal predecessor: the actual default pipe transport refuses this output.
	const buffered = spawnSync(process.execPath, ['-e', streamProgram], {
		timeout: HANG_BOUND_MS
	});
	assert.equal(buffered.error && buffered.error.code, 'ENOBUFS');

	const directory = transportCase('large-complete');
	const results = path.join(directory, 'results.txt');
	const captured = runFileBackedNative(process.execPath, ['-e', streamProgram], directory, {
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		env: {
			...process.env,
			ERGOPTI_AHK_RESULTS_FILE: results,
			MODELED_TAP: fiveCaseManifest,
			MODELED_EXIT: '0'
		}
	});
	assert.ifError(captured.result.error);
	assert.equal(captured.result.status, 0);
	assert.equal(captured.result.signal, null);
	assert.equal(captured.result.stdout, null, 'the child has no buffered stdout capture');
	assert.equal(captured.result.stderr, null, 'the child has no buffered stderr capture');
	assert.deepEqual(fs.readFileSync(captured.captures.stdout), Buffer.alloc(streamSize, 65));
	assert.deepEqual(fs.readFileSync(captured.captures.stderr), Buffer.alloc(streamSize, 66));
	const complete = validateAhkSuiteManifest(fs.readFileSync(results, 'utf8'));
	assert.equal(complete.complete, true, complete.errors.join('\n'));
	assert.equal(complete.failed, 0);
	assert.equal(complete.passed, 5);
	assert.equal(complete.timed_count, 5);
	assert.deepEqual(
		complete.executed.map((row) => row.name),
		nativeNames
	);
	const tail = describeNativeCapture(captured.captures.stderr);
	assert.equal(tail.bytes, streamSize);
	assert.equal(tail.tail_limit_bytes, 4096);
	assert.equal(tail.tail_bytes, 4096);
	assert.equal(tail.tail_utf8, 'B'.repeat(4096));
	assert.notEqual(tail.tail_bytes, tail.bytes, 'a bounded tail cannot be credited as full output');

	const failedDirectory = transportCase('failed-exit');
	const failedResults = path.join(failedDirectory, 'results.txt');
	const failed = runFileBackedNative(process.execPath, ['-e', streamProgram], failedDirectory, {
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		env: {
			...process.env,
			ERGOPTI_AHK_RESULTS_FILE: failedResults,
			MODELED_TAP: fiveCaseManifest,
			MODELED_EXIT: '7'
		}
	});
	assert.ifError(failed.result.error);
	assert.equal(failed.result.status, 7, 'a complete green manifest cannot replace native exit');
	assert.equal(validateAhkSuiteManifest(fs.readFileSync(failedResults, 'utf8')).complete, true);
	assert.equal(fs.statSync(failed.captures.stdout).size, streamSize);
	assert.equal(fs.statSync(failed.captures.stderr).size, streamSize);

	const timeoutDirectory = transportCase('native-timeout');
	const timed = runFileBackedNative(
		process.execPath,
		['-e', 'setInterval(() => {}, 1000)'],
		timeoutDirectory,
		// host-bound: the end by time is what this case tests.
		{ timeout: 1000 }
	);
	assert.equal(timed.result.error && timed.result.error.code, 'ETIMEDOUT');
	assert.equal(timed.result.status, null, 'timeout cannot invent a successful native exit');
	assert.ok(fs.existsSync(timed.captures.stdout));
	assert.ok(fs.existsSync(timed.captures.stderr));

	const thrownDirectory = transportCase('spawn-throw');
	const opened = [];
	const actualOpen = fs.openSync;
	try {
		fs.openSync = function (file, ...args) {
			const descriptor = actualOpen.call(this, file, ...args);
			if (path.dirname(String(file)) === thrownDirectory) opened.push(descriptor);
			return descriptor;
		};
		assert.throws(() => runFileBackedNative(undefined, [], thrownDirectory, {}), {
			code: 'ERR_INVALID_ARG_TYPE'
		});
	} finally {
		fs.openSync = actualOpen;
	}
	assert.equal(
		opened.length,
		2,
		'both actual capture descriptors were acquired before spawn threw'
	);
	for (const descriptor of opened) assert.throws(() => fs.fstatSync(descriptor), { code: 'EBADF' });
	assert.equal(fs.statSync(path.join(thrownDirectory, 'native.stdout.log')).size, 0);
	assert.equal(fs.statSync(path.join(thrownDirectory, 'native.stderr.log')).size, 0);

	const exclusiveDirectory = transportCase('foreign-capture');
	const foreign = path.join(exclusiveDirectory, 'native.stderr.log');
	fs.writeFileSync(foreign, 'independent existing capture');
	assert.throws(
		() => runFileBackedNative(process.execPath, ['-e', 'process.exit(0)'], exclusiveDirectory, {}),
		{ code: 'EEXIST' }
	);
	assert.equal(fs.readFileSync(foreign, 'utf8'), 'independent existing capture');
	assert.equal(fs.statSync(path.join(exclusiveDirectory, 'native.stdout.log')).size, 0);
	console.log(
		'File-backed native output: 5 portable real-child/refusal controls passed; original pipe overflow reproduced.'
	);
} finally {
	fs.rmSync(transportRoot, { recursive: true, force: true });
}

/** Parses active runner declarations and the actual CI owner before budget models. */
function assertCompleteAhkWatchdogBudget() {
	const { scriptTokens } = require('../lib/drivers/script-source.cjs');
	const yaml = require('yaml');
	const root = path.resolve(__dirname, '../..');
	const runner = readSpelled(path.join(root, repoPath('{ergoptia.windows}/tests/run_all.ahk')));
	const workflow = readSpelled(path.join(root, repoPath('{github.workflows}/ci-windows.yml')));
	function checkBudget(source, yamlSource) {
		const active = source.replace(/[^\n]/g, ' ').split('');
		for (const token of scriptTokens(source, '.ahk')) {
			if (token.kind === 'string') continue;
			for (let at = token.start; at < token.end; at++) active[at] = source[at];
		}
		const code = active.join('');
		const values = {};
		for (const name of ['STARTUP_BUDGET', 'PER_TEST_BUDGET', 'MAX_TIMEOUT']) {
			const declarations = [
				...code.matchAll(new RegExp('^global _SUITE_' + name + '_MS := (\\d+)\\s*$', 'gm'))
			];
			assert.equal(declarations.length, 1, 'one active finite budget declaration');
			values[name] = Number(declarations[0][1]);
			assert.ok(Number.isSafeInteger(values[name]) && values[name] > 0);
		}
		const bodies = [...code.matchAll(/^_SuiteTimeoutForCount\(PlannedCount\) \{([\s\S]*?)^\}/gm)];
		assert.equal(bodies.length, 1, 'one genuine timeout calculation');
		assert.equal(
			bodies[0][1].replace(/\s+/g, ' ').trim(),
			'global _SUITE_MAX_TIMEOUT_MS, _SUITE_STARTUP_BUDGET_MS, _SUITE_PER_TEST_BUDGET_MS return Min(_SUITE_MAX_TIMEOUT_MS, _SUITE_STARTUP_BUDGET_MS + PlannedCount * _SUITE_PER_TEST_BUDGET_MS)'
		);
		assert.equal(
			(
				code.match(
					/^global _SUITE_TIMEOUT_MS := _SuiteTimeoutForCount\(TEST_REGISTRY.Length\)\s*$/gm
				) || []
			).length,
			1
		);
		assert.equal(
			(code.match(/^SetTimer\(_WatchdogFire, -_SUITE_TIMEOUT_MS\)\s*$/gm) || []).length,
			1
		);
		const parsed = yaml.parse(yamlSource, { uniqueKeys: true });
		const steps = parsed.jobs['test-ahk'].steps.filter(
			(step) => step.name === 'Run AHK test suite'
		);
		assert.equal(steps.length, 1, 'one actual complete-suite CI owner');
		const minutes = steps[0]['timeout-minutes'];
		assert.equal(minutes, 125);
		assert.ok(steps[0].run.includes('validate-ahk-suite-manifest.cjs'));
		const startup = values.STARTUP_BUDGET,
			perTest = values.PER_TEST_BUDGET,
			cap = values.MAX_TIMEOUT;
		assert.equal(startup, 120000);
		assert.equal(cap, 120 * 60 * 1000);
		assert.equal(minutes * 60 * 1000 - cap, 5 * 60 * 1000);
		const budget = (count) => Math.min(cap, startup + count * perTest);
		assert.equal(budget(0), startup);
		assert.equal(budget(1), startup + perTest);
		assert.ok(budget(11197) >= 45 * 60 * 1000 && budget(11197) <= cap);
		// The raw 11229 registrations include nine interactive callbacks.
		assert.equal(budget(11229), cap, 'the measured raw registry receives the declared cap');
		assert.equal(budget(11220), cap, 'the measured full cohort receives the declared cap');
		assert.equal(budget(11197), cap);
		const saturation = Math.ceil((cap - startup) / perTest);
		assert.ok(saturation > 1);
		assert.ok(budget(saturation - 1) < cap);
		assert.equal(budget(saturation), cap);
		assert.equal(budget(saturation + 1000), cap);
		assert.equal(budget(1000000), cap);
		return budget(11197);
	}
	assert.equal(checkBudget(runner, workflow), 7200000);
	for (const [before, after] of [
		['global _SUITE_MAX_TIMEOUT_MS := 7200000', 'global _SUITE_MAX_TIMEOUT_MS := 1320000'],
		['global _SUITE_MAX_TIMEOUT_MS := 7200000', 'global _SUITE_MAX_TIMEOUT_MS := 3300000'],
		['global _SUITE_PER_TEST_BUDGET_MS := 650', 'global _SUITE_PER_TEST_BUDGET_MS := 200'],
		['global _SUITE_PER_TEST_BUDGET_MS := 650', 'global _SUITE_PER_TEST_BUDGET_MS := 300'],
		['global _SUITE_PER_TEST_BUDGET_MS := 650', 'global _SUITE_PER_TEST_BUDGET_MS := 250'],
		['global _SUITE_MAX_TIMEOUT_MS := 7200000', 'global _SUITE_MAX_TIMEOUT_MS := 4500000'],
		['global _SUITE_PER_TEST_BUDGET_MS := 650', 'global _SUITE_PER_TEST_BUDGET_MS := 400'],
		['global _SUITE_MAX_TIMEOUT_MS := 7200000', '; global _SUITE_MAX_TIMEOUT_MS := 7200000'],
		['return Min(_SUITE_MAX_TIMEOUT_MS,', 'return Max(_SUITE_MAX_TIMEOUT_MS,'],
		['SetTimer(_WatchdogFire, -_SUITE_TIMEOUT_MS)', '; SetTimer(_WatchdogFire, -_SUITE_TIMEOUT_MS)']
	]) {
		assert.ok(runner.includes(before));
		assert.throws(() => checkBudget(runner.replace(before, after), workflow));
	}
	const step =
		'      - name: Run AHK test suite\n        shell: pwsh\n        timeout-minutes: 125\n';
	assert.equal(workflow.split(step).length - 1, 1);
	for (const after of [
		step.replace(': 125', ': 25'),
		step.replace(': 125', ': 0'),
		step.replace(': 125', ': 55'),
		step.replace(': 125', ': 60'),
		step.replace(': 125', ': 75'),
		step.replace(': 125', ': 80'),
		step.replace(': 125', ': 120')
	])
		assert.throws(() => checkBudget(runner, workflow.replace(step, after)));
	console.log(
		'PASS: complete AHK budget source/CI parsing, growth, saturation and seventeen refusal controls; native/full suite NOT_RUN.'
	);
}

assertCompleteAhkWatchdogBudget();

/** Checks the actual manual replay choice reaches the existing bounded CLI. */
function assertReplayChildTimeoutWiring() {
	const yaml = require('yaml');
	const workflow = readSpelled(repoAbs('github.workflows', 'windows-test-replay.yml'));
	// Other replay steps read the same selection; the controls must mutate the
	// one consumer that check() asserts on, or they cannot make it fail.
	const REPLAY_STEP = 'Replay every case alone and the selection in reverse';
	const replayStep = (doc) => doc.jobs.replay.steps.find((step) => step.name === REPLAY_STEP);
	function check(source) {
		const parsed = yaml.parse(source, { uniqueKeys: true });
		const choice = parsed.on.workflow_dispatch.inputs.child_timeout_ms;
		assert.ok(choice, 'manual replay must expose the child budget');
		assert.equal(choice.type, 'choice');
		assert.equal(choice.required, false);
		assert.equal(choice.default, '120000', 'automatic replay keeps its original child budget');
		assert.deepEqual(choice.options, ['120000', '300000']);
		assert.equal(parsed.jobs.replay['timeout-minutes'], 35);
		const steps = parsed.jobs.replay.steps.filter((step) => step.name === REPLAY_STEP);
		assert.equal(steps.length, 1, 'one actual native replay consumer');
		assert.equal(steps[0].shell, 'pwsh');
		assert.equal(
			steps[0].env.ERGOPTI_REPLAY_CHILD_TIMEOUT_MS,
			"${{ inputs.child_timeout_ms || '120000' }}"
		);
		assert.ok(
			steps[0].run.includes(
				'Write-Host "Replay child timeout (ms): $env:ERGOPTI_REPLAY_CHILD_TIMEOUT_MS"'
			)
		);
		const launches = steps[0].run.split('\n').filter((line) => /^\s*node /.test(line));
		assert.deepEqual(launches, [
			repoPath(
				'node {tools.ci}/windows/windows-test-replay.cjs --ahk "$env:ERGOPTI_REPLAY_AHK" --selection "$env:ERGOPTI_REPLAY_SELECTION" --timeout-ms "$env:ERGOPTI_REPLAY_CHILD_TIMEOUT_MS" --output "$output"'
			)
		]);
	}
	check(workflow);
	for (const mutate of [
		(doc) => delete doc.on.workflow_dispatch.inputs.child_timeout_ms,
		(doc) => (doc.on.workflow_dispatch.inputs.child_timeout_ms.type = 'string'),
		(doc) => (doc.on.workflow_dispatch.inputs.child_timeout_ms.default = '300000'),
		(doc) => doc.on.workflow_dispatch.inputs.child_timeout_ms.options.push('600000'),
		(doc) => (doc.jobs.replay['timeout-minutes'] = 40),
		(doc) => {
			const step = replayStep(doc);
			step.env.ERGOPTI_REPLAY_CHILD_TIMEOUT_MS = '120000';
		},
		(doc) => {
			const step = replayStep(doc);
			step.run = step.run.replace(' --timeout-ms "$env:ERGOPTI_REPLAY_CHILD_TIMEOUT_MS"', '');
		},
		(doc) => {
			const step = replayStep(doc);
			step.run = step.run.replace(
				'"$env:ERGOPTI_REPLAY_CHILD_TIMEOUT_MS"',
				'$env:ERGOPTI_REPLAY_CHILD_TIMEOUT_MS'
			);
		}
	]) {
		const changed = yaml.parse(workflow, { uniqueKeys: true });
		mutate(changed);
		assert.throws(() => check(yaml.stringify(changed)));
	}
	console.log(
		'PASS: replay child budget choice, automatic default and eight wiring refusal controls.'
	);
}

assertReplayChildTimeoutWiring();

// This supplemental route follows every original contract assertion. It loads
// the authentic whole runner; the fixed data-only selection never grants a
// production route, action emission or full-suite qualification.
const GIT_LISTING_MAX_BYTES = 64 * 1024 * 1024;
const SNAPSHOT16_FILTER = 'windows91 snapshots:';
const SNAPSHOT16_RUNNER = repoPath('{ergoptia.windows}/tests/run_all.ahk');
const SNAPSHOT16_OWNER = repoPath(
	'{ergoptia.shared}/tap_hold/engine/buffered_data_snapshot_owner.ahk'
);
const SNAPSHOT16_TEST = repoPath(
	'{ergoptia.windows}/tests/unit/core/lifecycle/engine/test_buffered_data_snapshot_owner.ahk'
);
const SNAPSHOT16_FIXED_IMAGES = {
	[SNAPSHOT16_OWNER]: '8bd9f90235807b409b358b663f2413e261df7d8343baddd95a39b02831c25f20',
	[SNAPSHOT16_TEST]: '8fc2aa5a8fcf0c76843aa4b86dc2327099ad276f39cf83598d9d8f062db07dbe'
};
// Only the native run compared these, so a changed source turned the fifteen Windows
// unit jobs red at once (2026-12-23). The comparison itself needs no Windows.
for (const [file, reviewed] of Object.entries(SNAPSHOT16_FIXED_IMAGES))
	assert.equal(
		createHash('sha256')
			.update(fs.readFileSync(path.resolve(__dirname, '../..', file)))
			.digest('hex'),
		reviewed,
		`${file} changed: review its cases, then pin the reviewed source in SNAPSHOT16_FIXED_IMAGES`
	);
const SNAPSHOT16_NAMES = [
	'windows91 snapshots: source prototype stays image data (snapshot-base-data)',
	'windows91 snapshots: original scalar comparison refuses clones while unchanged composite source remains current',
	'windows91 snapshots: Map mode and string case remain exact',
	'windows91 snapshots: integer and string key slots remain distinct',
	'windows91 snapshots: Array holes and order remain exact',
	'windows91 snapshots: real TOML Boolean mutation and integer substitution refuse',
	'windows91 snapshots: genuine generated action Fn Key and Mods fields are detached observations',
	'windows91 snapshots: equivalent caller and nested replacement cannot borrow original source identity',
	'windows91 snapshots: cyclic source publishes no image',
	'windows91 snapshots: substituted data getter refuses without execution',
	'windows91 snapshots: substituted container enumerator refuses without execution',
	'windows91 snapshots: original recursive helper revocation refuses and retains exact image cleanup',
	'windows91 snapshots: own helper getter cannot execute at terminal currentness',
	'windows91 snapshots: explicit image release carries no native lifecycle claim',
	'windows91 snapshots: original Current own Call replacement refuses without invocation',
	'windows91 snapshots: original recursive helper own Call replacement refuses without invocation',
	'windows91 snapshots: original generated function own Call replacement refuses without invocation'
];
const SNAPSHOT16_CASE_COUNT = SNAPSHOT16_NAMES.length;

/** Capture values before callbacks so a mutable returned frame cannot borrow currency. */
function snapshot16SourceSeal(frame, stage) {
	assert.ok(
		[
			'initial admission',
			'before dry launch',
			'before run launch',
			'after dry child',
			'after run child',
			'after dry receiving',
			'after run receiving'
		].includes(stage),
		'snapshot source admission requires its exact receiving stage'
	);
	assert.match(frame.head, /^[a-f0-9]{40}$/, 'snapshot16 requires an actual commit');
	assert.match(frame.ahk_sha256, /^[a-f0-9]{64}$/, 'snapshot16 pins the actual interpreter');
	assert.ok(Array.isArray(frame.inputs) && frame.inputs.length > 0);
	const seen = new Set();
	for (const input of frame.inputs) {
		assert.equal(typeof input.path, 'string');
		assert.ok(!seen.has(input.path), 'snapshot16 duplicate source');
		seen.add(input.path);
		assert.match(input.sha256, /^[a-f0-9]{64}$/);
		if (Object.hasOwn(SNAPSHOT16_FIXED_IMAGES, input.path)) {
			assert.equal(
				input.sha256,
				SNAPSHOT16_FIXED_IMAGES[input.path],
				`Snapshot reviewed-source admission refused (${stage}; ${SNAPSHOT16_CASE_COUNT} reviewed cases): ${input.path}. Review the changed original cases and obtain a new source receipt before retrying; do not update the SHA-256 pin alone.`
			);
		}
	}
	for (const file of [SNAPSHOT16_RUNNER, SNAPSHOT16_OWNER, SNAPSHOT16_TEST]) {
		assert.ok(seen.has(file), `snapshot16 missing original enrolled source: ${file}`);
	}
	return JSON.stringify(frame);
}

/** A successful TAP cannot substitute for the exact synchronous native exit. */
function snapshot16ExitSeal(result) {
	assert.ok(Number.isSafeInteger(result.pid) && result.pid > 0, 'snapshot16 missing child PID');
	assert.ifError(result.error);
	assert.equal(result.signal, null, 'snapshot16 signalled child');
	assert.equal(result.status, 0, 'snapshot16 refused native exit');
	return JSON.stringify({ pid: result.pid, status: result.status, signal: result.signal });
}

/** Receive full closed bytes, including the framework's disk-only BOM. */
function snapshot16Receive(bytes, mode, source) {
	for (const key of ['tap', 'stdout', 'stderr']) {
		assert.ok(Buffer.isBuffer(bytes[key]), `snapshot16 missing ${key} capture`);
	}
	assert.ok(
		bytes.tap.subarray(0, 3).equals(Buffer.from([239, 187, 191])),
		'snapshot16 missing BOM'
	);
	const text = bytes.tap.toString('utf8');
	assert.ok(Buffer.from(text, 'utf8').equals(bytes.tap), 'snapshot16 malformed UTF-8');
	const advisory = partitionLocalShadowOutput(bytes.stdout, bytes.tap, source);
	assert.ok(
		bytes.stdout.equals(Buffer.concat([advisory.prefix, bytes.tap.subarray(3)])),
		'snapshot16 complete stdout differs'
	);
	assert.equal(bytes.stderr.length, 0, 'snapshot16 stderr is not empty');
	const lines = text
		.replace(/^\uFEFF/, '')
		.split(/\r?\n/)
		.filter(Boolean);
	const selected = lines.filter((line) => line.startsWith('# --only '));
	assert.equal(selected.length, 1, 'snapshot16 requires one actual selection');
	const selection =
		/^# --only windows91 snapshots: - ([1-9]\d*) of ([1-9]\d*) test\(s\) selected\.$/.exec(
			selected[0]
		);
	assert.ok(
		selection &&
			Number(selection[1]) === SNAPSHOT16_CASE_COUNT &&
			Number(selection[2]) >= SNAPSHOT16_CASE_COUNT,
		'snapshot17 exact reviewed selected census'
	);
	assert.doesNotMatch(
		text,
		/^# (?:DEFERRED|QUALIFICATION_ELIGIBLE)/m,
		'snapshot16 no profile substitution'
	);
	if (mode === 'dry') {
		assert.equal(
			lines.filter((line) => /^1\.\./.test(line)).join('\n'),
			`1..${SNAPSHOT16_CASE_COUNT}`
		);
		assert.equal(lines.filter((line) => line === '# dry-run - skipping execution.').length, 1);
		assert.doesNotMatch(text, /^(?:RUNNING |ok |not ok |# duration_ms|# \d+ passed,)/m);
		return {
			registered_total: Number(selection[2]),
			dry_loaded: true,
			advisory_output: advisory.manifest
		};
	}
	assert.equal(mode, 'run');
	assert.doesNotMatch(text, /^# dry-run/m);
	const manifest = validateAhkSuiteManifest(text);
	assert.equal(manifest.complete, true, manifest.errors.join('; '));
	assert.equal(manifest.planned, SNAPSHOT16_CASE_COUNT);
	assert.equal(manifest.executed_count, SNAPSHOT16_CASE_COUNT);
	assert.equal(manifest.timed_count, SNAPSHOT16_CASE_COUNT);
	assert.equal(manifest.passed, SNAPSHOT16_CASE_COUNT);
	assert.equal(manifest.failed, 0);
	assert.deepEqual(
		manifest.executed.map((entry) => entry.name),
		SNAPSHOT16_NAMES
	);
	return { registered_total: Number(selection[2]), manifest, advisory_output: advisory.manifest };
}

/** Ports are controlled in JS; only the Windows host below can issue native evidence. */
function receiveSnapshot16(ports) {
	const source = snapshot16SourceSeal(ports.source(), 'initial admission');
	const phases = [];
	for (const mode of ['dry', 'run']) {
		assert.equal(
			snapshot16SourceSeal(ports.source(), `before ${mode} launch`),
			source,
			'snapshot16 source changed before launch'
		);
		const packet = ports.run(mode);
		const exit = snapshot16ExitSeal(packet.result);
		assert.equal(
			snapshot16SourceSeal(ports.source(), `after ${mode} child`),
			source,
			'snapshot16 source changed during child'
		);
		const received = snapshot16Receive(
			ports.read(packet, JSON.parse(source)),
			mode,
			JSON.parse(source)
		);
		assert.equal(
			snapshot16ExitSeal(packet.result),
			exit,
			'snapshot16 exit changed during receiving'
		);
		assert.equal(
			snapshot16SourceSeal(ports.source(), `after ${mode} receiving`),
			source,
			'snapshot16 source changed during receiving'
		);
		phases.push({ mode, pid: packet.result.pid, ...received });
	}
	assert.equal(
		phases[0].registered_total,
		phases[1].registered_total,
		'snapshot16 registration changed'
	);
	return { source: JSON.parse(source), phases, full_suite_qualified: false };
}

// Handwritten execution observations exercise the same receiver, not an AHK
// source scanner. These ports never create a native qualification receipt.
const snapshot16Dry = `1..${SNAPSHOT16_CASE_COUNT}\r\n# --only windows91 snapshots: - ${SNAPSHOT16_CASE_COUNT} of 200 test(s) selected.\r\n# dry-run - skipping execution.\r\n`;
const snapshot16Tap =
	`1..${SNAPSHOT16_CASE_COUNT}\r\n# --only windows91 snapshots: - ${SNAPSHOT16_CASE_COUNT} of 200 test(s) selected.\r\n` +
	SNAPSHOT16_NAMES.map(
		(name, index) =>
			`RUNNING ${index + 1}/${SNAPSHOT16_CASE_COUNT} - ${name}\r\nok ${index + 1} - ${name}\r\n# duration_ms ${index + 1} 1\r\n`
	).join('') +
	`# ${SNAPSHOT16_CASE_COUNT} passed, 0 failed.\r\n`;
function snapshot16Controlled(change = () => {}) {
	const state = {
		frame: {
			head: 'a'.repeat(40),
			ahk_sha256: 'b'.repeat(64),
			inputs: [SNAPSHOT16_RUNNER, SNAPSHOT16_OWNER, SNAPSHOT16_TEST].map((file) => ({
				path: file,
				sha256: SNAPSHOT16_FIXED_IMAGES[file] || 'c'.repeat(64)
			}))
		},
		launches: []
	};
	const ports = {
		source: () => state.frame,
		run: (mode) => {
			state.launches.push(mode);
			return { mode, result: { pid: mode === 'dry' ? 101 : 102, status: 0, signal: null } };
		},
		read: (packet) => {
			const text = packet.mode === 'dry' ? snapshot16Dry : snapshot16Tap;
			return {
				tap: Buffer.from('\uFEFF' + text),
				stdout: Buffer.from(text),
				stderr: Buffer.alloc(0)
			};
		}
	};
	change(ports, state);
	return { ports, state };
}
let snapshot16Controls = 0;
function snapshot16Control(name, change, refused = true, expectedLaunches) {
	const { ports, state } = snapshot16Controlled(change);
	if (refused) assert.throws(() => receiveSnapshot16(ports), undefined, name);
	else
		assert.equal(receiveSnapshot16(ports).phases[1].manifest.passed, SNAPSHOT16_CASE_COUNT, name);
	if (expectedLaunches !== undefined) assert.equal(state.launches.length, expectedLaunches, name);
	snapshot16Controls += 1;
}
snapshot16Control('complete controlled observations remain explicitly non-native', () => {}, false);
function snapshot16ChangeText(edit) {
	return (ports) => {
		const read = ports.read;
		ports.read = (packet) => {
			const bytes = read(packet);
			if (packet.mode === 'run') {
				const text = edit(bytes.stdout.toString('utf8'));
				bytes.tap = Buffer.from('\uFEFF' + text);
				bytes.stdout = Buffer.from(text);
			}
			return bytes;
		};
	};
}
snapshot16Control(
	'omitted terminal result',
	snapshot16ChangeText((text) =>
		text.replace(`ok ${SNAPSHOT16_CASE_COUNT} - ${SNAPSHOT16_NAMES.at(-1)}\r\n`, '')
	)
);
snapshot16Control(
	'duplicate terminal result',
	snapshot16ChangeText(
		(text) => text + `ok ${SNAPSHOT16_CASE_COUNT} - ${SNAPSHOT16_NAMES.at(-1)}\r\n`
	)
);
snapshot16Control(
	'extra complete test cannot replace exact reviewed seventeen',
	snapshot16ChangeText((text) =>
		text
			.replace(`1..${SNAPSHOT16_CASE_COUNT}`, `1..${SNAPSHOT16_CASE_COUNT + 1}`)
			.replaceAll(`/${SNAPSHOT16_CASE_COUNT} -`, `/${SNAPSHOT16_CASE_COUNT + 1} -`)
			.replace(
				`# ${SNAPSHOT16_CASE_COUNT} passed, 0 failed.`,
				`RUNNING ${SNAPSHOT16_CASE_COUNT + 1}/${SNAPSHOT16_CASE_COUNT + 1} - extra\r\nok ${SNAPSHOT16_CASE_COUNT + 1} - extra\r\n# duration_ms ${SNAPSHOT16_CASE_COUNT + 1} 1\r\n# ${SNAPSHOT16_CASE_COUNT + 1} passed, 0 failed.`
			)
	)
);
snapshot16Control(
	'running is not a terminal result',
	snapshot16ChangeText((text) =>
		text.slice(0, text.indexOf(`ok ${SNAPSHOT16_CASE_COUNT} - ${SNAPSHOT16_NAMES.at(-1)}`))
	)
);
snapshot16Control(
	'different reviewed names cannot borrow the selection',
	snapshot16ChangeText((text) => text.replaceAll(SNAPSHOT16_NAMES[4], 'different genuine test'))
);
snapshot16Control(
	'missing timing',
	snapshot16ChangeText((text) => text.replace(`# duration_ms ${SNAPSHOT16_CASE_COUNT} 1\r\n`, ''))
);
for (const [name, field, value] of [
	['failed exit', 'status', 7],
	['unknown exit', 'status', null],
	['signalled exit', 'signal', 'SIGTERM'],
	['missing PID', 'pid', undefined],
	['native timeout', 'error', { code: 'ETIMEDOUT' }]
]) {
	snapshot16Control(name, (ports) => {
		const run = ports.run;
		ports.run = (mode) => {
			const packet = run(mode);
			packet.result[field] = value;
			return packet;
		};
	});
}
for (const [name, mutate] of [
	[
		'absent canonical capture',
		(bytes) => {
			delete bytes.tap;
		}
	],
	[
		'missing disk BOM',
		(bytes) => {
			bytes.tap = bytes.tap.subarray(3);
		}
	],
	[
		'partial stdout',
		(bytes) => {
			bytes.stdout = bytes.stdout.subarray(0, -1);
		}
	],
	[
		'native stderr refusal',
		(bytes) => {
			bytes.stderr = Buffer.from('refused');
		}
	],
	[
		'malformed UTF-8',
		(bytes) => {
			bytes.tap = Buffer.concat([bytes.tap, Buffer.from([255])]);
		}
	]
]) {
	snapshot16Control(name, (ports) => {
		const read = ports.read;
		ports.read = (packet) => {
			const bytes = read(packet);
			mutate(bytes);
			return bytes;
		};
	});
}
snapshot16Control('dry load without the dry marker is not execution', (ports) => {
	const read = ports.read;
	ports.read = (packet) => {
		const bytes = read(packet);
		if (packet.mode === 'dry') {
			bytes.tap = Buffer.from('\uFEFF' + snapshot16Tap);
			bytes.stdout = Buffer.from(snapshot16Tap);
		}
		return bytes;
	};
});
snapshot16Control(
	'missing enrolled owner refuses before launch',
	(ports, state) => {
		state.frame.inputs.splice(1, 1);
	},
	true,
	0
);
snapshot16Control(
	'source replacement during dry refuses the second launch',
	(ports, state) => {
		const run = ports.run;
		ports.run = (mode) => {
			const packet = run(mode);
			state.frame.inputs[0].sha256 = 'd'.repeat(64);
			return packet;
		};
	},
	true,
	1
);
snapshot16Control('source replacement during final read refuses', (ports, state) => {
	const read = ports.read;
	ports.read = (packet) => {
		const bytes = read(packet);
		if (packet.mode === 'run') state.frame.head = 'd'.repeat(40);
		return bytes;
	};
});
snapshot16Control('green bytes cannot revise native exit during receiving', (ports) => {
	const read = ports.read;
	ports.read = (packet) => {
		const bytes = read(packet);
		packet.result.status = 7;
		return bytes;
	};
});
for (const file of [SNAPSHOT16_OWNER, SNAPSHOT16_TEST]) {
	for (const [sourceCall, stage, launches] of [
		[1, 'initial admission', 0],
		[2, 'before dry launch', 0],
		[3, 'after dry child', 1],
		[4, 'after dry receiving', 1],
		[5, 'before run launch', 1],
		[6, 'after run child', 2],
		[7, 'after run receiving', 2]
	]) {
		const packet = snapshot16Controlled();
		const input = packet.state.frame.inputs.find((row) => row.path === file);
		assert.ok(input, 'The diagnostic regression must exercise a real enrolled source');
		const expected = input.sha256;
		const originalSource = packet.ports.source;
		let calls = 0;
		packet.ports.source = () => {
			calls += 1;
			if (calls === sourceCall) input.sha256 = 'f'.repeat(64);
			return originalSource();
		};
		assert.throws(
			() => receiveSnapshot16(packet.ports),
			(error) => {
				assert.equal(error.code, 'ERR_ASSERTION');
				assert.ok(
					error.message.includes(`Snapshot reviewed-source admission refused (${stage};`),
					'A source refusal must identify its actual receiving stage'
				);
				assert.ok(
					error.message.includes(`${SNAPSHOT16_CASE_COUNT} reviewed cases`),
					'A source refusal must identify its exact reviewed case count'
				);
				assert.ok(
					error.message.includes(file),
					'A source refusal must identify its original owner file'
				);
				assert.ok(
					error.message.includes(
						'Review the changed original cases and obtain a new source receipt before retrying'
					),
					'A source refusal must explain the receiving needed before a retry'
				);
				assert.ok(
					error.message.includes('do not update the SHA-256 pin alone'),
					'A source refusal must not suggest bypassing source review'
				);
				assert.equal(error.actual, input.sha256);
				assert.equal(error.expected, expected);
				return true;
			}
		);
		assert.equal(
			calls,
			sourceCall,
			'Each diagnostic must come from the intended source observation'
		);
		assert.equal(
			packet.state.launches.length,
			launches,
			'Each diagnostic must retain the actual controlled launch history'
		);
		snapshot16Controls += 1;
	}
}
// The published prototype-data regression is mandatory and remains first.
snapshot16Control(
	'published prototype-data regression cannot be omitted from seventeen results',
	snapshot16ChangeText((text) =>
		text.replace(
			'ok 1 - windows91 snapshots: source prototype stays image data (snapshot-base-data)\r\n',
			''
		)
	)
);
snapshot16Control(
	'published prototype-data regression cannot exchange order with the original first case',
	snapshot16ChangeText((text) =>
		text
			.replaceAll(
				'windows91 snapshots: source prototype stays image data (snapshot-base-data)',
				'PRIVATE_SNAPSHOT17_ORDER_SLOT'
			)
			.replaceAll(
				'windows91 snapshots: original scalar comparison refuses clones while unchanged composite source remains current',
				'windows91 snapshots: source prototype stays image data (snapshot-base-data)'
			)
			.replaceAll(
				'PRIVATE_SNAPSHOT17_ORDER_SLOT',
				'windows91 snapshots: original scalar comparison refuses clones while unchanged composite source remains current'
			)
	)
);
for (const [file, oldHash] of [
	[SNAPSHOT16_OWNER, 'd049972c3566def451dedd9e9a34747e4a0dc7c3dcac600dabc419de02c84e97'],
	[SNAPSHOT16_TEST, '411e9a737b5f65be9e9eec59f7e96075130c7fd5a72e6c08fdabc7493169d992']
]) {
	snapshot16Control(
		'published seventeen cases cannot borrow the preceding image: ' + file,
		(ports, state) => {
			state.frame.inputs.find((input) => input.path === file).sha256 = oldHash;
		},
		true,
		0
	);
}
assert.equal(snapshot16Controls, 40, 'retain original22, source-stage14 and successor4 controls');
console.log(`Snapshot17 receiving: ${snapshot16Controls} controlled non-native cases passed.`);

// Advisory output is retained raw debt, never discarded or full-suite qualification.
{
	const source = {
		head: 'a'.repeat(40),
		source_root: String.raw`C:\fixtures\snapshot16`,
		inputs: [{ path: SNAPSHOT16_TEST, sha256: SNAPSHOT16_FIXED_IMAGES[SNAPSHOT16_TEST] }]
	};
	const reported = path.win32.join(source.source_root, SNAPSHOT16_TEST);
	const warning =
		`${reported} (8) : ==> Warning: This local variable has the same name as a global variable.\n` +
		'     Specifically: Source  (in function _B91S_UnchangedComposite)\n';
	const second = warning.replace('Specifically: Source', 'Specifically: État');
	const prefix = Buffer.from(warning + second);
	let controls = 0;
	for (const [mode, text] of [
		['dry', snapshot16Dry],
		['run', snapshot16Tap]
	]) {
		const bytes = {
			tap: Buffer.from('\uFEFF' + text),
			stdout: Buffer.concat([prefix, Buffer.from(text)]),
			stderr: Buffer.alloc(0)
		};
		const observed = snapshot16Receive(bytes, mode, source);
		assert.equal(observed.advisory_output.count, 2);
		assert.equal(observed.advisory_output.prefix_bytes, prefix.length);
		assert.equal(observed.advisory_output.original_relation_observed, false);
		assert.equal(observed.advisory_output.full_suite_qualified, false);
		assert.equal(observed.advisory_output.source_head, source.head);
		assert.deepEqual(
			observed.advisory_output.records.map((record) => record.source_ref),
			[SNAPSHOT16_TEST, SNAPSHOT16_TEST]
		);
		const partition = partitionLocalShadowOutput(bytes.stdout, bytes.tap, source);
		assert.ok(partition.prefix.equals(prefix));
		assert.ok(bytes.stdout.equals(Buffer.concat([partition.prefix, bytes.tap.subarray(3)])));
		assert.equal(partition.manifest.records[0].byte_start, 0);
		assert.equal(partition.manifest.records[0].byte_end, Buffer.byteLength(warning));
		assert.equal(partition.manifest.records[1].byte_start, Buffer.byteLength(warning));
		assert.equal(partition.manifest.records[1].byte_end, prefix.length);
		assert.equal(snapshot16CaptureFacts(bytes, mode).original_relation_observed, false);
		controls += 1;
	}
	const receivedPorts = snapshot16Controlled((ports, state) => {
		state.frame.source_root = source.source_root;
		const read = ports.read;
		ports.read = (packet) => {
			const bytes = read(packet);
			bytes.stdout = Buffer.concat([prefix, bytes.stdout]);
			return bytes;
		};
	});
	const received = receiveSnapshot16(receivedPorts.ports);
	assert.equal(received.full_suite_qualified, false);
	assert.equal(received.phases.length, 2);
	assert.equal(received.phases[1].manifest.passed, SNAPSHOT16_CASE_COUNT);
	assert(received.phases.every((phase) => phase.advisory_output.count === 2));
	controls += 1;
	const tap = Buffer.from('\uFEFF' + snapshot16Tap);
	const stdout = Buffer.concat([prefix, tap.subarray(3)]);
	for (const changed of [
		warning.replace('same name as a global variable', 'appears to never be assigned a value'),
		warning.replace('Warning:', 'Error:'),
		warning.replace(reported, String.raw`C:\foreign\test_buffered_data_snapshot_owner.ahk`),
		warning.replace(reported, path.win32.join(source.source_root, 'static/unknown.ahk')),
		warning.replace(reported, 'test_buffered_data_snapshot_owner.ahk'),
		warning.replace('(8)', '(0)'),
		warning.replace('(8)', '(9007199254740992)'),
		warning.replace('     Specifically:', '    Specifically:'),
		warning.slice(0, -1),
		warning.replace('  (in function _B91S_UnchangedComposite)', ''),
		warning.replace('_B91S_UnchangedComposite', '_B91S\0UnchangedComposite'),
		warning.replace('_B91S_UnchangedComposite', ' '),
		'garbage\n' + warning,
		warning + 'unassigned bytes\n',
		warning.split('\n')[1] + '\n'
	]) {
		assert.throws(() =>
			partitionLocalShadowOutput(
				Buffer.concat([Buffer.from(changed), tap.subarray(3)]),
				tap,
				source
			)
		);
		controls += 1;
	}
	for (const changed of [
		Buffer.concat([tap.subarray(3), prefix]),
		Buffer.concat([prefix, tap.subarray(3, -1)]),
		Buffer.concat([prefix, tap.subarray(3), Buffer.from('late\n')]),
		Buffer.concat([Buffer.from([255]), prefix, tap.subarray(3)])
	]) {
		assert.throws(() => partitionLocalShadowOutput(changed, tap, source));
		controls += 1;
	}
	for (const changed of [
		null,
		{ ...source, source_root: 'relative' },
		{ ...source, head: 'foreign' },
		{ ...source, inputs: [] },
		{ ...source, inputs: [{ ...source.inputs[0], sha256: 'unsealed' }] },
		{ ...source, inputs: [...source.inputs, { ...source.inputs[0] }] }
	]) {
		assert.throws(() => partitionLocalShadowOutput(stdout, tap, changed));
		controls += 1;
	}
	assert.throws(() =>
		snapshot16Receive({ tap, stdout, stderr: Buffer.from('warning\n') }, 'run', source)
	);
	controls += 1;
	const first = partitionLocalShadowOutput(stdout, tap, source);
	first.prefix[0] = 0;
	first.manifest.records[0].source_ref = 'foreign';
	const final = partitionLocalShadowOutput(stdout, tap, source);
	assert.ok(final.prefix.equals(prefix));
	assert.equal(final.manifest.records[0].source_ref, SNAPSHOT16_TEST);
	assert.throws(() =>
		partitionLocalShadowOutput(
			Buffer.concat([prefix, Buffer.from('bad'), tap.subarray(3)]),
			tap,
			source
		)
	);
	assert.ok(partitionLocalShadowOutput(stdout, tap, source).prefix.equals(prefix));
	controls += 1;
	const changed = Buffer.concat([
		Buffer.from(warning.replace('Specifically: Source', 'Specifically: Other')),
		tap.subarray(3)
	]);
	const changedPartition = partitionLocalShadowOutput(changed, tap, source);
	assert.equal(changedPartition.manifest.records[0].reported_variable, 'Other');
	assert.notEqual(changedPartition.manifest.prefix_sha256, final.manifest.prefix_sha256);
	assert.ok(changed.equals(Buffer.concat([changedPartition.prefix, tap.subarray(3)])));
	controls += 1;
	console.log(
		`Snapshot16 advisory output: ${controls} complete-byte partition/refusal controls passed; warnings retained as debt.`
	);
}

/** These facts observe closed bytes; they never normalize or admit a transcript. */
function snapshot16CaptureFacts(bytes, mode) {
	const crypto = require('node:crypto');
	const expected = bytes.tap.subarray(3);
	const limit = Math.min(expected.length, bytes.stdout.length);
	let offset = 0;
	while (offset < limit && expected[offset] === bytes.stdout[offset]) offset += 1;
	const equal = offset === limit && expected.length === bytes.stdout.length;
	const captures = {};
	for (const key of ['tap', 'stdout', 'stderr']) {
		const value = bytes[key];
		captures[key] = {
			bytes: value.length,
			sha256: crypto.createHash('sha256').update(value).digest('hex'),
			prefix_limit_bytes: 64,
			prefix_hex: value.subarray(0, 64).toString('hex')
		};
	}
	return {
		schema: 1,
		role: 'snapshot16-byte-observation',
		mode,
		expected_relation: 'stdout_equals_tap_without_utf8_BOM',
		original_relation_observed: equal,
		first_mismatch_offset: equal ? null : offset,
		expected_byte: equal || offset >= expected.length ? null : expected[offset],
		observed_byte: equal || offset >= bytes.stdout.length ? null : bytes.stdout[offset],
		captures
	};
}

/** The optional TAP descriptor cannot mask an already retained native refusal. */
function snapshot16OptionalCapture(file, observe) {
	try {
		return observe(file);
	} catch {
		return { file, observation_error: 'optional TAP descriptor refused' };
	}
}

/** An optional failure sink cannot replace the original strict refusal. */
function snapshot16EmitCaptureFailure(receipt, write) {
	try {
		write(`SNAPSHOT16_CAPTURE_REFUSAL ${JSON.stringify(receipt)}\n`);
	} catch {
		// Keep the original admission error and all native retirement facts.
	}
}

// These controls exercise only metadata. The original byte assertion stays decisive.
{
	const bytes = {
		tap: Buffer.from([239, 187, 191, 97, 98, 99]),
		stdout: Buffer.from('abc'),
		stderr: Buffer.alloc(0)
	};
	const equal = snapshot16CaptureFacts(bytes, 'dry');
	assert.equal(equal.mode, 'dry');
	assert.equal(equal.original_relation_observed, true);
	assert.equal(equal.first_mismatch_offset, null);
	assert.equal(equal.captures.tap.bytes, 6);
	assert.equal(equal.captures.stdout.bytes, 3);
	assert.equal(equal.captures.stdout.prefix_hex, '616263');
	assert.equal(
		equal.captures.stdout.sha256,
		'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
	);
	for (const [stdout, offset, expected, observed] of [
		[Buffer.from([239, 187, 191, 97, 98, 99]), 0, 97, 239],
		[Buffer.from('Warning\r\nabc'), 0, 97, 87],
		[Buffer.from('ab'), 2, 99, null]
	]) {
		const mismatch = { ...bytes, stdout };
		const fact = snapshot16CaptureFacts(mismatch, 'run');
		assert.equal(fact.mode, 'run');
		assert.equal(fact.original_relation_observed, false);
		assert.equal(fact.first_mismatch_offset, offset);
		assert.equal(fact.expected_byte, expected);
		assert.equal(fact.observed_byte, observed);
		assert.throws(() => snapshot16Receive(mismatch, 'run'), /snapshot16 complete stdout differs/);
	}
	const long = snapshot16CaptureFacts({ ...bytes, stdout: Buffer.alloc(4200, 120) }, 'dry');
	assert.equal(long.captures.stdout.bytes, 4200);
	assert.equal(long.captures.stdout.prefix_hex, '78'.repeat(64));
	assert.equal(long.captures.stdout.prefix_limit_bytes, 64);
	const emitted = [];
	snapshot16EmitCaptureFailure({ qualified: false, marker: 'unchanged' }, (line) =>
		emitted.push(line)
	);
	assert.deepEqual(emitted, [
		'SNAPSHOT16_CAPTURE_REFUSAL {"qualified":false,"marker":"unchanged"}\n'
	]);
	assert.doesNotThrow(() =>
		snapshot16EmitCaptureFailure({ qualified: false }, () => {
			throw new Error('optional sink refused');
		})
	);
	const descriptor = { file: 'owned-results.txt', bytes: 6 };
	assert.equal(
		snapshot16OptionalCapture(descriptor.file, () => descriptor),
		descriptor
	);
	const primary = new Error('snapshot16 complete stdout differs');
	let caught;
	let observed;
	let calls = 0;
	try {
		try {
			throw primary;
		} finally {
			observed = snapshot16OptionalCapture(descriptor.file, (file) => {
				calls += 1;
				assert.equal(file, descriptor.file);
				throw new Error('descriptor close refused');
			});
		}
	} catch (error) {
		caught = error;
	}
	assert.equal(calls, 1, 'the optional descriptor failure is actually reached');
	assert.equal(caught, primary, 'the original native refusal remains the exact error');
	assert.deepEqual(observed, {
		file: descriptor.file,
		observation_error: 'optional TAP descriptor refused'
	});
	console.log('Snapshot16 capture diagnostics: 7 controlled metadata cases passed.');
}

if (ahkIndex !== -1) {
	const crypto = require('node:crypto');
	const { includeClosure, RUNNER_TREES } = require('./test-ahk-test-coverage.cjs');
	const root = path.resolve(__dirname, '../..');
	const ahk = fs.realpathSync(process.argv[ahkIndex + 1]);
	const runner = path.join(root, SNAPSHOT16_RUNNER);
	const digest = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
	function snapshot16Git(args) {
		const result = spawnSync('git', args, {
			cwd: root,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS,
			// The listing of every package is above Node's default of one mebibyte.
			maxBuffer: GIT_LISTING_MAX_BYTES
		});
		assert.ifError(result.error);
		assert.equal(result.signal, null);
		assert.equal(result.status, 0, 'snapshot16 native source query refused');
		assert.equal(result.stderr, '', 'snapshot16 native source query stderr');
		return result.stdout;
	}
	function source() {
		const head = snapshot16Git(['rev-parse', 'HEAD']).trim();
		if (process.env.GITHUB_ACTIONS === 'true') {
			assert.equal(head, process.env.GITHUB_SHA, 'snapshot16 exact official tested commit');
		}
		const tracked = new Map();
		const trackedEntries = snapshot16Git([
			'ls-tree',
			'-r',
			'-z',
			head,
			'--',
			...RUNNER_TREES,
			repoPath('{tools.test}/test-ahk-suite-manifest.cjs'),
			repoPath('{tools.test}/support/file-backed-native-runner.cjs'),
			repoPath('{tools.test}/support/ahk-local-shadow-output.cjs'),
			repoPath('{tools.test}/validate-ahk-suite-manifest.cjs'),
			repoPath('{tools.test}/test-ahk-test-coverage.cjs'),
			repoPath('{tools.lib}/drivers/script-source.cjs')
		]);
		for (const entry of trackedEntries.split('\0').filter(Boolean)) {
			const match = /^(100644|100755) blob ([a-f0-9]{40})\t(.+)$/.exec(entry);
			if (match) tracked.set(match[3], match[2]);
		}
		const closure = [...includeClosure(runner)].map((file) =>
			path.relative(root, file).replaceAll('\\', '/')
		);
		for (const file of [SNAPSHOT16_RUNNER, SNAPSHOT16_OWNER, SNAPSHOT16_TEST])
			assert.ok(closure.includes(file), 'snapshot16 authentic whole-runner enrollment');
		const files = new Set(closure);
		for (const file of tracked.keys()) {
			if (file.startsWith(repoPath('{ergoptia.shared}/')) && !file.endsWith('.md')) files.add(file);
		}
		for (const file of [
			repoPath('{tools.test}/test-ahk-suite-manifest.cjs'),
			repoPath('{tools.test}/support/file-backed-native-runner.cjs'),
			repoPath('{tools.test}/support/ahk-local-shadow-output.cjs'),
			repoPath('{tools.test}/validate-ahk-suite-manifest.cjs'),
			repoPath('{tools.test}/test-ahk-test-coverage.cjs'),
			repoPath('{tools.lib}/drivers/script-source.cjs')
		])
			files.add(file);
		const changed = snapshot16Git(['diff', '--name-only', '--no-ext-diff', '-z', head]).split('\0');
		for (const file of changed)
			assert.ok(!files.has(file), `snapshot16 source differs from commit: ${file}`);
		const inputs = [...files].sort().map((file) => {
			assert.ok(tracked.has(file), `snapshot16 untracked source: ${file}`);
			const full = path.join(root, file);
			let ancestor = root;
			for (const part of file.split('/')) {
				assert.ok(part !== '..' && part !== '.' && part !== '', 'snapshot16 closed source path');
				ancestor = path.join(ancestor, part);
				assert.ok(!fs.lstatSync(ancestor).isSymbolicLink(), 'snapshot16 source link refused');
			}
			assert.ok(
				fs.lstatSync(full).isFile(),
				`snapshot16 requires an original regular source: ${file}`
			);
			const bytes = fs.readFileSync(full);
			const blob = crypto
				.createHash('sha1')
				.update(`blob ${bytes.length}\0`)
				.update(bytes)
				.digest('hex');
			assert.equal(
				blob,
				tracked.get(file),
				`snapshot16 actual disk image differs from Git object: ${file}`
			);
			return { path: file, sha256: digest(bytes) };
		});
		return { head, source_root: root, ahk_sha256: digest(fs.readFileSync(ahk)), inputs };
	}
	// These closed, data-only children have no process-spawning cases. The
	// synchronous transport owns the exact direct child and capture descriptors;
	// this is not a global descendant-census or application-completion receipt.
	const evidence = fs.mkdtempSync(
		path.join(process.env.RUNNER_TEMP || os.tmpdir(), 'ergopti-snapshot16-')
	);
	const launches = [];
	let receipt;
	try {
		const observed = receiveSnapshot16({
			source,
			run: (mode) => {
				const directory = path.join(evidence, mode);
				fs.mkdirSync(directory);
				const tap = path.join(directory, 'results.txt');
				const args = ['/ErrorStdOut', runner, `--only=${SNAPSHOT16_FILTER}`];
				if (mode === 'dry') args.push('--dry-run');
				const packet = runFileBackedNative(ahk, args, directory, {
					cwd: root,
					timeout: HANG_BOUND_MS,
					windowsHide: true,
					env: { ...process.env, ERGOPTI_AHK_RESULTS_FILE: tap }
				});
				packet.tap = tap;
				packet.mode = mode;
				launches.push(packet);
				return packet;
			},
			read: (packet, frame) => {
				const bytes = {
					tap: fs.readFileSync(packet.tap),
					stdout: fs.readFileSync(packet.captures.stdout),
					stderr: fs.readFileSync(packet.captures.stderr)
				};
				try {
					packet.capture_observation = snapshot16CaptureFacts(bytes, packet.mode);
				} catch (error) {
					packet.capture_observation = { observation_error: String(error.message) };
				}
				const advisory = partitionLocalShadowOutput(bytes.stdout, bytes.tap, frame);
				packet.advisory_output = advisory.manifest;
				packet.advisory_prefix = path.join(path.dirname(packet.tap), 'advisory-prefix.bin');
				fs.writeFileSync(packet.advisory_prefix, advisory.prefix, { flag: 'wx' });
				return bytes;
			}
		});
		receipt = {
			schema: 1,
			qualified: observed.phases.every((phase) => phase.advisory_output.count === 0),
			capture_contract_complete: true,
			data_cases_complete: true,
			official_ci: process.env.GITHUB_ACTIONS === 'true',
			...observed,
			qualification_scope: 'SNAPSHOT16_DATA_CASES_ONLY_NOT_FULL_SUITE_OR_NATIVE_ACTIONS',
			advisory_warning_debt: observed.phases.some((phase) => phase.advisory_output.advisory_debt),
			direct_child_exit_and_capture_closed: true,
			native_actions_qualified: false
		};
		console.log(
			`Snapshot17 native: exact original enrolled runner dry-loaded; ${SNAPSHOT16_CASE_COUNT}/${SNAPSHOT16_CASE_COUNT} terminal cases passed; both direct children exited and capture descriptors closed; full suite remains unqualified.`
		);
	} catch (error) {
		receipt = {
			schema: 1,
			qualified: false,
			full_suite_qualified: false,
			native_actions_qualified: false,
			error: String(error.message)
		};
		throw error;
	} finally {
		receipt.launches = launches.map((packet) => ({
			mode: packet.mode,
			pid: packet.result.pid,
			status: packet.result.status,
			signal: packet.result.signal,
			error: packet.result.error && String(packet.result.error.code || packet.result.error.message),
			tap: packet.tap,
			tap_capture: snapshot16OptionalCapture(packet.tap, describeNativeCapture),
			capture_observation: packet.capture_observation,
			advisory_output: packet.advisory_output,
			advisory_prefix: packet.advisory_prefix
				? describeNativeCapture(packet.advisory_prefix)
				: null,
			stdout: describeNativeCapture(packet.captures.stdout),
			stderr: describeNativeCapture(packet.captures.stderr)
		}));
		fs.writeFileSync(path.join(evidence, 'receipt.json'), JSON.stringify(receipt, null, 2) + '\n', {
			flag: 'wx'
		});
		if (receipt.error !== undefined)
			snapshot16EmitCaptureFailure(receipt, (line) => process.stderr.write(line));
		console.log(`Snapshot16 closed supplemental evidence: ${evidence}`);
	}
}
