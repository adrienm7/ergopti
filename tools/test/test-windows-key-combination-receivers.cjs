// tools/test/test-windows-key-combination-receivers.cjs

/**
 * ==============================================================================
 * MODULE: Key Combination Probe Receiver Tests
 * DESCRIPTION:
 * Holds what the supplemental Windows probe accepts of a dry selection, of a timed
 * run, of its retained outputs and of its end, on modeled observations.
 *
 * ROOT CAUSE ENCODED:
 * These controls ran a copy cut out of the script in a virtual machine, in one
 * file with the digest of its text: a changed line failed for its spelling, and
 * nobody knew whether a control would have seen it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { controls, digest, loadReceivers, scratch } = require('./fixtures/windows-cohort-probe.cjs');

const { R, validateAhkSuiteManifest } = loadReceivers();
const { test, refused, count } = controls();
// Literal two-case observations exercise acceptance. They are not the 28 native test results.
const cohort = { id: 'modeled-two', planned: 2, expected_names: ['alpha', 'beta'] };
const dry =
	'\uFEFF# [boot] fixture\r\n1..2\r\n# --only modeled - 2 of 99 test(s) selected.\r\n# dry-run - skipping execution.\r\n';
const first = 'RUNNING 1/2 - alpha\r\nok 1 - alpha\r\n# duration_ms 1 1.000\r\n';
const second = 'RUNNING 2/2 - beta\r\nok 2 - beta\r\n# duration_ms 2 2.000\r\n';
const prefix = '\uFEFF# [boot] fixture\r\n1..2\r\n';
const footer = '# 2 passed, 0 failed.\r\n';
const actual = prefix + first + second + footer;
const goodExit = () => ({
	started: true,
	disposed: true,
	timeout: false,
	native_exit_code: 0,
	signal: null
});
const native = (text, exit = goodExit(), selected = cohort) => {
	const manifest = validateAhkSuiteManifest(text);
	R.receiveExecution(text, exit, selected, manifest);
	return manifest;
};
test('original modeled dry and timed owners accept complete literal observations', () => {
	R.receiveDrySelection(dry, goodExit(), cohort);
	const manifest = native(actual);
	assert.equal(manifest.executed_count, 2);
	assert.equal(manifest.timed_count, 2);
});
test('dry owner refuses missing plan', () =>
	refused(
		() => R.receiveDrySelection(dry.replace('1..2\r\n', ''), goodExit(), cohort),
		'count differs'
	));
test('dry owner refuses a wrong selection count', () =>
	refused(
		() => R.receiveDrySelection(dry.replace('1..2', '1..3'), goodExit(), cohort),
		'count differs'
	));
test('dry owner refuses duplicate matching plans', () =>
	refused(() => R.receiveDrySelection(dry + '1..2\r\n', goodExit(), cohort), 'count differs'));
test('dry owner refuses additional different plan', () =>
	refused(
		() => R.receiveDrySelection(dry + '1..999\r\n', goodExit(), cohort),
		'additional or malformed plans'
	));
test('dry owner refuses additional malformed plan', () =>
	refused(
		() => R.receiveDrySelection(dry + '1..oops\r\n', goodExit(), cohort),
		'additional or malformed plans'
	));
test('dry owner refuses absent marker', () =>
	refused(
		() =>
			R.receiveDrySelection(
				dry.replace('# dry-run - skipping execution.\r\n', ''),
				goodExit(),
				cohort
			),
		'marker'
	));
test('dry owner refuses duplicate marker', () =>
	refused(
		() => R.receiveDrySelection(dry + '# dry-run - skipping execution.\r\n', goodExit(), cohort),
		'marker'
	));
test('dry owner refuses executed subject', () =>
	refused(() => R.receiveDrySelection(dry + first, goodExit(), cohort), 'executed subjects'));
test('dry owner refuses zero selection instead of accepting a dry exit', () =>
	refused(
		() => R.receiveDrySelection(dry.replace('1..2', '1..0'), goodExit(), cohort),
		'count differs'
	));
for (const [name, change] of [
	['nonzero exit', { native_exit_code: 1 }],
	['unknown exit', { native_exit_code: null }],
	['signal', { signal: 'SIGKILL' }],
	['timeout despite exit zero', { timeout: true }]
])
	test(`dry owner refuses ${name}`, () =>
		refused(
			() => R.receiveDrySelection(dry, { ...goodExit(), ...change }, cohort),
			'native dry selection failed'
		));
test('timed owner refuses missing terminal result', () =>
	refused(() => native(actual.replace('ok 2 - beta\r\n', '')), 'manifest incomplete'));
test('timed owner refuses missing duration', () =>
	refused(() => native(actual.replace('# duration_ms 2 2.000\r\n', '')), 'manifest incomplete'));
test('timed owner refuses duplicate result', () =>
	refused(() => native(actual.replace(footer, 'ok 2 - beta\r\n' + footer)), 'manifest incomplete'));
test('timed owner refuses failed native assertion and matching failed footer', () =>
	refused(
		() =>
			native(
				actual
					.replace('ok 2 - beta', 'not ok 2 - beta — independent refusal')
					.replace(footer, '# 1 passed, 1 failed.\r\n')
			),
		'native assertions failed'
	));
test('timed owner refuses missing footer', () =>
	refused(() => native(actual.replace(footer, '')), 'manifest incomplete'));
test('timed owner refuses wrong running total', () =>
	refused(() => native(actual.replace('RUNNING 2/2', 'RUNNING 2/3')), 'manifest incomplete'));
test('timed owner refuses renamed genuine ordinal', () =>
	refused(() => native(actual.replaceAll('beta', 'gamma')), 'names/order differ'));
test('timed owner refuses out-of-plan ordinal', () =>
	refused(
		() =>
			native(
				actual
					.replaceAll('2/2', '3/2')
					.replace('ok 2 ', 'ok 3 ')
					.replace('duration_ms 2 ', 'duration_ms 3 ')
			),
		'manifest incomplete'
	));
test('timed owner refuses reversed complete raw triples even when sorted manifest is complete', () => {
	const reversed = prefix + second + first + footer;
	assert.equal(validateAhkSuiteManifest(reversed).complete, true);
	refused(() => native(reversed), 'raw native.*order differs');
});
test('timed owner refuses interleaved start boundaries', () => {
	const interleaved =
		prefix +
		'RUNNING 1/2 - alpha\r\nRUNNING 2/2 - beta\r\nok 1 - alpha\r\n# duration_ms 1 1.000\r\nok 2 - beta\r\n# duration_ms 2 2.000\r\n' +
		footer;
	assert.equal(validateAhkSuiteManifest(interleaved).complete, true);
	refused(() => native(interleaved), 'raw native.*order differs');
});
test('timed owner refuses late first duration after next subject', () => {
	const late =
		prefix +
		first.replace('# duration_ms 1 1.000\r\n', '') +
		second +
		'# duration_ms 1 1.000\r\n' +
		footer;
	assert.equal(validateAhkSuiteManifest(late).complete, true);
	refused(() => native(late), 'raw native.*order differs');
});
test('timed owner refuses footer before last duration', () =>
	refused(
		() =>
			native(
				actual.replace(
					second + footer,
					second.replace('# duration_ms 2 2.000\r\n', '') + footer + '# duration_ms 2 2.000\r\n'
				)
			),
		'raw native.*order differs'
	));
for (const [name, change] of [
	['nonzero exit', { native_exit_code: 1 }],
	['unknown exit', { native_exit_code: null }],
	['signal', { signal: 'SIGTERM' }],
	['timeout despite complete transcript', { timeout: true }]
])
	test(`timed owner refuses ${name}`, () =>
		refused(() => native(actual, { ...goodExit(), ...change }), 'native process failed'));
/** What the reader of the receipts would say, changed in one place. */
const received = (change) => {
	const manifest = structuredClone(validateAhkSuiteManifest(actual));
	change(manifest);
	return () => R.receiveExecution(actual, goodExit(), cohort, manifest);
};
test('timed owner refuses a full count beside a failure or an error', () => {
	refused(
		received((manifest) => (manifest.failed = 1)),
		'native assertions failed'
	);
	refused(
		received((manifest) => manifest.errors.push('x')),
		'native assertions failed'
	);
});
test('timed owner refuses a row without its place, its result or its time', () => {
	for (const change of [{ index: 9 }, { status: 'not ok' }, { duration_ms: NaN }])
		refused(
			received((manifest) => Object.assign(manifest.executed[1], change)),
			'missing native terminal/timing receipts'
		);
});
test('timed owner refuses the time of another subject in the raw text', () => {
	const manifest = validateAhkSuiteManifest(actual);
	const swapped = actual.replace('# duration_ms 1 ', '# duration_ms 2 ');
	refused(() => R.receiveExecution(swapped, goodExit(), cohort, manifest), 'raw native.*differs');
});
test('timed owner accepts a plan right after the framing prefix, and more subjects', () => {
	const names = ['a', 'b', 'c', 'd', 'e'];
	const rows = names.map((name, at) =>
		[
			`RUNNING ${at + 1}/5 - ${name}`,
			`ok ${at + 1} - ${name}`,
			`# duration_ms ${at + 1} 1.000`
		].join('\r\n')
	);
	const text = ['1..5', ...rows, '# 5 passed, 0 failed.\r\n'].join('\r\n');
	const five = { id: 'five', planned: 5, expected_names: names };
	const manifest = validateAhkSuiteManifest(text);
	R.receiveExecution(`\uFEFF${text}`, goodExit(), five, manifest);
});
const temporary = scratch('windows91-receiver-controls-');
let files = 0;
function captured(tap, stdout, stderr) {
	const name = path.join(temporary, String(++files));
	const entry = { mode: 'modeled-capture' };
	for (const [key, bytes] of Object.entries({ tap, stdout, stderr })) {
		entry[key] = `${name}.${key}`;
		fs.writeFileSync(entry[key], bytes, { flag: 'wx' });
		entry[`${key}_present`] = true;
		entry[`${key}_sha256`] = digest(bytes);
	}
	return entry;
}
const tapBytes = Buffer.from(actual);
const stdoutBytes = Buffer.from(actual.slice(1));
const empty = Buffer.alloc(0);
try {
	test('capture accepts required canonical framing and exact complete payload without normalization', () => {
		const entry = captured(tapBytes, stdoutBytes, empty);
		R.receiveCanonical(entry, actual);
		assert.equal(entry.stdout_equals_canonical, true);
		assert.equal(entry.stderr_empty, true);
		assert.equal(entry.canonical_framing, 'required-EF-BB-BF');
	});
	test('capture refuses missing file receipt', () =>
		refused(
			() =>
				R.receiveCanonical(
					{ ...captured(tapBytes, stdoutBytes, empty), stdout_present: false },
					actual
				),
			'missing complete output'
		));
	test('capture refuses post-exit canonical drift', () => {
		const entry = captured(tapBytes, stdoutBytes, empty);
		fs.appendFileSync(entry.tap, 'changed');
		refused(() => R.receiveCanonical(entry, actual), 'images changed');
	});
	test('capture refuses retained-string divergence', () =>
		refused(
			() => R.receiveCanonical(captured(tapBytes, stdoutBytes, empty), actual + 'changed'),
			'retained child result'
		));
	test('capture refuses invalid UTF-8 instead of replacement-normalizing', () => {
		const invalid = Buffer.from([239, 187, 191, 255]);
		refused(
			() =>
				R.receiveCanonical(captured(invalid, Buffer.from([255]), empty), invalid.toString('utf8')),
			'retained child result'
		);
	});
	test('capture refuses absent mandatory canonical framing', () =>
		refused(
			() => R.receiveCanonical(captured(stdoutBytes, stdoutBytes, empty), actual.slice(1)),
			'framing prefix is missing'
		));
	test('capture accepts a prefix alone and refuses one that differs by a byte', () => {
		R.receiveCanonical(captured(Buffer.from('\uFEFF'), empty, empty), '\uFEFF');
		for (const other of ['\uFEFE', '\uFE3F', '\u1EFF'])
			refused(
				() =>
					R.receiveCanonical(
						captured(Buffer.from(other + actual.slice(1)), stdoutBytes, empty),
						other + actual.slice(1)
					),
				'framing prefix is missing'
			);
	});
	test('capture refuses duplicate canonical framing', () =>
		refused(
			() =>
				R.receiveCanonical(
					captured(Buffer.concat([tapBytes.subarray(0, 3), tapBytes]), stdoutBytes, empty),
					'\uFEFF' + actual
				),
			'complete stdout differs'
		));
	test('capture refuses unexpected stdout framing instead of optional BOM stripping', () =>
		refused(
			() => R.receiveCanonical(captured(tapBytes, tapBytes, empty), actual),
			'complete stdout differs'
		));
	test('capture refuses stdout suffix', () =>
		refused(
			() =>
				R.receiveCanonical(
					captured(tapBytes, Buffer.concat([stdoutBytes, Buffer.from('noise')]), empty),
					actual
				),
			'complete stdout differs'
		));
	test('capture refuses partial stdout', () =>
		refused(
			() => R.receiveCanonical(captured(tapBytes, stdoutBytes.subarray(0, -1), empty), actual),
			'complete stdout differs'
		));
	test('capture refuses newline normalization', () =>
		refused(
			() =>
				R.receiveCanonical(
					captured(tapBytes, Buffer.from(actual.slice(1).replaceAll('\r\n', '\n')), empty),
					actual
				),
			'complete stdout differs'
		));
	test('capture refuses any stderr despite complete TAP', () =>
		refused(
			() => R.receiveCanonical(captured(tapBytes, stdoutBytes, Buffer.from('warning')), actual),
			'stderr is not empty'
		));
} finally {
	// Only this explicitly owned receiver-test directory; no native or source path cleanup.
	fs.rmSync(temporary, { recursive: true, force: false });
}
const cohorts = () => [
	{ status: 'PASS', manifest: { executed_count: 1 } },
	{ status: 'PASS', manifest: { executed_count: 1 } }
];
const children = () => [goodExit(), goodExit(), goodExit(), goodExit()];
test('retirement accepts four acknowledged children and exact aggregate', () =>
	R.receiveRetirement(children(), cohorts(), 4, 2));
