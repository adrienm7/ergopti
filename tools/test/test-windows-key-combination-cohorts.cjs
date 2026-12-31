// tools/test/test-windows-key-combination-cohorts.cjs

/**
 * ==============================================================================
 * MODULE: Reviewed Key Combination Probe
 * DESCRIPTION:
 * The supplemental Windows probe, the reader of its receipts and its frozen inputs
 * are the reviewed ones: a change of any asks for a new qualification on Windows.
 * What they do is held by test-windows-key-combination-{receivers,publisher,command}.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const digest = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const pins = JSON.parse(
	fs.readFileSync(path.join(__dirname, 'portable-control-inputs.json'), 'utf8')
);
assert.deepEqual(Object.keys(pins), ['helper', 'validator', 'inputs']);
for (const [name, pin] of Object.entries(pins))
	assert.equal(digest(fs.readFileSync(path.join(__dirname, pin.path))), pin.sha256, name);
console.log('PASS key combination probe: its three files are the reviewed ones');
