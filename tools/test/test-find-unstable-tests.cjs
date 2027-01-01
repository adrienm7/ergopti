// tools/test/test-find-unstable-tests.cjs

/**
 * ==============================================================================
 * MODULE: Unstable Test Detector Tests
 * DESCRIPTION:
 * Each shape must be found in the spelling that once failed a correct driver,
 * and must leave alone the spelling that replaced it: a detector that misses the
 * first is a false green, one that refuses the second gets switched off.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { rel } = require('../lib/repo-paths.cjs');
const { SHAPES, countsIn, findingsOf } = require('./find-unstable-tests.cjs');

const RECEIPT_WAIT = '	while !FileExist(Path) && TickElapsed(Started) < Bound\n		Sleep(10)\n';

const SAMPLES = [
	[
		'ahk',
		'receipt-by-name',
		[
			`${RECEIPT_WAIT}	_Require(FileExist(Path), "acknowledged")\n	return FileRead(Path, "UTF-8")`,
			'	while !FileExist(Root . "\\held") {\n		Sleep(1)\n	}\n	Hwnd := FileRead(Root . "\\held")'
		],
		[
			`${RECEIPT_WAIT}	return TestReadPublished(Path, "UTF-8")`,
			`${RECEIPT_WAIT}	return FileRead(Other, "UTF-8")`,
			`${RECEIPT_WAIT}	try return FileRead(Path, "UTF-8")`,
			'	Text := FileRead(Path, "UTF-8")'
		]
	],
	[
		'ahk',
		'short-deadline',
		[
			'	while State.Calls == 0 && TickElapsed(Started) < 15000 {',
			'		&& ((A_TickCount - Started) & 0xFFFFFFFF) < 5000',
			'	AssertTrue(WinWaitActive("ahk_id " . Target.Hwnd, , 2), "active")',
			'	ProcessWaitClose(Pid, 5)',
			'	while !Done && !TickExpired64(Started, 10000)',
			'	Deadline := A_TickCount + 5000',
			"		. 'while !FileExist(A_Args[1]) && A_TickCount - Started < 15000`n Sleep(10)`n'",
			'_Await(Condition, TimeoutMs := 3000) {',
			'_Wait(Root, Name) => TestAwaitReceipt(Root . "\\" . Name, "It must arrive: " . Name, 3000)'
		],
		[
			'	while State.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {',
			'	while !Ready && TickElapsed(Started) < 2 * TEST_NATIVE_SETTLE_TIMEOUT_MS {',
			'	while A_TickCount - Started < 100',
			"		. 'while !FileExist(A_Args[1]) && ProcessExist(A_Args[2])`n Sleep(10)`n'",
			'	WinWaitActive("ahk_id " . Target.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)',
			'	WinWaitClose("ahk_id " . Hwnd)',
			'	Bytes := ClipWait(0, 1)',
			'_Wait(Root, Name) => TestAwaitReceipt(Root . "\\" . Name, "It must arrive: " . Name)',
			'	Now := A_TickCount + 1000',
			'	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS'
		]
	],
	[
		'lua',
		'short-deadline',
		['	local deadline = uv.hrtime() + 3000000000', '	local deadline = uv.hrtime() + 10 * 1e9'],
		[
			'	local deadline = uv.hrtime() + 60e9',
			'	local deadline = uv.hrtime() + 50000000',
			'	local deadline = uv.hrtime() + 2 * operation_ms * 1000000'
		]
	],
	[
		'js',
		'short-deadline',
		[
			'		script.runInContext(context, { timeout: 1000 });',
			"		spawnSync(bash, ['-c', text], { encoding: 'utf8', timeout: 5_000 });",
			'const START_TIMEOUT_MS = 15000;'
		],
		[
			'		script.runInContext(context, { timeout: HANG_BOUND_MS });',
			'	await page.waitForSelector(selector, { timeout: 120000 });',
			'const BOOT_TIMEOUT_MS = 90_000;',
			'const RECORD_TIMEOUT_MS = 20 * 60 * 1000;',
			'		counts: { pass: 1, fail: 1, timeout: 1 },'
		]
	],
	[
		'ahk',
		'wall-clock-budget',
		[
			'		Assert(P95 < 5,',
			'	Assert(Elapsed < 2000, "100000 reads")',
			'		AssertTrue(Slowest < _TCA_ADMISSION_BUDGET_MS,'
		],
		[
			'	Assert(Cost < 20, "against one judgement")',
			'	Assert(!InStr(Src, "return (A_TickCount - Record.ShownAt) < DISPLAY_MS"),',
			'	AssertTrue(Elapsed >= CB_PASTE_READER_WAIT_MS, "not before the bound")',
			'	AssertTrue(TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS,'
		]
	],
	['ahk', 'fixed-sleep', ['		Sleep(150)'], ['		Sleep(10)', '		Sleep(-1)', '		Sleep(PollMs)']],
	[
		'lua',
		'wall-clock-budget',
		[
			'	helpers.assert_true(outcome.elapsed_ms < 4500, "bounded")',
			'	assert(duration >= 25 and duration < 1000)'
		],
		[
			'	helpers.assert_true(outcome.ticks >= 5, "the loop turned")',
			'	assert(duration >= 25, "no early timer")'
		]
	],
	[
		'lua',
		'fixed-sleep',
		['	os.execute("sleep 1")'],
		['	run_until(function() return child.is_settled() end)']
	],
	[
		'lua',
		'fixed-port',
		['	server:bind("127.0.0.1", 8080)'],
		['	assert(server:bind("127.0.0.1", 0))']
	],
	[
		'js',
		'wall-clock-budget',
		["	assert(Date.now() - started < 2000, 'linear');"],
		["	assert.ok(Date.now() - started >= 350, 'slow holds its answer');"]
	],
	[
		'js',
		'fixed-sleep',
		[
			'	await new Promise((resolve) => setTimeout(resolve, 500));',
			'	await page.waitForTimeout(300);'
		],
		["	await page.waitForSelector('#ready');"]
	],
	['js', 'fixed-port', ['	server.listen(8123);'], ["	server.listen(0, '127.0.0.1');"]],
	[
		'js',
		'checkout-write',
		["	fs.writeFileSync(path.join(ROOT, 'sample.json'), text);"],
		[
			'	fs.copyFileSync(path.join(ROOT, file), path.join(fixture, file));',
			'	fs.writeFileSync(path.join(fixture, name), text);'
		]
	],
	['js', 'unseeded-random', ['	const size = Math.random() * 10;'], ['	const size = draw(10);']]
];

for (const [language, shape, found, left] of SAMPLES) {
	for (const line of found)
		assert.deepEqual(
			findingsOf(line, language).map((finding) => finding.shape),
			[shape],
			`${language} ${shape} must be found: ${line.trim()}`
		);
	for (const line of left)
		assert.deepEqual(findingsOf(line, language), [], `must be left alone: ${line.trim()}`);
}
for (const [shape, { instead, ...languages }] of Object.entries(SHAPES))
	for (const language of Object.keys(languages))
		assert.ok(
			SAMPLES.some(([sampled, name]) => sampled === language && name === shape),
			`${shape} has a ${language} sample (instead: ${instead})`
		);
const [sample] = SAMPLES[0][2];
assert.deepEqual(findingsOf(`	; ${sample.trim()}`, 'ahk'), [], 'a comment waits for nothing');
assert.deepEqual(
	findingsOf(`	; host-bound: the protocol itself lasts 15 s.\n${sample}`, 'ahk'),
	[],
	'a use with its reason is accepted'
);
assert.equal(findingsOf(`	; host-bound:\n${sample}`, 'ahk').length, 1, 'an empty reason is none');

// A test of the tools wrote folders in the checkout, unseen: it was a .js file, deeper
// than the ones that were read.
const DEEP = rel('tools.test', 'mutation/tools/mutation-lanes/sandbox.test.js');
assert.ok(countsIn(DEEP, 'checkout-write'), 'no test of the tools may write in the checkout');
assert.equal(countsIn(DEEP, 'fixed-sleep'), false, 'the sleeps there are not counted');
assert.ok(countsIn(rel('tools.test', 'test-find-unstable-tests.cjs'), 'fixed-sleep'));
assert.ok(countsIn(rel('packages', 'services/ai/tests/windows/unit/test_a.ahk'), 'fixed-sleep'));

console.log('unstable test detector: every shape found, every replacement left alone.');
