// tools/test/test-report.cjs

/**
 * ==============================================================================
 * MODULE: report.cjs parser and lifecycle self-test
 * DESCRIPTION:
 * Exercises report.cjs's format-agnostic parseResults against representative TAP
 * (AHK run_all.ahk) and Lua-runner output, so the unified reporter cannot
 * silently miscount or miss failures (which would let a red CI run look green).
 * Actual CLI subprocesses also prove complete output draining and exit status.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('assert');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { parseResults, formatCount } = require('./report.cjs');

let checks = 0;
function check(label, cond) {
	assert.ok(cond, label);
	checks++;
}

// --- TAP, all green ---
let r = parseResults(['ok 1 - alpha', 'ok 2 - beta', '1..2', '# 2 passed, 0 failed'].join('\n'));
check('tap pass: format', r.format === 'tap');
check('tap pass: counts', r.passed === 2 && r.failed === 0);
check('tap pass: no failures', r.failures.length === 0);

// --- TAP, one failure (with diagnostic tail) ---
r = parseResults(
	['ok 1 - alpha', 'not ok 2 - beta gamma - boom expected', '# 1 passed, 1 failed'].join('\n')
);
check('tap fail: counts', r.passed === 1 && r.failed === 1);
check(
	'tap fail: failure captured',
	r.failures.length === 1 && r.failures[0] === 'beta gamma - boom expected'
);

// --- Slowest tests: AHK durations are matched to their test by index ---
r = parseResults(
	[
		'ok 1 - quick',
		'# duration_ms 1 0.500',
		'ok 2 - slow one',
		'# duration_ms 2 1500.250',
		'not ok 3 - slow failure - boom',
		'# duration_ms 3 20.000',
		'# duration_ms 9 99999.000',
		'# 2 passed, 1 failed'
	].join('\n')
);
check(
	'slowest tap: ranked slowest first, unknown index ignored',
	JSON.stringify(r.slowest) ===
		JSON.stringify([
			{ name: 'slow one', elapsed_ms: 1500.25 },
			{ name: 'slow failure - boom', elapsed_ms: 20 },
			{ name: 'quick', elapsed_ms: 0.5 }
		])
);
const manyTests = Array.from({ length: 14 }, (_, i) => [
	`ok ${i + 1} - t${i + 1}`,
	`# duration_ms ${i + 1} ${i + 1}.000`
]).flat();
r = parseResults([...manyTests, '# 14 passed, 0 failed'].join('\n'));
check(
	'slowest tap: bounded to ten',
	r.slowest.length === 10 && r.slowest[0].name === 't14' && r.slowest[9].name === 't5'
);
r = parseResults(
	[
		'# lua_timing {"schema":1,"driver":"macos","id":1,"kind":"module","module":"m","name":"m","status":"pass","elapsed_ms":9000.0,"timing_error":""}',
		'# lua_timing {"schema":1,"driver":"macos","id":2,"kind":"case","module":"m","name":"case a","status":"pass","elapsed_ms":12.5,"timing_error":""}',
		'Passed tests:  1',
		'Failed tests:  0'
	].join('\n')
);
check(
	'slowest lua: cases only, the module-load row is not a test',
	JSON.stringify(r.slowest) === JSON.stringify([{ name: 'm: case a', elapsed_ms: 12.5 }])
);
check(
	'slowest: none without timings',
	parseResults('ok 1 - a\n# 1 passed, 0 failed').slowest.length === 0
);

// --- Lua, all green ---
r = parseResults(
	[
		'  ok   alpha',
		'  ok   beta',
		'Passed tests:  2',
		'Failed tests:  0',
		'[OK] All Lua unit tests passed.'
	].join('\n')
);
check('lua pass: format', r.format === 'lua');
check('lua pass: counts', r.passed === 2 && r.failed === 0);
check('lua pass: no failures', r.failures.length === 0);

// --- Lua, one failure (inline FAIL + DETAILED FAILURES duplicate must dedupe) ---
r = parseResults(
	[
		'  ok   alpha',
		'  FAIL beta gamma — assertion failed: x',
		'Passed tests:  1',
		'Failed tests:  1',
		'--- DETAILED FAILURES ---',
		'[1] beta gamma'
	].join('\n')
);
check('lua fail: counts', r.passed === 1 && r.failed === 1);
check(
	'lua fail: single deduped failure',
	r.failures.length === 1 && r.failures[0] === 'beta gamma'
);

// --- Counts belong to complete terminal lines, never names or diagnostics. ---
for (const [label, output, expected] of [
	[
		'TAP count text inside a passing case name',
		'ok 1 - literal # 99 passed, 0 failed\n# 1 passed, 0 failed.\n',
		[1, 0, 'tap', true]
	],
	[
		'Lua count text inside TAP case names',
		'ok 1 - literal Passed tests: 99\nok 2 - literal Failed tests: 99\n# 2 passed, 0 failed.\n',
		[2, 0, 'tap', true]
	],
	[
		'count text inside a failed TAP diagnostic',
		'not ok 1 - actual failure — child # 99 passed, 0 failed.\n# 0 passed, 1 failed.\n',
		[0, 1, 'tap', true]
	],
	[
		'multiple TAP footers cannot publish ambiguous counts',
		'not ok 1 - actual failure — child transcript\n# 99 passed, 0 failed.\n# 0 passed, 1 failed.\n',
		[null, null, 'tap', false]
	],
	[
		'TAP count text inside a Lua case name',
		'  ok   literal # 99 passed, 0 failed\nPassed tests: 1\nFailed tests: 0\n',
		[1, 0, 'lua', true]
	],
	[
		'Lua count text inside Lua case names',
		'  ok   literal Passed tests: 99\n  ok   literal Failed tests: 99\nPassed tests: 2\nFailed tests: 0\n',
		[2, 0, 'lua', true]
	],
	[
		'a child Lua footer before the actual TAP footer',
		'Passed tests: 99\nFailed tests: 99\nnot ok 1 - actual failure\n# 0 passed, 1 failed.\n',
		[null, null, 'tap', false]
	],
	[
		'a child TAP footer before the actual Lua footer',
		'# 99 passed, 99 failed.\n  FAIL actual failure\nPassed tests: 0\nFailed tests: 1\n',
		[null, null, 'lua', false]
	],
	[
		'an incomplete Lua footer after a child TAP footer',
		'# 99 passed, 0 failed.\nPassed tests: 1\n',
		[null, null, 'unknown', false]
	],
	[
		'a new Lua footer cannot borrow an earlier failure count',
		'Passed tests: 99\nFailed tests: 0\nPassed tests: 1\n',
		[null, null, 'lua', false]
	],
	[
		'a Lua detailed failure cannot replace the original counts',
		'  FAIL actual failure\nPassed tests: 0\nFailed tests: 1\n--- DETAILED FAILURES ---\nPassed tests: 99\nFailed tests: 0\n',
		[null, null, 'lua', false]
	],
	[
		'a unique Lua count pair keeps its existing order independence',
		'Failed tests: 1\nPassed tests: 0\n',
		[0, 1, 'lua', true]
	],
	[
		'a single zero TAP footer keeps explicit empty totals',
		'# 0 passed, 0 failed.\r\n',
		[0, 0, 'tap', true]
	],
	[
		'count-like diagnostics without any footer',
		'ok 1 - literal # 99 passed, 0 failed and Passed tests: 99 and Failed tests: 99\n',
		[null, null, 'unknown', false]
	]
]) {
	const parsed = parseResults(output);
	check(
		'terminal count ownership: ' + label,
		JSON.stringify([parsed.passed, parsed.failed, parsed.format, parsed.counts_available]) ===
			JSON.stringify(expected)
	);
}

// Counts shown to people group their thousands with a narrow no-break space.
check('format: small count unchanged', formatCount(0) === '0' && formatCount(999) === '999');
check(
	'format: thousands grouped',
	formatCount(7269) === '7\u202F269' && formatCount(11507) === '11\u202F507'
);
check('format: millions grouped', formatCount(1234567) === '1\u202F234\u202F567');

// Actual workflow commands must retain every cause when GitHub accepts only
// ten error annotations from a step. The notice is independent of that quota.
const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-reporter-annotations-'));
try {
	const runner = path.join(fixture, 'runner.cjs');
	const transcript = path.join(fixture, 'tap.txt');
	const receipt = path.join(fixture, 'receipt.json');
	const summary = path.join(fixture, 'summary.md');
	fs.writeFileSync(
		runner,
		"const fs = require('node:fs'); process.stdout.write(fs.readFileSync(process.argv[2], 'utf8')); process.exitCode = Number(process.argv[3]);\n"
	);
	function runReporter(failures, exitCode) {
		const tap =
			failures.map((failure, index) => `not ok ${index + 1} - ${failure}`).join('\n') +
			`\n# 7738 passed, ${failures.length} failed\n`;
		fs.writeFileSync(transcript, tap);
		fs.writeFileSync(summary, '');
		const result = spawnSync(
			process.execPath,
			[
				path.resolve(__dirname, 'report.cjs'),
				'--name',
				'windows-ahk',
				'--json',
				receipt,
				'--',
				process.execPath,
				runner,
				transcript,
				String(exitCode)
			],
			{
				encoding: 'utf8',
				env: { ...process.env, GITHUB_ACTIONS: 'true', GITHUB_STEP_SUMMARY: summary }
			}
		);
		assert.ifError(result.error);
		check(
			'actual reporter streams the original runner bytes unchanged',
			result.stdout.startsWith(tap)
		);
		check('actual reporter preserves its native process status', result.status === exitCode);
		const json = JSON.parse(fs.readFileSync(receipt, 'utf8'));
		assert.deepStrictEqual(json.failures, failures);
		check(
			'actual reporter preserves exact JSON counts',
			json.passed === 7738 && json.failed === failures.length && json.exit_code === exitCode
		);
		return result.stdout.split('\n');
	}
	function decodeCommandData(line) {
		return line
			.slice(line.indexOf('::', 2) + 2)
			.replace(/%0A/g, '\n')
			.replace(/%0D/g, '\r')
			.replace(/%25/g, '%');
	}
	const footerText = runReporter(
		['actual failure contains # 99 passed, 0 failed and Passed tests: 99 and Failed tests: 99'],
		11
	);
	check(
		'actual CLI summary retains terminal counts when diagnostics contain footer-like text',
		footerText.some(
			(line) =>
				line.startsWith('[report:windows-ahk]') && line.includes('7\u202F738 passed, 1 failed')
		)
	);
	const failures = Array.from(
		{ length: 17 },
		(_, index) => `failure ${index + 1}: preserved cause — 100% ::error:: harmless text`
	);
	let commands = runReporter(failures, 9);
	const errors = commands.filter((line) => line.startsWith('::error title='));
	assert.deepStrictEqual(errors.map(decodeCommandData), failures);
	const retainedErrors = errors.slice(-10);
	check(
		'the real GitHub error quota loses seven independently named causes',
		retainedErrors.length === 10 && !retainedErrors.some((line) => line.includes('failure 1:'))
	);
	const notices = commands.filter((line) =>
		line.startsWith('::notice title=windows-ahk all failures::')
	);
	check('one aggregate notice remains outside the error quota', notices.length === 1);
	const details = decodeCommandData(notices[0]);
	for (const failure of failures)
		check('aggregate notice preserves ' + failure, details.includes(failure));
	check(
		'normal failure lists are complete, without a truncation claim',
		!details.includes('omitted')
	);
	check(
		'aggregate newline data is escaped into one real workflow command',
		notices[0].includes('%0A') && notices[0].includes('100%25') && !notices[0].includes('\r')
	);
	check(
		'step summary still retains every failure',
		failures.every((failure) => fs.readFileSync(summary, 'utf8').includes(failure))
	);
	const nearBudget = 'near budget: ' + 'x'.repeat(48 * 1024 - 80);
	commands = runReporter([nearBudget], 1);
	const fullBudget = decodeCommandData(
		commands.find((line) => line.startsWith('::notice title=windows-ahk all failures::'))
	);
	check(
		'details which actually fit are never omitted to reserve an unused footer',
		fullBudget.includes(nearBudget) && !fullBudget.includes('omitted')
	);
	commands = runReporter(['oversized cause: ' + '界%'.repeat(18000), ...failures], 7);
	const bounded = commands.find((line) =>
		line.startsWith('::notice title=windows-ahk all failures::')
	);
	check(
		'huge aggregate notice stays within the annotation message budget',
		Buffer.byteLength(bounded.slice(bounded.indexOf('::', 2) + 2), 'utf8') <= 48 * 1024
	);
	const boundedDetails = decodeCommandData(bounded);
	check(
		'huge details report their exact omitted count',
		boundedDetails.includes('1 failure detail omitted')
	);
	for (const failure of failures)
		check(
			'one oversized cause does not hide later ordinary causes',
			boundedDetails.includes(failure)
		);
	commands = runReporter([], 0);
	check(
		'successful runs emit no failure-details notice',
		!commands.some((line) => line.startsWith('::notice title=windows-ahk all failures::'))
	);
	// A watchdog can leave only successful rows. Missing terminal counts cannot mean zero failures.
	for (const [name, output] of [
		[
			'windows-ahk',
			'1..2\nok 1 - finished case\n[WATCHDOG] Test suite timed out; force-exiting.\n'
		],
		['linux-lua', '  ok   finished case\n'],
		['macos-lua', 'Passed tests: 1\n'],
		['empty-output', '']
	]) {
		for (const nativeExit of [null, 0, 7]) {
			fs.writeFileSync(transcript, output);
			fs.writeFileSync(summary, '');
			const result = spawnSync(
				process.execPath,
				[
					path.resolve(__dirname, 'report.cjs'),
					'--name',
					name,
					'--json',
					receipt,
					'--',
					...(nativeExit === null
						? ['PARSE_FILE', transcript]
						: [process.execPath, runner, transcript, String(nativeExit)])
				],
				{
					encoding: 'utf8',
					env: { ...process.env, GITHUB_ACTIONS: 'true', GITHUB_STEP_SUMMARY: summary }
				}
			);
			assert.ifError(result.error);
			const terminal = result.stdout
				.split('\n')
				.find((line) => line.startsWith('[report:' + name + ']'));
			check(
				'incomplete console summary cannot advertise PASS',
				terminal && !terminal.includes('PASS') && terminal.includes('terminal counts unavailable')
			);
			const parsed = parseResults(output);
			check(
				'missing footer has unavailable counts',
				parsed.counts_available === false && parsed.passed === null && parsed.failed === null
			);
			const expectedExit = nativeExit || 1;
			check(
				'an incomplete summary refuses; a failing native exit remains exact',
				result.status === expectedExit
			);
			const json = JSON.parse(fs.readFileSync(receipt, 'utf8'));
			check(
				'JSON never invents zero counts for a missing footer',
				json.counts_available === false &&
					json.passed === null &&
					json.failed === null &&
					json.exit_code === expectedExit
			);
			check(
				'notice explicitly reports incomplete counts',
				result.stdout.includes('INCOMPLETE — terminal counts unavailable')
			);
			check(
				'step summary has no invented green zero counts',
				fs.readFileSync(summary, 'utf8').includes('INCOMPLETE: terminal counts unavailable') &&
					!fs.readFileSync(summary, 'utf8').includes('✅')
			);
			if (nativeExit !== null)
				check(
					'incomplete reporting preserves original child output',
					result.stdout.startsWith(output)
				);
		}
	}
	const emptyTerminal = parseResults('# 0 passed, 0 failed\n');
	check(
		'explicit zero terminal counts remain available',
		emptyTerminal.counts_available === true &&
			emptyTerminal.passed === 0 &&
			emptyTerminal.failed === 0
	);
} finally {
	fs.rmSync(fixture, { recursive: true, force: true });
}

/**
 * Exercises the actual CLI against unread pipes, not an injected output writer.
 * @returns {Promise<void>} Settles after every owned reporter has closed.
 */
