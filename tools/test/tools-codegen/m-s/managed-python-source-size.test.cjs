// tools/test/tools-codegen/m-s/managed-python-source-size.test.cjs

/**
 * ==============================================================================
 * MODULE: Managed Python Source Size
 * DESCRIPTION:
 * The upstream metadata is any positive number of bytes long.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');

const { exports: generator } = load('network/codegen-managed-python-release.cjs');
const read = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

test('a source of one byte is accepted, of none refused', () => {
	const data = read(path.join(REPO_ROOT, generator.SOURCE));
	const identifiers = read(shared('core', 'text', 'data', 'identifiers.json'));
	data.source.bytes = 1;
	assert.equal(generator.validate(data, identifiers).length, 2);
	data.source.bytes = 0;
	assert.throws(() => generator.validate(data, identifiers), /upstream metadata identity refused/);
});
