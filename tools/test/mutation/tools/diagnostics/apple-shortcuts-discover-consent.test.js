// tools/test/mutation/tools/diagnostics/apple-shortcuts-discover-consent.test.js

/**
 * ==============================================================================
 * MODULE: Shortcuts Discovery Probe Consent Tests
 * DESCRIPTION:
 * The catalogue is read only with an established consent: what the SDK constant
 * projection, the permission preflight and the argument channel refuse.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { ADMITTED, load, shortcut } from './lib/apple-shortcuts-bridge.js';

const BUNDLE = 'com.apple.shortcuts.events';
const MAX_UINT32 = 4294967295;
const packet = (eventClass = 11, eventID = 12, targetType = 13) =>
	JSON.stringify({
		event_class: eventClass,
		event_id: eventID,
		target_type: targetType,
		version: 1
	});
const lines = (seen) => seen.markers.map((marker) => marker.replace(/\n$/, ''));

/** A bridge able to answer the permission question; `options` breaks one part. */
function permission(options = {}) {
	const calls = [];
	const pointer = { inner: true };
	const owner = { descriptorType: options.targetType ?? 3, aeDesc: pointer };
	if ('pointer' in options) owner.aeDesc = options.pointer;
	const bridge = {
		kAECoreSuite: 'eventClass' in options ? options.eventClass : 1,
		kAEGetData: 'eventID' in options ? options.eventID : 2,
		typeApplicationBundleID: 'targetType' in options ? options.targetType : 3,
		AEDeterminePermissionToAutomateTarget: (...args) => {
			calls.push(args);
			if (options.replace) owner.descriptorType += 1;
			return 'code' in options ? options.code : 0;
		},
		NSAppleEventDescriptor: {
			descriptorWithBundleIdentifier: (id) => {
				calls.push(id);
				return 'descriptor' in options ? options.descriptor : owner;
			}
		},
		...options.bridge
	};
	const loaded = load({ bridge, census: () => [shortcut('a')] });
	return { ...loaded, calls, pointer, owner };
}

/** Runs the preflight alone and returns its code, markers and native calls. */
function preflight(options, ...projected) {
	const loaded = permission(options);
	const code = loaded.context.permissionPreflight(...projected);
	return { ...loaded, code, markers: lines(loaded.seen) };
}
const unavailable = (cause) => ['ASCP:P:BEGIN', `ASCP:B:${cause}`, 'ASCP:P:UNAVAILABLE'];

test('the SDK projection returns the three constants of a canonical packet', () => {
	const { context } = load();
	for (const raw of [packet(), packet(0, 0, 0), packet(MAX_UINT32, MAX_UINT32, MAX_UINT32)])
		assert.equal(JSON.stringify(context.sdkProjection(raw)), raw);
});

test('the SDK projection answers null, never undefined, to anything else', () => {
	const { context } = load();
	const hostile = [undefined, null, 7, {}, '', '{', 'null', '[]', '{}', 'x'.repeat(2000)];
	for (const bad of [-1, 1.5, MAX_UINT32 + 1, '1', null, true])
		hostile.push(packet(bad), packet(1, bad), packet(1, 2, bad));
	hostile.push(` ${packet()}`, packet().replace('"version":1', '"version":2'));
	hostile.push(packet().replace('}', ',"extra":1}'));
	for (const raw of hostile) assert.strictEqual(context.sdkProjection(raw), null, String(raw));
});

test('the preflight asks about the retained descriptor with SDK constants and no prompt', () => {
	const result = preflight();
	assert.strictEqual(result.code, 0);
	assert.deepEqual(result.markers, ['ASCP:P:BEGIN', 'ASCP:P:CALL_ATTEMPT', 'ASCP:P:RETURN:0']);
	assert.deepEqual(result.seen.imports, ['Foundation', 'CoreServices']);
	assert.equal(result.calls[0], BUNDLE);
	assert.equal(result.calls[1][0], result.pointer);
	assert.deepEqual(result.calls[1].slice(1), [1, 2, false]);
});

test('projected constants replace those of the bridge', () => {
	const projected = { event_class: 21, event_id: 22, target_type: 23 };
	const descriptor = { descriptorType: 23, aeDesc: {} };
	const result = preflight({ eventClass: 'bad', eventID: 'bad', descriptor }, projected);
	assert.strictEqual(result.code, 0);
	assert.deepEqual(result.calls[1].slice(1), [21, 22, false]);
});