test('retirement refuses missing child', () =>
	refused(() => R.receiveRetirement(children().slice(1), cohorts(), 4, 2), 'four-child'));
test('retirement refuses started child without exit acknowledgment', () =>
	refused(
		() =>
			R.receiveRetirement(
				[{ ...goodExit(), disposed: false }, ...children().slice(1)],
				cohorts(),
				4,
				2
			),
		'four-child'
	));
test('retirement refuses unstarted allocation even if marked disposed', () =>
	refused(
		() =>
			R.receiveRetirement(
				[{ ...goodExit(), started: false }, ...children().slice(1)],
				cohorts(),
				4,
				2
			),
		'four-child'
	));
test('retirement refuses timeout before continued allocation', () =>
	refused(
		() =>
			R.receiveRetirement(
				[{ ...goodExit(), timeout: true }, ...children().slice(1)],
				cohorts(),
				4,
				2
			),
		'four-child'
	));
test('retirement refuses failed cohort', () =>
	refused(
		() => R.receiveRetirement(children(), [{ status: 'FAIL' }, cohorts()[1]], 4, 2),
		'not every|Not every'
	));
test('retirement refuses incorrect aggregate', () =>
	refused(() => R.receiveRetirement(children(), cohorts(), 4, 3), 'aggregate differs'));
