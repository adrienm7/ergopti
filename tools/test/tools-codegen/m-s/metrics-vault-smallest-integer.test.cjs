// tools/test/tools-codegen/m-s/metrics-vault-smallest-integer.test.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Vault Smallest Constant
 * DESCRIPTION:
 * One is a positive integer: the constants accept it and refuse zero.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { load } = require('../helpers/memory-sandbox.cjs');
const { abs } = require('#paths');

const SOURCE = abs('metrics', 'catalog', 'common', 'vault.json');

function generate(value) {
	const data = JSON.parse(fs.readFileSync(SOURCE, 'utf8'));
	data.recovery.salt_bytes = value;
	const files = { [SOURCE]: JSON.stringify(data) };
	let published = null;
	load('metrics/codegen-metrics-vault.cjs', {
		files,
		modules: {
			'../../lib/flat-constants.cjs': load('../lib/flat-constants.cjs', { files }).exports,
			'../../lib/host/generated-outputs.cjs': {
				publish: (_label, outputs) => (published = outputs)
			}
		}
	});
	return Object.values(published).join('');
}

test('a constant of one is written, zero is refused', () => {
	assert.match(generate(1), /global KL_VAULT_SALT_BYTES := 1\n/);
	assert.throws(() => generate(0), {
		message: 'vault.json: recovery.salt_bytes must be a plain text or a positive integer.'
	});
});
