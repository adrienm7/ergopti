// tools/test/mutation/tools/fixes/linux-alias-header.test.js

/**
 * ==============================================================================
 * MODULE: Zsync Header Without A Separator
 * DESCRIPTION:
 * A .zsync header line without « : » is copied as it is: it was cut by one
 * character and could be rewritten as the URL field.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from '../lib/load.cjs';

const { load } = loader;

test('a header line without a separator is never taken for a field', () => {
	const { renameZsync } = load('build/linux/linux-release-aliases.cjs').exports;
	const zsync = Buffer.from('Filename: a\nURL: a\nURLx\n\nbody');
	assert.equal(renameZsync(zsync, 'b').toString(), 'Filename: b\nURL: b\nURLx\n\nbody');
});