const sourceFrame = { 'a.ahk': 'source-a', 'b.ahk': 'source-b' };
test('source receiving retains unchanged ordered frame', () =>
	R.receiveSourcePins({ ...sourceFrame }, sourceFrame, 'source refusal'));
test('source receiving refuses changed image', () =>
	refused(
		() =>
			R.receiveSourcePins({ ...sourceFrame, 'b.ahk': 'changed' }, sourceFrame, 'source refusal'),
		'source refusal'
	));
test('source receiving refuses missing source', () =>
	refused(
		() => R.receiveSourcePins({ 'a.ahk': 'source-a' }, sourceFrame, 'source refusal'),
		'source refusal'
	));
test('source receiving refuses added unknown source', () =>
	refused(
		() =>
			R.receiveSourcePins({ ...sourceFrame, 'c.ahk': 'source-c' }, sourceFrame, 'source refusal'),
		'source refusal'
	));
test('source receiving refuses changed key order', () =>
	refused(
		() =>
			R.receiveSourcePins(
				{ 'b.ahk': 'source-b', 'a.ahk': 'source-a' },
				sourceFrame,
				'source refusal'
			),
		'source refusal'
	));
test('HEAD receiving accepts exact actual commit', () =>
	R.receiveHead('received-head', 'received-head', 'HEAD refusal'));
test('HEAD receiving refuses changed commit', () =>
	refused(() => R.receiveHead('changed-head', 'received-head', 'HEAD refusal'), 'HEAD refusal'));
test('HEAD receiving refuses missing actual commit', () =>
	refused(() => R.receiveHead(undefined, 'received-head', 'HEAD refusal'), 'HEAD refusal'));
console.log(`PASS key combination probe receivers: ${count()} controls`);
