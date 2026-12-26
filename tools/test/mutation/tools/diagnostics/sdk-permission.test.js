// tools/test/mutation/tools/diagnostics/sdk-permission.test.js

/**
 * ==============================================================================
 * MODULE: SDK Permission Evidence Tests
 * DESCRIPTION: The one-case observation judge, its marker and the native source contract of
 * sdk_permission_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const {
	sdk,
	METHOD,
	SUITE,
	NAME,
	MARKER,
	ROOT,
	sum,
	PASSING,
	judge,
	errors,
	replaced,
	inserted,
	SOURCE,
	WORKER
} = require('./lib/sdk.cjs');

test('the frozen identities are exact', () => {
	assert.equal(sdk.METHOD, METHOD);
	assert.equal(sdk.SUITE, SUITE);
	assert.equal(sdk.NAME, NAME);
	assert.equal(sdk.FILTER, `${SUITE}.${METHOD}`);
	assert.equal(sdk.STEP, 'Observe the actual no-prompt SDK permission API independently');
	assert.equal(sdk.MARKER, MARKER);
});

test('one case with one canonical observation yields the exact verdict', () => {
	const lines = PASSING();
	lines.splice(4, 0, '', '  ', 'narrative', 'xerror: no', 'x Test Case y', 'tests skippedx');
	assert.deepEqual(judge(lines), {
		schema: 1,
		scope: 'native-test-product-sdk-permission-metadata-only',
		complete: true,
		method: METHOD,
		osstatus: -1744,
		caller: 'native-test-product',
		catalogue_qualified: false,
		signed_application_qualified: false,
		osascript_principal_qualified: false,
		script_status: 0,
		capture_status: 0,
		errors: []
	});
});

test('the observed status is a canonical signed 32-bit integer', () => {
	for (const code of ['0', '1', '-1', '10', '2147483647', '-2147483648']) {
		assert.deepEqual(errors(PASSING(code)), [], code);
		assert.equal(judge(PASSING(code)).osstatus, Number(code));
	}
	for (const code of [
		'2147483648',
		'-2147483649',
		'-0',
		'01',
		'+1',
		'1.0',
		'1.5',
		'1e3',
		' 1',
		'1 ',
		'x',
		'',
		'x1',
		'1x',
		'99999999999999999999'
	]) {
		const result = judge(PASSING(code));
		assert.deepEqual(result.errors, ['unadmitted-sdk-marker', 'incomplete'], code);
		assert.equal(result.osstatus, null, code);
	}
});

test('the marker must be the whole line, inside the case, exactly once', () => {
	const prefixed = judge(replaced(4, 'x ' + MARKER + '0'));
	assert.deepEqual(prefixed.errors, ['unadmitted-sdk-marker', 'incomplete']);
	// A line of the marker's length before the digits is still not the marker.
	const forged = 'SDK_PERMISSION_OBSERVATION'.padEnd(MARKER.length, '.') + '5';
	assert.deepEqual(errors(replaced(4, forged)), ['unadmitted-sdk-marker', 'incomplete']);
	const early = PASSING();
	[early[3], early[4]] = [early[4], early[3]];
	assert.deepEqual(errors(early), ['unadmitted-sdk-marker', 'incomplete']);
	const late = PASSING();
	[late[4], late[5]] = [late[5], late[4]];
	assert.deepEqual(errors(late), ['unadmitted-sdk-marker', 'incomplete']);
	assert.deepEqual(errors(inserted(5, MARKER + '0')), ['unadmitted-sdk-marker', 'incomplete']);
	assert.equal(judge(inserted(5, MARKER + '0')).osstatus, -1744);
	const none = PASSING();
	none.splice(4, 1);
	assert.deepEqual(errors(none), ['incomplete']);
});

test('each frame must be the expected one', () => {
	assert.deepEqual(errors(replaced(0, h.SUITE_LINE('All tests', 'started'))), ['test-frame']);
	assert.deepEqual(errors(replaced(6, h.SUITE_LINE(SUITE, 'failed'))), ['test-frame']);
	assert.deepEqual(errors([...PASSING(), h.SUITE_LINE(ROOT, 'started')]), [
		'test-frame',
		'incomplete'
	]);
	assert.deepEqual(errors(PASSING().slice(0, -1)), ['incomplete']);
	assert.deepEqual(errors([]), ['incomplete']);
	for (const [label, lines] of h.corruptions(PASSING()))
		if (!/^swap [0-9]+ Executed/.test(label)) assert.notDeepEqual(errors(lines), [], label);
});

test('summaries and the terminal frame are exact', () => {
	for (const good of [
		'Executed 1 tests, with 0 failure (0 unexpected) in 1',
		'   Executed 1 test, with 0 failures (0 unexpected) in '
	])
		assert.deepEqual(errors(replaced(7, good)), [], good);
	for (const bad of [
		sum.replace('1 test', '2 test'),
		sum.replace('0 failures', '1 failures'),
		sum.replace('0 unexpected', '1 unexpected')
	])
		assert.deepEqual(errors(replaced(7, bad)), ['summary'], bad);
	const noisy = inserted(6, 'x ' + sum);
	assert.deepEqual(errors(noisy), []);
	const passed = (rest) => replaced(5, `Test Case '${NAME}' passed (${rest}`);
	for (const good of ['1 second).', '12 seconds).', '1.5 seconds).'])
		assert.deepEqual(errors(passed(good)), [], good);
	for (const bad of ['1 seconds). x', '1 seconds)', 'x seconds).', '1. seconds).'])
		assert.deepEqual(errors(passed(bad)), ['terminal'], bad);
	const other = `Test Suite x Test Case '${NAME}' passed (1 seconds).`;
	assert.deepEqual(errors(replaced(5, other)), ['test-frame', 'terminal']);
});

test('diagnostics, skips and statuses are refused', () => {
	for (const line of [
		'error: x',
		'fatal error: x',
		'/a:1: error: x',
		'With 1 test skipped',
		'2 tests skipped'
	])
		assert.deepEqual(errors(inserted(4, line)), ['native-diagnostic'], line);
	for (const [a, b] of [
		[1, 0],
		[0, 1],
		['255', 0]
	]) {
		const result = judge(PASSING(), a, b);
		assert.deepEqual(result.errors, ['pipeline']);
		assert.deepEqual([result.script_status, result.capture_status], [Number(a), Number(b)]);
		assert.equal(result.complete, false);
	}
	for (const bad of [256, '01', -1, '', 'x1', '1x', '1000'])
		assert.throws(() => sdk.evaluate('', bad, 0), {
			message: 'Unadmitted SDK observation pipeline status.'
		});
	const twice = PASSING();
	twice[7] = 'Executed 2 tests';
	twice[9] = 'Executed 3 tests';
	assert.deepEqual(errors(twice), ['summary']);
});

const REQUIRED = [
	'operation: OwnedAutomationQueryWorker.permissionObservationOperation',
	'try session.activate()',
	'try session.finish()',
	'OwnedAutomationQueryWorker.bridgePacketMatches(raw, arguments: arguments)',
	'session.markers == ["Q1 HELD", data, "Q1 RETIRED 0"]',
	'session.process.terminationReason == .exit, session.process.terminationStatus == 0',
	'session.stderr.isEmpty, session.decoder.buffered.isEmpty',
	'guard packet["observation"] as? String == "native-returned"',
	'let code = try XCTUnwrap(Int32(exactly: status.int64Value))',
	'SDK_PERMISSION_OBSERVATION caller=native-test-product',
	'let observation = "SDK_PERMISSION_OBSERVATION caller=native-test-product',
	'nonce=19 osstatus=\\(code)\\n"',
	'try FileHandle.standardError.write(contentsOf: Data(observation.utf8))'
];
const DISPATCH =
	'if operation == permissionObservationOperation { return permissionObservationRole(nonce: nonce) }';

/** A minimal synthetic test method holding every required statement. */
const body = (lines) =>
	`class T {\n\tfunc ${METHOD}() {\n${lines.join('\n')}\n\t}\n\tfunc next() {}\n}\n`;
