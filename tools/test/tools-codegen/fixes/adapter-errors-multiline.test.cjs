// tools/test/tools-codegen/fixes/adapter-errors-multiline.test.cjs

/**
 * ==============================================================================
 * MODULE: Adapter Error Multi-line Description Regression
 * DESCRIPTION:
 * A description is written after `--`: a line break in it left the rest of the
 * sentence as uncommented Lua.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const gen = require('../../../codegen/app/codegen-adapter-errors.cjs');

test('a description with a line break is refused (adapter-errors-multiline)', () => {
	for (const description of ['One.\nTwo.', 'One.\rTwo.', 'One.\r\nTwo.'])
		assert.throws(
			() =>
				gen.entries({
					reason: ['busy'],
					adapter_errors: { busy: { kind: 'reason', description } }
				}),
			/adapter_errors\.busy: the description must be one line/
		);
});