async function testOutputDrain() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-reporter-drain-'));
	const reporter = path.resolve(__dirname, 'report.cjs');
	const transcript = path.join(folder, 'tap.txt');
	const runner = path.join(folder, 'runner.cjs');
	const stderrRunner = path.join(folder, 'stderr-runner.cjs');
	const stderrFile = path.join(folder, 'stderr.txt');
	const jsonPath = path.join(folder, 'receipt.json');
	const failures = Array.from(
		{ length: 12 },
		(_, index) => `owned slow-reader cause ${index + 1}: ` + 'x'.repeat(48 * 1024 - 1024)
	);
	// Exceed both POSIX pipe and Node socket buffering with independently fitting
	// causes; one short near-budget cause alone does not force a blocked writer.
	const tap =
		failures.map((failure, index) => `not ok ${index + 1} - ${failure}\n`).join('') +
		'# 7738 passed, 12 failed\n';
	const stderr = 'owned stderr: ' + 'e'.repeat(96 * 1024) + '\n';
	fs.writeFileSync(transcript, tap);
	fs.writeFileSync(
		runner,
		"const fs = require('node:fs'); process.stdout.write(fs.readFileSync(process.argv[2])); process.exitCode = Number(process.argv[3]);\n"
	);
	function collect(args, nodeArgs = []) {
		return new Promise((resolve, reject) => {
			const child = spawn(process.execPath, [...nodeArgs, reporter, ...args], {
				env: { ...process.env, GITHUB_ACTIONS: 'true', GITHUB_STEP_SUMMARY: '' }
			});
			const output = [],
				errors = [];
			child.stdout.on('data', (chunk) => output.push(chunk));
			child.stderr.on('data', (chunk) => errors.push(chunk));
			child.stdout.pause();
			// Start the slow-reader interval only once real output reaches the pipe;
			// process startup time must not consume the backpressure fixture.
			let resume;
			child.stdout.once('readable', () => {
				resume = setTimeout(() => child.stdout.resume(), 200);
			});
			let timedOut = false;
			const deadline = setTimeout(() => {
				timedOut = true;
				child.kill('SIGKILL');
			}, 4000);
			child.on('error', reject);
			child.on('close', (code, signal) => {
				clearTimeout(resume);
				clearTimeout(deadline);
				if (timedOut) return reject(new Error('Owned reporter did not settle within 4s'));
				resolve({
					code,
					signal,
					stdout: Buffer.concat(output).toString(),
					stderr: Buffer.concat(errors).toString()
				});
			});
		});
	}
	try {
		for (const mode of ['child', 'parse']) {
			const result = await collect([
				'--name',
				'slow-reader',
				'--json',
				jsonPath,
				'--',
				...(mode === 'child'
					? [process.execPath, runner, transcript, '9']
					: ['PARSE_FILE', transcript])
			]);
			check(
				'slow reader preserves exact ' + mode + ' status',
				result.code === (mode === 'child' ? 9 : 1) && result.signal === null
			);
			if (mode === 'child') {
				check('slow reader retains every original stdout byte', result.stdout.startsWith(tap));
			}
			const notice = result.stdout
				.split('\n')
				.find((line) => line.startsWith('::notice title=slow-reader all failures::'));
			check(
				'slow reader retains the complete fitting cause in its bounded notice',
				!!notice && notice.includes(failures[0]) && notice.includes('11 failure details omitted')
			);
			const annotations = result.stdout
				.split('\n')
				.filter((line) => line.startsWith('::error title=slow-reader test failed::'));
			check(
				'slow reader retains every full error annotation',
				annotations.length === failures.length &&
					annotations.every((line, index) => line.endsWith(failures[index]))
			);
			check(
				'slow reader retains the final summary',
				result.stdout.includes('[report:slow-reader]') &&
					result.stdout.includes(`(exit ${result.code}, format tap).\n`)
			);
			const json = JSON.parse(fs.readFileSync(jsonPath, 'utf8'));
			assert.deepStrictEqual(json.failures, failures);
			check(
				'slow reader JSON keeps exact native status',
				json.exit_code === result.code && json.failed === 12 && json.passed === 7738
			);
		}
		// Keep stream-drain proof separate from TAP parsing: simultaneous arbitrary
		// stderr text can bisect a TAP line in the reporter's combined transcript.
		// A file keeps the payload below Windows' command-line length limit.
		fs.writeFileSync(stderrFile, stderr);
		fs.writeFileSync(
			stderrRunner,
			"const fs = require('node:fs'); process.stderr.write(fs.readFileSync(process.argv[2])); process.exitCode = 7;\n"
		);
		const stderrResult = await collect([
			'--name',
			'stderr-drain',
			'--',
			process.execPath,
			stderrRunner,
			stderrFile
		]);
		check('natural failure retains every original stderr byte', stderrResult.stderr === stderr);
		check(
			'stderr failure settles with exact native status and final output',
			stderrResult.code === 7 &&
				stderrResult.signal === null &&
				stderrResult.stdout.includes('(exit 7, format unknown).\n')
		);

		const timingRow = {
			schema: 1,
			driver: 'macos',
			id: 1,
			kind: 'case',
			module: 'tests.unit.owner',
			name: 'é boundary',
			status: 'pass',
			elapsed_ms: 2,
			timing_error: ''
		};
		const timingOutput = `# lua_timing ${JSON.stringify(timingRow)}\nPassed tests: 1\nFailed tests: 0\n`;
		fs.writeFileSync(transcript, timingOutput);
		fs.writeFileSync(
			stderrRunner,
			"const fs = require('node:fs'); const b = fs.readFileSync(process.argv[2]); " +
				"const split = b.indexOf(Buffer.from('é')) + 1; process.stdout.write(b.subarray(0, split)); " +
				"process.stderr.write('owned interleaved stderr\\n'); " +
				'setTimeout(() => process.stdout.write(b.subarray(split)), 30);\n'
		);
		const unicode = await collect([
			'--name',
			'lua-timing-unicode',
			'--json',
			jsonPath,
			'--',
			process.execPath,
			stderrRunner,
			transcript
		]);
		const unicodeJson = JSON.parse(fs.readFileSync(jsonPath, 'utf8'));
		check(
			'Lua timing survives an actual child split inside a UTF-8 codepoint',
			unicode.code === 0 && JSON.stringify(unicodeJson.timings) === JSON.stringify([timingRow])
		);
		check(
			'Lua timing stream decoding does not alter forwarded child bytes',
			unicode.stdout.startsWith(timingOutput) && unicode.stderr === 'owned interleaved stderr\n'
		);
		fs.writeFileSync(transcript, 'ok 1 - owned success\n# 1 passed, 0 failed\n');
		const success = await collect(['--name', 'drained-success', '--', 'PARSE_FILE', transcript]);
		check(
			'natural success settles with zero status and final output',
			success.code === 0 &&
				success.signal === null &&
				success.stdout.includes('(exit 0, format tap).\n')
		);

		// Observe a real close(code=null, signal) on every host, including Windows.
		// The preload owns only the reporter's returned child; no close event is fabricated.
		const signalRunner = path.join(folder, 'signal-runner.cjs');
		const signalPreload = path.join(folder, 'signal-preload.cjs');
		fs.writeFileSync(
			signalRunner,
			"const fs = require('node:fs'); process.stdout.write(fs.readFileSync(process.argv[2])); " +
				'setTimeout(() => { process.exitCode = 92; }, 3000);\n'
		);
		fs.writeFileSync(
			signalPreload,
			[
				"const cp = require('node:child_process');",
				"const fs = require('node:fs');",
				"const assert = require('node:assert/strict');",
				'const originalSpawn = cp.spawn;',
				'cp.spawn = (command, args, options) => {',
				'  assert.equal(command, process.execPath);',
				'  assert.equal(args[0], ' + JSON.stringify(signalRunner) + ');',
				'  const expected = fs.readFileSync(args[1]);',
				'  const child = originalSpawn(command, args, options);',
				'  let output = Buffer.alloc(0), requested = false, killed = false;',
				"  child.stdout.on('data', (chunk) => {",
				'    output = Buffer.concat([output, chunk]);',
				'    if (!requested && output.equals(expected)) {',
				'      requested = true;',
				'      killed = child.kill(args[3]);',
				'    }',
				'  });',
				"  child.on('close', (code, signal) => {",
				"    fs.writeFileSync(args[2], JSON.stringify({ pid: child.pid, code, signal, requested, killed }), { flag: 'wx' });",
				'  });',
				'  return child;',
				'};',
				''
			].join('\n')
		);
		for (const [label, output] of [
			['footer', 'ok 1 - inert owned child\n# 1 passed, 0 failed\n'],
			['partial', 'ok 1 - inert owned child\n']
		]) {
			for (const signal of ['SIGTERM', 'SIGKILL']) {
				const observed = path.join(folder, label + '-' + signal + '.json');
				fs.writeFileSync(transcript, output);
				const result = await collect(
					[
						'--name',
						'signal-child',
						'--json',
						jsonPath,
						'--',
						process.execPath,
						signalRunner,
						transcript,
						observed,
						signal
					],
					['--require', signalPreload]
				);
				const actual = JSON.parse(fs.readFileSync(observed, 'utf8'));
				check(
					'signal fixture observes the actual owned child termination',
					Number.isSafeInteger(actual.pid) &&
						actual.pid > 0 &&
						actual.requested &&
						actual.killed &&
						actual.code === null &&
						actual.signal === signal
				);
				check(
					'signal termination cannot become reporter exit0',
					result.code === 1 && result.signal === null
				);
				const json = JSON.parse(fs.readFileSync(jsonPath, 'utf8'));
				check(
					'signal receipt preserves the termination cause',
					json.exit_code === 1 && json.signal === signal
				);
				check('signal termination retains original stdout bytes', result.stdout.startsWith(output));
				check(
					'signal diagnostic names the actual cause',
					result.stderr === '[report:signal-child] child terminated by signal ' + signal + '\n'
				);
				const terminal = result.stdout
					.split('\n')
					.find((line) => line.startsWith('[report:signal-child]'));
				check(
					'signal summary cannot advertise PASS',
					terminal && terminal.includes('FAIL') && !terminal.includes('PASS')
				);
				check(
					'signal handling preserves terminal count availability',
					json.counts_available === (label === 'footer') &&
						json.passed === (label === 'footer' ? 1 : null) &&
						json.failed === (label === 'footer' ? 0 : null)
				);
			}
		}
		const refused = await collect([
			'--name',
			'spawn-refused',
			'--',
			path.join(folder, 'absent-command')
		]);
		check(
			'spawn refusal settles with status2 and its diagnostic',
			refused.code === 2 &&
				refused.signal === null &&
				refused.stderr.includes('[report:spawn-refused] failed to spawn:')
		);
		const usage = await collect([]);
		check(
			'usage refusal settles with status2 and full usage',
			usage.code === 2 && usage.signal === null && usage.stderr.endsWith('-- <cmd> [args…]\n')
		);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

// The Linux failure log is public, but the original reporter annotates test
// names only. These independent transcripts, in the runner's current format
// (group replay, quoted --only, slowest-test lines after the receipt), prove
// the receiving CLI publishes every failed case's complete assertion and
// rejects ambiguity.
const excerptFixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-unit-excerpt-'));
try {
	const excerptCommand = path.join(__dirname, 'linux-unit-failure-excerpt.cjs');
	const excerptLog = path.join(excerptFixture, 'linux-unit.log');
	const caseName = "focus-retirement-listener-native: retires the user's FIFOs";
	const quotedName = "'focus-retirement-listener-native: retires the user'\\''s FIFOs'";
	const assertion =
		'test_atspi_focus_watch.lua:428: native focus listener retirement — actual: false';
	const inline = `  FAIL ${caseName} — ${assertion}\n`;
	const replay = `    replay: luajit tests/run.lua --module=core --only ${quotedName}\n`;
	const detail = `  - ${caseName} : ${assertion}\n${replay}`;
	const footer =
		'\n========================================\nOVERALL RESULTS:\nTotal modules: 498\nPassed tests:  11224\nFailed tests:  1\n========================================\n';
	const reporter =
		'[report:linux-lua] \x1b[31mFAIL\x1b[0m — 11 224 passed, 1 failed (exit 1, format lua).\n';
	// The receipt is no longer the final line: the slowest tests follow it.
	const slowest =
		'[report:linux-lua] slowest 10 test(s):\n      1007.7 ms  tests.unit.x: a slow case\n';
	const transcript = inline + footer + detail + reporter + slowest;
	const notice = (name, text) =>
		`::notice title=linux-lua failed case::${name}%0A${text.replace(/%/g, '%25').replace(/\n/g, '%0A')}\n`;
	function receiveExcerpt(log) {
		fs.writeFileSync(excerptLog, log);
		return spawnSync(process.execPath, [excerptCommand, excerptLog], { encoding: 'utf8' });
	}
	const accepted = receiveExcerpt(transcript);
	check(
		'failed unit CLI publishes the exact complete assertion of a grouped, quoted replay',
		accepted.status === 0 &&
			accepted.signal === null &&
			accepted.stderr === '' &&
			accepted.stdout === notice(caseName, assertion)
	);
	// The original CI regression: any failure other than one fixed case was
	// refused as a "duplicated" record because of the slowest-test lines.
	const actualCiShape = receiveExcerpt(
		inline +
			'  ok   a passing case\n' +
			footer +
			detail +
			'##[error]focus-retirement-listener-native\n' +
			reporter +
			slowest +
			'[report:linux-lua] wrote timing JSON\n'
	);
	check(
		'failed unit CLI reports the real failure when the reporter prints several lines',
		actualCiShape.status === 0 && actualCiShape.stdout === notice(caseName, assertion)
	);
	const multiline =
		'test_hotstrings_scope.lua:429: the Configuration row is registered:\n  expected: "function"\n    actual: "nil"';
	const escaped = receiveExcerpt(transcript.replaceAll(assertion, multiline));
	check(
		'failed unit CLI retains both lines of an equality assertion',
		escaped.status === 0 && escaped.stderr === '' && escaped.stdout === notice(caseName, multiline)
	);
	const second = 'a module load failure';
	const twoFailures = receiveExcerpt(
		(inline + footer + detail)
			.replace('Failed tests:  1', 'Failed tests:  2')
			.concat(
				`  FAIL tests.unit.broken — ${second}\n  - tests.unit.broken : ${second}\n    replay: luajit tests/run.lua --module=core\n`
			) + reporter.replace('1 failed', '2 failed')
	);
	check(
		'failed unit CLI publishes every failed case, including a module load error',
		twoFailures.status === 0 &&
			twoFailures.stdout === notice(caseName, assertion) + notice('tests.unit.broken', second)
	);
	const injection = 'test_x.lua:435: 50%\r\n::error::injected\x1b[31m';
	const safe = receiveExcerpt(transcript.replaceAll(assertion, injection));
	check(
		'failed unit CLI escapes percent, line breaks and control bytes',
		safe.status === 0 &&
			safe.stderr === '' &&
			safe.stdout ===
				`::notice title=linux-lua failed case::${caseName}%0Atest_x.lua:435: 50%25%0A::error::injected\\x1b[31m\n`
	);
	const huge = 'test_x.lua:1: ' + 'é'.repeat(9000);
	const bounded = receiveExcerpt(transcript.replaceAll(assertion, huge));
	check(
		'failed unit CLI states the cut of an assertion above the annotation budget',
		bounded.status === 0 &&
			Buffer.byteLength(bounded.stdout) <= 8 * 1024 + 100 &&
			/%0A\[assertion truncated: \d+ of 18014 bytes shown; the failed unit log artifact keeps it whole\]\n$/.test(
				bounded.stdout
			)
	);
	// Real onboarding controls print unsafe byte strings in successful test
	// names. Those unrelated bytes must not hide this valid completed failure.
	for (const badBytes of [Buffer.from([0xff]), Buffer.from([0xc0, 0xaf])]) {
		const binaryPass = Buffer.concat([
			Buffer.from('  ok   unrelated unsafe-answer fixture "'),
			badBytes,
			Buffer.from('"\n')
		]);
		const mixed = receiveExcerpt(
			Buffer.concat([
				Buffer.from(inline),
				binaryPass,
				Buffer.from(footer + detail + reporter + slowest)
			])
		);
		check(
			'failed unit CLI survives unrelated invalid UTF-8 fixture bytes',
			mixed.status === 0 && mixed.stderr === '' && mixed.stdout === notice(caseName, assertion)
		);
	}
	const refusedLogs = [
		['missing terminal record', inline + footer + reporter],
		['duplicate terminal record', transcript.replace(detail, detail + detail)],
		['record without replay', transcript.replace(replay, '')],
		['record and replay names disagree', transcript.replace(`  - ${caseName}`, '  - another case')],
		['foreign replay command', transcript.replace('--module=core', '--module=core; rm -rf x')],
		['unquoted replay name', transcript.replace(quotedName, caseName)],
		['truncated reporter', transcript.slice(0, transcript.indexOf('[report:linux-lua]'))],
		['unfinished final line', transcript.slice(0, -1)],
		['duplicate footer', transcript.replace(footer, footer + footer)],
		['successful runner footer', transcript.replace('Failed tests:  1', 'Failed tests:  0')],
		['successful reporter', transcript.replace('(exit 1, format lua)', '(exit 0, format lua)')],
		['inconsistent failure count', transcript.replace('Failed tests:  1', 'Failed tests:  2')],
		['reporter moved before the records', inline + footer + reporter + detail + slowest],
		[
			'invalid UTF-8 in the record',
			Buffer.from(transcript.replace(detail, detail.replace('false', 'fa\x7fse'))).map((byte) =>
				byte === 0x7f ? 0xff : byte
			)
		]
	];
	for (const [label, log] of refusedLogs) {
		const refusal = receiveExcerpt(log);
		check(
			`failed unit CLI refuses ${label} without publishing detail`,
			refusal.status === 2 &&
				refusal.signal === null &&
				refusal.stdout === '' &&
				refusal.stderr.startsWith('Failed unit assertion annotation refused: ') &&
				!refusal.stderr.includes(assertion)
		);
	}
	for (const args of [
		[],
		[excerptLog, excerptLog],
		[path.join(excerptFixture, 'absent')],
		[excerptFixture]
	]) {
		const refusal = spawnSync(process.execPath, [excerptCommand, ...args], { encoding: 'utf8' });
		check(
			'failed unit CLI refuses argument or read failures without a notice',
			refusal.status === 2 &&
				refusal.signal === null &&
				refusal.stdout === '' &&
				refusal.stderr.startsWith('Failed unit assertion annotation refused: ')
		);
	}
	// A removed no-follow guard must reach a valid log and publish it, so a
	// decoding refusal cannot accidentally certify symbolic-link isolation.
	fs.writeFileSync(excerptLog, transcript);
	if (process.platform !== 'win32') {
		const link = path.join(excerptFixture, 'foreign-log');
		fs.symlinkSync(excerptLog, link);
		const refusal = spawnSync(process.execPath, [excerptCommand, link], { encoding: 'utf8' });
		check(
			'failed unit CLI refuses a symbolic log alias',
			refusal.status === 2 &&
				refusal.stdout === '' &&
				refusal.stderr.startsWith('Failed unit assertion annotation refused: ')
		);
	}
	fs.truncateSync(excerptLog, 32 * 1024 * 1024 + 1);
	const oversized = spawnSync(process.execPath, [excerptCommand, excerptLog], { encoding: 'utf8' });
	check(
		'failed unit CLI refuses oversized input before decoding',
		oversized.status === 2 &&
			oversized.stdout === '' &&
			oversized.stderr ===
				'Failed unit assertion annotation refused: unit log is not a regular bounded file.\n'
	);
} finally {
	fs.rmSync(excerptFixture, { recursive: true, force: true });
}

// Lua timing rows remain separate from verdict and assertion counts.
{
	const row = {
		schema: 1,
		driver: 'linux',
		id: 1,
		kind: 'case',
		module: 'tests.unit.owner',
		name: 'Unicode é "quote"',
		status: 'pass',
		elapsed_ms: 0,
		timing_error: ''
	};
	const parsed = parseResults(
		`  ok   subject\n# lua_timing ${JSON.stringify(row)}\nPassed tests: 1\nFailed tests: 0`
	);
	check(
		'Lua timing: actual structured row and Unicode survive',
		parsed.timings.length === 1 && JSON.stringify(parsed.timings[0]) === JSON.stringify(row)
	);
	check(
		'Lua timing: row does not inflate assertion counts',
		parsed.passed === 1 && parsed.failed === 0
	);
	check(
		'Lua timing: malformed structured row remains diagnostic failure',
		parseResults('# lua_timing {').timing_errors.length === 1
	);
	check(
		'Lua timing: no invented duration after a clock failure',
		parseResults(
			`# lua_timing ${JSON.stringify({ ...row, elapsed_ms: null, timing_error: 'clock_failed' })}`
		).timing_errors.length === 1
	);
	check(
		'Lua timing: numeric string duration is refused',
		parseResults(`# lua_timing ${JSON.stringify({ ...row, elapsed_ms: '0' })}`).timing_errors
			.length === 1
	);
}

/** Retains actual timing-parser reasons without changing child outcomes or assertion totals. */
function testTimingDiagnostics(spawnReporter = spawnSync) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-reporter-timing-'));
	const reporter = path.resolve(__dirname, 'report.cjs');
	const runner = path.join(folder, 'runner.cjs');
	const transcript = path.join(folder, 'stdout.txt');
	const receipt = path.join(folder, 'receipt.json');
	const summary = path.join(folder, 'summary.md');
	const rawStderr = '# lua_timing {stderr-only}\n';
	let retired = true;
	function launch(...args) {
		retired = false;
		const result = spawnReporter(...args);
		retired =
			!result.error &&
			result.signal === null &&
			Number.isInteger(result.status) &&
			result.status >= 0;
		return result;
	}
	const row = {
		schema: 1,
		driver: 'linux',
		id: 1,
		kind: 'case',
		module: 'tests.unit.clock',
		name: 'owned clock',
		status: 'pass',
		elapsed_ms: 0,
		timing_error: ''
	};
	const output = [
		'owned output header',
		'# lua_timing ' + JSON.stringify(row),
		'# lua_timing {',
		'# lua_timing ' + JSON.stringify({ ...row, schema: 2 }),
		'# lua_timing ' +
			JSON.stringify({
				...row,
				elapsed_ms: null,
				timing_error:
					'clock%failed\n::error::not-an-annotation\r::error::not-a-cr-annotation\r\n::error::not-a-crlf-annotation'
			}),
		'Passed tests: 13569',
		'Failed tests: 0',
		''
	].join('\n');
	const expected = [
		'Timing input line 3: malformed JSON',
		'Timing input line 4: invalid timing record',
		'Timing input line 5: tests.unit.clock: owned clock: clock%failed\n::error::not-an-annotation\r::error::not-a-cr-annotation\r\n::error::not-a-crlf-annotation'
	];
	try {
		fs.writeFileSync(
			runner,
			"const fs = require('node:fs'); process.stdout.write(fs.readFileSync(process.argv[2])); process.stderr.write('# lua_timing {stderr-only}\\n'); process.exitCode = Number(process.argv[3]);\n"
		);
		for (const name of ['linux-lua', 'macos-lua']) {
			for (const code of [0, 7]) {
				fs.writeFileSync(transcript, output);
				fs.writeFileSync(summary, '');
				const result = launch(
					process.execPath,
					[
						reporter,
						'--name',
						name,
						'--json',
						receipt,
						'--',
						process.execPath,
						runner,
						transcript,
						String(code)
					],
					{
						encoding: 'utf8',
						timeout: HANG_BOUND_MS,
						env: { ...process.env, GITHUB_ACTIONS: 'true', GITHUB_STEP_SUMMARY: summary }
					}
				);
				assert.ifError(result.error);
				check(
					'timing diagnostics retain native failure or elevate only timing failure',
					result.status === (code || 1) && result.signal === null
				);
				check(
					'timing diagnostics preserve exact original stdout prefix',
					result.stdout.startsWith(output)
				);
				check(
					'timing diagnostics preserve exact original stderr prefix',
					result.stderr.startsWith(rawStderr)
				);
				check(
					'timing failure reason is visible outside the JSON receipt',
					result.stderr.includes('Lua timing INCOMPLETE:')
				);
				const json = JSON.parse(fs.readFileSync(receipt, 'utf8'));
				assert.deepStrictEqual(json.timing_errors, expected);
				check(
					'timing diagnostics retain authoritative assertion counts and failures',
					json.passed === 13569 &&
						json.failed === 0 &&
						json.failures.length === 0 &&
						json.exit_code === (code || 1)
				);
				check(
					'timing diagnostics distinguish parsed records from timing errors',
					json.timings.length === 2 &&
						result.stderr.includes(
							'Lua timing INCOMPLETE: 3 error(s), 2 parsed record(s). Timing input: child stdout.'
						)
				);
				for (const detail of expected.slice(0, 2))
					check('exact timing reason reaches ordinary logs', result.stderr.includes(detail));
				check(
					'timing diagnostics provide retained receipt and separate-stream rerun context',
					result.stderr.includes(`Inspect timing_errors in ${receipt}.`) &&
						result.stderr.includes('stdout and stderr captured separately')
				);
				check(
					'timing diagnostic details cannot forge a GitHub error command',
					!result.stderr.split(/\r\n|\r|\n/).some((line) => line.startsWith('::error::')) &&
						result.stdout.includes(
							'clock%25failed%0A::error::not-an-annotation%0D::error::not-a-cr-annotation%0D%0A::error::not-a-crlf-annotation'
						)
				);
				check(
					'GitHub summary identifies incomplete timing despite passing assertions',
					result.stdout.includes(`::notice title=${name} timing incomplete::`) &&
						result.stdout.includes('13\u202F569 passed, 0 failed — Lua timing INCOMPLETE')
				);
				check(
					'step summary retains precise timing causes',
					fs.readFileSync(summary, 'utf8').includes(expected[0])
				);
			}
		}
		fs.writeFileSync(transcript, output);
		const parsed = launch(
			process.execPath,
			[reporter, '--name', 'captured-lua', '--', 'PARSE_FILE', transcript],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: { ...process.env, GITHUB_ACTIONS: '', GITHUB_STEP_SUMMARY: '' }
			}
		);
		assert.ifError(parsed.error);
		check(
			'capture-file diagnostics avoid inventing stdout provenance or a JSON file',
			parsed.status === 1 &&
				parsed.stderr.includes('Timing input: capture file.') &&
				parsed.stderr.includes('Use --json to retain timing_errors.')
		);
		const valid = '# lua_timing ' + JSON.stringify(row) + '\nPassed tests: 1\nFailed tests: 0\n';
		fs.writeFileSync(transcript, valid);
		const stderrOnly = launch(
			process.execPath,
			[
				reporter,
				'--name',
				'stdout-custody',
				'--json',
				receipt,
				'--',
				process.execPath,
				runner,
				transcript,
				'0'
			],
			{
				encoding: 'utf8',
				timeout: HANG_BOUND_MS,
				env: { ...process.env, GITHUB_ACTIONS: '', GITHUB_STEP_SUMMARY: '' }
			}
		);
		assert.ifError(stderrOnly.error);
		check(
			'stderr timing-shaped text does not become a stdout timing error',
			stderrOnly.status === 0 &&
				stderrOnly.stderr === rawStderr &&
				!stderrOnly.stdout.includes('timing INCOMPLETE')
		);
		assert.deepStrictEqual(JSON.parse(fs.readFileSync(receipt, 'utf8')).timing_errors, []);
	} finally {
		if (retired) fs.rmSync(folder, { recursive: true, force: true });
		else
			process.stderr.write(
				`Reporter fixture retained because child retirement is unknown: ${folder}\n`
			);
	}
}
testTimingDiagnostics();

