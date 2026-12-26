// tools/test/tools-codegen/a-g/config-schema-metrics-splice.test.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Schema Splice Bounds
 * DESCRIPTION:
 * The metrics definition is replaced where it stands: exactly one block must
 * exist and it must be closed, wherever in the text it begins.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

const { splice } = load('metrics/codegen-config-schema-metrics.cjs').exports;

const OPEN = '\t\t"metrics": {\n\t\t\t"type": "object",';
const BLOCK = `${OPEN}\n\t\t},\n`;
const ONE_BLOCK = 'config.schema.json must contain exactly one metrics definition block';

test('a block at the very start of the text is replaced', () => {
	assert.equal(splice(`${BLOCK}tail`, 'new;'), 'new;tail');
});

test('a second block, even right after the first opening, is refused', () => {
	assert.throws(() => splice(`${BLOCK}${BLOCK}`, 'new;'), { message: ONE_BLOCK });
	assert.throws(() => splice('no block', 'new;'), { message: ONE_BLOCK });
});

test('a block that is never closed is refused', () => {
	assert.throws(() => splice(`head${OPEN}`, 'new;'), {
		message: 'the metrics definition block has no closing brace'
	});
});
