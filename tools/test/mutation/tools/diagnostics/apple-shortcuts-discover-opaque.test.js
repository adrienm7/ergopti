// tools/test/mutation/tools/diagnostics/apple-shortcuts-discover-opaque.test.js

/**
 * ==============================================================================
 * MODULE: Shortcuts Discovery Probe Opaque Value Tests
 * DESCRIPTION:
 * A bridge value that JavaScript cannot convert to a number is named by the
 * fixed marker of the guard that rejects it, not reported as a thrown call.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { load, shortcut } from './lib/apple-shortcuts-bridge.js';

/** Runs the preflight against a bridge with some constants or answers replaced. */
function preflight(overrides) {
	const bridge = {
		kAECoreSuite: 1,
		kAEGetData: 2,
		typeApplicationBundleID: 3,
		AEDeterminePermissionToAutomateTarget: () => 0,
		NSAppleEventDescriptor: {
			descriptorWithBundleIdentifier: () => ({ descriptorType: 3, aeDesc: {} })
		},
		...overrides
	};
	const loaded = load({ bridge, census: () => [shortcut('a')] });
	const code = loaded.context.permissionPreflight();
	return { code, markers: loaded.seen.markers.map((marker) => marker.replace(/\n$/, '')) };
}

test('an inconvertible constant is a missing constant', () => {
	for (const key of ['kAECoreSuite', 'kAEGetData', 'typeApplicationBundleID']) {
		const { code, markers } = preflight({ [key]: Object.create(null) });
		assert.strictEqual(code, undefined, key);
		assert.deepEqual(markers, ['ASCP:P:BEGIN', 'ASCP:B:CONSTANTS', 'ASCP:P:UNAVAILABLE'], key);
	}
});

test('an inconvertible permission answer is an invalid answer', () => {
	const { code, markers } = preflight({
		AEDeterminePermissionToAutomateTarget: () => Object.create(null)
	});
	assert.strictEqual(code, undefined);
	assert.deepEqual(markers, ['ASCP:P:BEGIN', 'ASCP:P:CALL_ATTEMPT', 'ASCP:P:INVALID']);
});