/** Refuses malformed machine-row bytes without tightening human or stderr output. */
function testTimingUtf8() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-reporter-utf8-'));
	const reporter = path.resolve(__dirname, 'report.cjs');
	const transcript = path.join(folder, 'stdout.bin');
	const stderrFile = path.join(folder, 'stderr.bin');
	const runner = path.join(folder, 'runner.cjs');
	const receipt = path.join(folder, 'receipt.json');
	let retired = true;
	let complete = false;
	fs.writeFileSync(
		runner,
		"const fs=require('node:fs'); const bytes=fs.readFileSync(process.argv[2]); " +
			'const cuts=JSON.parse(process.argv[5]); cuts.push(bytes.length); let at=0; ' +
			'function emit() { const end=cuts.shift(); process.stdout.write(bytes.subarray(at,end)); at=end; ' +
			'if(cuts.length) setTimeout(emit,15); else { process.stderr.write(fs.readFileSync(process.argv[3])); ' +
			'process.exitCode=Number(process.argv[4]); } } emit();\n'
	);
	function launch(raw, mode, code = 0, stderr = Buffer.alloc(0), cuts = []) {
		fs.writeFileSync(transcript, raw);
		fs.writeFileSync(stderrFile, stderr);
		retired = false;
		const result = spawnSync(
			process.execPath,
			[
				reporter,
				'--name',
				'machine-row-utf8',
				'--json',
				receipt,
				'--',
				...(mode === 'file'
					? ['PARSE_FILE', transcript]
					: [process.execPath, runner, transcript, stderrFile, String(code), JSON.stringify(cuts)])
			],
			{
				timeout: HANG_BOUND_MS,
				env: { ...process.env, GITHUB_ACTIONS: '', GITHUB_STEP_SUMMARY: '' }
			}
		);
		retired =
			!result.error &&
			result.signal === null &&
			Number.isInteger(result.status) &&
			result.status >= 0;
		assert.ifError(result.error);
		check('UTF-8 probe child settles without a signal', retired);
		if (mode !== 'file') {
			check(
				'UTF-8 validation forwards every original stdout byte',
				result.stdout.subarray(0, raw.length).equals(raw)
			);
			check(
				'UTF-8 validation forwards every original stderr byte',
				result.stderr.subarray(0, stderr.length).equals(stderr)
			);
		}
		return { result, json: JSON.parse(fs.readFileSync(receipt, 'utf8')) };
	}
	try {
		for (const driver of ['linux', 'macos']) {
			const row = {
				schema: 1,
				driver,
				id: 1,
				kind: 'case',
				module: 'tests.unit.owner',
				name: 'NAME_TOKEN',
				status: 'pass',
				elapsed_ms: 0,
				timing_error: ''
			};
			const record = (name) =>
				Buffer.concat([
					Buffer.from('# lua_timing ' + JSON.stringify(row).split('NAME_TOKEN')[0]),
					name,
					Buffer.from(JSON.stringify(row).split('NAME_TOKEN')[1])
				]);
			const footer = Buffer.from('\nPassed tests: 1\nFailed tests: 0\n');
			for (const bytes of [[0xff], [0x80], [0xc3], [0xc0, 0xaf], [0xed, 0xa0, 0x80]]) {
				const raw = Buffer.concat([record(Buffer.from(bytes)), footer]);
				for (const mode of ['child', 'file']) {
					const { result, json } = launch(raw, mode);
					check(
						`${driver} ${mode}: malformed UTF-8 machine bytes fail the gate`,
						result.status === 1
					);
					assert.deepStrictEqual(json.timing_errors, ['Timing input line 1: invalid UTF-8']);
					assert.deepStrictEqual(json.timings, []);
					check(
						'invalid timing bytes do not rewrite assertion counts',
						json.passed === 1 && json.failed === 0
					);
				}
			}
			const name = 'français é 💻 �';
			const valid = Buffer.concat([record(Buffer.from(name)), footer]);
			for (const mode of ['child', 'file']) {
				const { result, json } = launch(valid, mode);
				check(
					`${driver} ${mode}: Unicode and literal replacement characters are valid`,
					result.status === 0
				);
				assert.deepStrictEqual(json.timings, [{ ...row, name }]);
				assert.deepStrictEqual(json.timing_errors, []);
			}
			const split = launch(valid, 'child', 0, Buffer.from('interleaved stderr\n'), [
				3,
				valid.indexOf(Buffer.from('é')) + 1,
				valid.indexOf(Buffer.from('💻')) + 2
			]);
			check(
				'valid UTF-8 survives prefix and multibyte child chunk boundaries',
				split.result.status === 0 && split.json.timings[0].name === name
			);
			const badRow = record(Buffer.from([0xff]));
			const bad = Buffer.concat([badRow, footer]);
			const native = launch(bad, 'child', 7);
			check(
				'UTF-8 timing refusal preserves an existing native failure',
				native.result.status === 7 && native.json.exit_code === 7
			);
			assert.deepStrictEqual(native.json.timing_errors, ['Timing input line 1: invalid UTF-8']);
			const human = launch(Buffer.concat([Buffer.from([0xff, 0x0a]), valid]), 'child', 0, badRow);
			check(
				'ordinary binary stdout and timing-shaped stderr are not machine rows',
				human.result.status === 0
			);
			assert.deepStrictEqual(human.json.timings, [{ ...row, name }]);
			assert.deepStrictEqual(human.json.timing_errors, []);
			for (const ending of ['\n', '\r\n', '']) {
				const prefix = Buffer.from('Passed tests: 1\r\nFailed tests: 0\r\n');
				for (const [bytes, invalid] of [
					[Buffer.from(name), false],
					[Buffer.from([0xc3]), true]
				]) {
					const raw = Buffer.concat([prefix, record(bytes), Buffer.from(ending)]);
					const parsed = parseResults(raw.toString('utf8'), raw);
					check(
						'raw timing rows preserve counts at LF, CRLF and final EOF',
						parsed.passed === 1 && parsed.failed === 0
					);
					assert.deepStrictEqual(
						parsed.timing_errors,
						invalid ? ['Timing input line 3: invalid UTF-8'] : []
					);
					assert.deepStrictEqual(parsed.timings, invalid ? [] : [{ ...row, name }]);
				}
			}
			const unfinished = Buffer.from('Passed tests: 1\nFailed tests: 0\n# lua_timing {"name":"');
			for (const mode of ['child', 'file']) {
				const { result, json } = launch(Buffer.concat([unfinished, Buffer.from([0xc3])]), mode);
				check(
					'a truncated final machine row cannot become a successful timing receipt',
					result.status === 1
				);
				assert.deepStrictEqual(json.timing_errors, ['Timing input line 3: invalid UTF-8']);
			}
		}
		// Windows publishes TAP duration lines, not a synthetic Lua driver tag.
		const tap = Buffer.concat([
			Buffer.from([0xff, 0x0a]),
			Buffer.from('ok 1 - français é 💻 �\n# duration_ms 1 0.125\n# 1 passed, 0 failed\n')
		]);
		for (const mode of ['child', 'file']) {
			const { result, json } = launch(tap, mode, 0, Buffer.from([0xff]));
			check(
				'native Windows TAP format is unaffected by Lua row decoding',
				result.status === 0 && json.format === 'tap' && json.passed === 1 && json.failed === 0
			);
		}
		const failedTap = launch(tap, 'child', 7);
		check('TAP native failure status is retained', failedTap.result.status === 7);
		complete = true;
	} finally {
		if (retired && complete) fs.rmSync(folder, { recursive: true, force: true });
		else process.stderr.write(`Reporter UTF-8 fixture retained for diagnosis: ${folder}\n`);
	}
}
testTimingUtf8();

