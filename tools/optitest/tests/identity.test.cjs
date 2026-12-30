// tests/identity.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Name Of The Tool
 * DESCRIPTION:
 * What the tool puts outside its own folder carries the name of its package.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const Identity = require('../src/identity.cjs');
const { name } = require('../package.json');

test('variables and temporary folders carry the name of the package', () => {
	assert.equal(Identity.NAME, name);
	assert.equal(Identity.variable('A_B'), `${name.toUpperCase()}_A_B`);
	assert.equal(Identity.temporaryPrefix('watch'), `${name}-watch-`);
});