const role = [
	DISPATCH,
	'private static func permissionObservationRole() {',
	'Array("com.apple.shortcuts.events".utf8)',
	'AEDeterminePermissionToAutomateTarget(&target, kAECoreSuite, kAEGetData, false)',
	'}'
].join('\n');

test('the real native sources satisfy the source contract', () => {
	assert.doesNotThrow(() => sdk.validateNativeSources(SOURCE, WORKER));
	assert.doesNotThrow(() => sdk.validateNativeSources(body(REQUIRED), role));
});

test('the source contract refuses every missing statement or forged packet', () => {
	const refused = (source, worker, message) =>
		assert.throws(() => sdk.validateNativeSources(source, worker), { message });
	const good = body(REQUIRED);
	refused('', role, 'SDK observation method unavailable.');
	refused(good + good, role, 'SDK observation method unavailable.');
	refused(`func ${METHOD}() {}`, role, 'SDK observation method boundary unavailable.');
	REQUIRED.forEach((statement, index) => {
		// The two marker statements share a prefix, so remove every occurrence.
		const stripped = body(REQUIRED).replaceAll(statement, 'removed');
		refused(stripped, role, 'SDK observation source contract refused.');
		const after = body(REQUIRED.filter((_, i) => i !== index)) + statement;
		if (!REQUIRED.some((other, i) => i !== index && other.includes(statement)))
			refused(after, role, 'SDK observation source contract refused.');
	});
	const constructed = 'Constructed packets cannot qualify SDK execution.';
	refused(body([...REQUIRED, 'permissionObservationPacket()']), role, constructed);
	refused(body([...REQUIRED, 'throw XCTSkip()']), role, constructed);
	// Text before or after the method is not part of it.
	sdk.validateNativeSources('XCTSkip\n' + good + 'XCTSkip', role);
	refused(good, role.replace(DISPATCH, ''), 'SDK production dispatch unavailable.');
	const operation = 'Real no-prompt SDK operation unavailable.';
	refused(good, role.replace('shortcuts.events', 'other'), operation);
	refused(good, role.replace('kAEGetData, false', 'kAEGetData, true'), operation);
	refused(good, role + 'SBApplication', operation);
	sdk.validateNativeSources(good, 'SBApplication\n' + role);
	const above =
		'Array("com.apple.shortcuts.events".utf8)\n' + role.replace('shortcuts.events', 'x');
	refused(good, above, operation);
});

test('a status with a blank beside it, or a quoted summary, is refused', () => {
	for (const code of [' 0', '0 ']) assert.notDeepEqual(errors(PASSING(code)), [], `"${code}"`);
	const lines = PASSING();
	const at = lines.findIndex((line) => /^\s*Executed /.test(line));
	const quoted = replaced(at, `Test Suite x ${lines[at].trim()}`);
	assert.notDeepEqual(errors(quoted), []);
});