/** Exercises actual fixture cleanup using recording launches that create no child process. */
function testTimingFixtureRetirement() {
	for (const [label, outcome, retained] of [
		[
			'launch throws',
			() => {
				throw new Error('owned launch refusal');
			},
			true
		],
		[
			'timeout',
			() => ({
				error: Object.assign(new Error('owned timeout'), { code: 'ETIMEDOUT' }),
				status: null,
				signal: 'SIGTERM'
			}),
			true
		],
		['signal', () => ({ status: null, signal: 'SIGTERM' }), true],
		['unknown exit', () => ({ status: null, signal: null }), true],
		['natural failure', () => ({ status: 1, signal: null, stdout: '', stderr: '' }), false]
	]) {
		let folder = '',
			calls = 0;
		try {
			assert.throws(() =>
				testTimingDiagnostics((command, args) => {
					calls++;
					assert.equal(command, process.execPath);
					const candidate = path.dirname(args[args.indexOf('--') + 2]);
					assert.equal(path.dirname(candidate), os.tmpdir());
					assert.ok(path.basename(candidate).startsWith('ergopti-reporter-timing-'));
					folder = candidate;
					return outcome();
				})
			);
			check(
				'recording fixture retirement observes one attempted launch: ' + label,
				calls === 1 && folder !== ''
			);
			check(
				'recording fixture cleanup respects observed retirement: ' + label,
				fs.existsSync(folder) === retained
			);
		} finally {
			// This recording port never starts a child, so its retained fixture is owned and idle.
			if (folder) fs.rmSync(folder, { recursive: true, force: true });
		}
	}
}
testTimingFixtureRetirement();

