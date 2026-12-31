// packages/features/tap-hold/tests/web/unit/key_names_data.test.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Key Names Data Tests
 * DESCRIPTION:
 * The key names are built from the whole generated data, or not at all, and the
 * refusal says which data they need.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { TAP_HOLD_DATA, createKeyNames } from '../../../src/web/index.js';

test('data without its catalogue or its modifiers is refused by name', () => {
	const { catalog, modifier_keys } = TAP_HOLD_DATA;
	for (const partial of [null, undefined, {}, { catalog }, { modifier_keys }])
		assert.throws(() => createKeyNames(/** @type {any} */ (partial)), {
			name: 'TypeError',
			message: 'createKeyNames needs the generated TAP_HOLD_DATA'
		});
	assert.equal(createKeyNames(TAP_HOLD_DATA).keyOfCode('CapsLock'), 'caps_lock');
});
