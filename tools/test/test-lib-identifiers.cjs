// tools/test/test-lib-identifiers.cjs

/**
 * ==============================================================================
 * MODULE: Tooling Identifiers Test
 * DESCRIPTION:
 * Loads planted identifier files, and refuses the ones with a missing group or an empty
 * value before any tool uses them.
 *
 * ROOT CAUSE ENCODED:
 * A name read as undefined ends in a bundle id or an address that a release carries.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');

const SOURCE = shared('core', 'text', 'data', 'identifiers.json');
const MODULE = require.resolve('../lib/product/identifiers.cjs');
const real = fs.readFileSync;
const load = (planted) => {
	delete require.cache[MODULE];
	fs.readFileSync = (file, ...rest) =>
		file === SOURCE ? JSON.stringify(planted) : real(file, ...rest);
	try {
		return require(MODULE);
	} finally {
		fs.readFileSync = real;
		delete require.cache[MODULE];
	}
};
const good = {
	_comment: 'text',
	app: { name: 'N' },
	bundle_ids: { a: 'b' },
	service_labels: {},
	hosts: { h: 'x' },
	other: { count: 5 },
	nothing: null
};
const loaded = load(good);
assert.deepEqual(loaded, good);
for (const value of [loaded, loaded.app, loaded.hosts, loaded.other])
	assert.ok(Object.isFrozen(value));
for (const group of ['app', 'bundle_ids', 'service_labels', 'hosts']) {
	for (const table of [undefined, null, 'text', 0])
		assert.throws(() => load({ ...good, [group]: table }), new RegExp(`no "${group}" group`));
	for (const value of ['', 5, null, {}])
		assert.throws(
			() => load({ ...good, [group]: { k: value } }),
			new RegExp(`${group}\\.k is not`)
		);
}
assert.deepEqual(require(MODULE), JSON.parse(real(SOURCE, 'utf8')), 'the declaration as it stands');
console.log('[OK] tooling identifiers: complete and frozen, or refused at load.');