/** The run timing tool shares this file: it is the other reader of CI duration evidence. */
function testRunTiming() {
	const timing = require('../ci/verdicts/run-timing.cjs');
	const job = (name, attempt, start, end, steps = []) => ({
		name,
		run_attempt: attempt,
		conclusion: 'success',
		created_at: '2026-10-23T01:00:00Z',
		started_at: start,
		completed_at: end,
		steps
	});
	const original = job('Linux / Build', 1, '2026-10-23T01:10:00Z', '2026-10-23T01:20:00Z', [
		{ name: 'Build', started_at: '2026-10-23T01:10:00Z', completed_at: '2026-10-23T01:19:00Z' },
		{ name: 'Skipped', started_at: null, completed_at: null }
	]);
	const summary = timing.summarize([
		original,
		// A partial rerun lists the unrerun job again under attempt 2 with the same times.
		{ ...original, run_attempt: 2 },
		job('macOS / Build', 1, '2026-10-23T01:05:00Z', '2026-10-23T01:45:00Z'),
		job('Linux / Never started', 1, null, null)
	]);
	check('timing: a carried-over copy is not counted twice', summary.lanes[1].jobs === 1);
	check('timing: wall clock spans the first start to the last end', summary.wall_ms === 40 * 60000);
	check(
		'timing: lanes are ranked by wall clock',
		summary.lanes.map((row) => row.lane).join() === 'macOS,Linux'
	);
	check(
		'timing: a step without times is skipped, not read as zero',
		summary.steps.length === 1 && summary.steps[0].elapsed_ms === 9 * 60000
	);
	check(
		'timing: queue time is the wait before the start',
		summary.jobs.find((row) => row.job === 'Linux / Build').queued_ms === 10 * 60000
	);
	check('timing: durations read as minutes and seconds', timing.clock(723000) === '12m 03s');
	let refused = false;
	try {
		timing.summarize([job('Linux / Never started', 1, null, null)]);
	} catch {
		refused = true;
	}
	check('timing: a run with no timed job is refused', refused);
	const pages = [
		{ total_count: 3, jobs: [original, original] },
		{ total_count: 3, jobs: [original] }
	];
	const endpoints = [];
	const read = timing.readJobs('7', (endpoint) => {
		endpoints.push(endpoint);
		return pages.shift();
	});
	check(
		'timing: jobs are read in pages of thirty until the count is reached',
		read.length === 3 && endpoints.length === 2 && endpoints[1].endsWith('per_page=30&page=2')
	);
	// (ci-step-timing-summary) the run writes its own per-step elapsed summary.
	const markdown = timing.renderMarkdown(summary);
	check(
		'timing: the job summary has a lane, job and step table',
		markdown.includes('| macOS | 40m 00s | 1 |') &&
			markdown.includes('| Linux / Build | 10m 00s | 10m 00s | success |') &&
			markdown.includes('| Build | Linux / Build | 9m 00s | - |')
	);
	check(
		'timing: a pipe in a name cannot break the table',
		timing
			.renderMarkdown({ ...summary, steps: [{ ...summary.steps[0], step: 'a | b' }] })
			.includes('| a \\| b |')
	);
	const written = [];
	const logged = [];
	const env = {
		GITHUB_RUN_ID: '9',
		GITHUB_REPOSITORY: 'owner/repo',
		GITHUB_STEP_SUMMARY: '/summary.md'
	};
	const answered = timing.writeStepSummary({
		env,
		top: 40,
		readApi: (endpoint) => {
			endpoints.push(endpoint);
			return {
				total_count: 2,
				jobs: [original, job('Release / Verify', 1, '2026-10-23T01:30:00Z', null)]
			};
		},
		append: (file, text) => written.push([file, text]),
		log: (line) => logged.push(line)
	});
	check(
		'timing: the step summary reads the current run of the current repository',
		answered === true &&
			endpoints[endpoints.length - 1].startsWith('repos/owner/repo/actions/runs/9/jobs?')
	);
	check(
		'timing: the unfinished summarizing job is left out of the summary',
		written.length === 1 &&
			written[0][0] === '/summary.md' &&
			!written[0][1].includes('Release / Verify')
	);
	written.length = 0;
	const unread = timing.writeStepSummary({
		env,
		top: 40,
		readApi: () => {
			throw new Error('HTTP 403: Resource not accessible by integration');
		},
		append: (file, text) => written.push([file, text]),
		log: (line) => logged.push(line)
	});
	check(
		'timing: an unreadable API is written into the summary and warned, not hidden',
		unread === false &&
			written[0][1].includes('HTTP 403') &&
			logged.some(
				(line) => line.startsWith('::warning title=CI timing::') && line.includes('HTTP 403')
			)
	);
	let outside = false;
	try {
		timing.writeStepSummary({
			env: { GITHUB_RUN_ID: '9' },
			top: 40,
			readApi() {},
			append() {},
			log() {}
		});
	} catch {
		outside = true;
	}
	check('timing: the step summary refuses to run outside GitHub Actions', outside);
}
testRunTiming();

testOutputDrain()
	.then(() => {
		console.log(
			`\x1b[32m[OK] report.cjs parser: ${checks} assertion(s) passed (TAP + Lua formats).\x1b[0m`
		);
	})
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
