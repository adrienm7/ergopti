// tools/test/tools-codegen/m-s/native-http-failure-stages-row-field.test.cjs

/**
 * ==============================================================================
 * MODULE: Failure Stage Extra Row Field
 * DESCRIPTION:
 * A field whose name merely ends like a known one is an unknown field of its row,
 * not a second copy of the known one.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const { render } = load('network/codegen-native-http-failure-stages.cjs').exports;

test('an extra error_code field is refused as a row outside the closed shape', () => {
	const source = {
		schema_version: 1,
		stages: [{ symbol: 'dns', code: 'native_dns', reasons: ['refused'], error_code: 'x' }]
	};
	assert.throws(() => render(Buffer.from(JSON.stringify(source))), {
		message: 'Invalid closed failure-stage row.'
	});
});