test('a refused projection is a missing constant, not the bridge default', () => {
	const result = preflight({}, null);
	assert.strictEqual(result.code, undefined);
	assert.deepEqual(result.markers, unavailable('CONSTANTS'));
	assert.deepEqual(result.calls, []);
});

test('each constant must be an unsigned 32-bit integer', () => {
	for (const key of ['eventClass', 'eventID', 'targetType']) {
		for (const value of [-1, 1.5, MAX_UINT32 + 1, Number.NaN, Infinity, '1', undefined]) {
			const result = preflight({ [key]: value });
			assert.deepEqual(result.markers, unavailable('CONSTANTS'), `${key} ${value}`);
			assert.deepEqual(result.calls, []);
		}
		for (const value of [0, MAX_UINT32])
			assert.strictEqual(preflight({ [key]: value }).code, 0, `${key} ${value}`);
	}
});

test('a bridge lacking a part is named and never called', () => {
	for (const [cause, options] of [
		['API', { bridge: { AEDeterminePermissionToAutomateTarget: undefined } }],
		['METADATA', { bridge: { NSAppleEventDescriptor: undefined } }],
		['METADATA', { bridge: { NSAppleEventDescriptor: {} } }],
		['DESCRIPTOR', { descriptor: null }],
		['DESCRIPTOR', { descriptor: { descriptorType: 4, aeDesc: {} } }],
		['POINTER', { pointer: null }]
	]) {
		const result = preflight(options);
		assert.strictEqual(result.code, undefined, cause);
		assert.deepEqual(result.markers, unavailable(cause), cause);
		assert.equal(result.calls.filter(Array.isArray).length, 0, cause);
	}
});

test('a result that is not a signed 32-bit integer, or a changed owner, is invalid', () => {
	const invalid = [true, '0', undefined, 0.5, Number.NaN, Infinity, -2147483649, 2147483648];
	for (const options of [...invalid.map((code) => ({ code })), { replace: true }]) {
		const result = preflight(options);
		assert.strictEqual(result.code, undefined);
		assert.deepEqual(result.markers, ['ASCP:P:BEGIN', 'ASCP:P:CALL_ATTEMPT', 'ASCP:P:INVALID']);
	}
	for (const code of [-2147483648, -1744, 2147483647]) {
		const result = preflight({ code });
		assert.strictEqual(result.code, code);
		assert.equal(result.markers.at(-1), `ASCP:P:RETURN:${code}`);
	}
});

test('a throwing bridge answers null and discloses only a fixed marker', () => {
	const result = preflight({
		bridge: {
			AEDeterminePermissionToAutomateTarget: () => {
				throw new Error('PRIVATE');
			}
		}
	});
	assert.strictEqual(result.code, null);
	assert.deepEqual(result.markers, ['ASCP:P:BEGIN', 'ASCP:P:CALL_ATTEMPT', 'ASCP:P:REFUSED']);
});

test('only an array of one of the three exact shapes establishes consent', () => {
	const good = ['--permission-preflight', '--sdk-constants', packet(1, 2, 3)];
	for (const args of [ADMITTED, ['--permission-preflight'], good])
		assert.strictEqual(permission().context.consentEstablished(args), true, args.join(' '));
	const { context } = permission();
	for (const args of [
		undefined,
		null,
		'ab',
		{ length: 2, 0: ADMITTED[0], 1: ADMITTED[1] },
		[],
		['--native-permission-status'],
		['--native-permission-status', 0],
		['--native-permission-status', '1'],
		['--other', '0'],
		[...ADMITTED, 'extra'],
		['--other'],
		['--other', '--sdk-constants', good[2]],
		['--permission-preflight', '--other', good[2]],
		['--permission-preflight', '--sdk-constants'],
		['--permission-preflight', '--sdk-constants', '{'],
		[...good, 'extra']
	])
		assert.strictEqual(context.consentEstablished(args), false, JSON.stringify(args));
});

test('a preflight that did not answer 0 establishes nothing', () => {
	for (const args of [
		['--permission-preflight'],
		['--permission-preflight', '--sdk-constants', packet(1, 2, 3)]
	])
		assert.strictEqual(permission({ code: -1744 }).context.consentEstablished(args), false);
});

test('without consent no application is opened and the refusal is exact', () => {
	const { context, seen } = permission({ code: -600 });
	const answer = JSON.parse(context.run(['--permission-preflight']));
	assert.deepEqual(answer, {
		version: 1,
		status: 'refused',
		stage: 1,
		reason: 'consent_not_established'
	});
	assert.deepEqual(seen.applications, []);
	assert.equal(seen.censuses, 0);
});
