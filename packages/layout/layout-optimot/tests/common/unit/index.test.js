// packages/layout/layout-optimot/tests/common/unit/index.test.js

/**
 * ==============================================================================
 * MODULE: Optimot Package Tests
 * DESCRIPTION:
 * Holds what the entry says to the registry, which owns the file: its version,
 * its key numbering, and the licence and files the packing includes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { KEYCODE_CONVENTION, LAYOUT_VERSION, keylayoutUrl } from '../../../src/common/index.js';

const ROOT = new URL('../../../', import.meta.url);
const read = (rel) => readFileSync(new URL(rel, ROOT), 'utf8');
const pkg = JSON.parse(read('package.json'));
const included = pkg.publishConfig.include;
const entry = JSON.parse(read('../layouts/catalog/common/index.json')).layouts.find(
	(layout) => layout.id === 'optimot'
);

test('the entry says what the registry says of the file', () => {
	assert.equal(LAYOUT_VERSION, entry.version);
	assert.equal(KEYCODE_CONVENTION, entry.keycode_convention);
	assert.equal(pkg.license, entry.licence);
});

test('the packing puts the registry file where the entry looks for it', () => {
	const name = keylayoutUrl.href.slice(ROOT.href.length);
	assert.ok(included[name].endsWith(`/${entry.file}`));
	assert.ok(pkg.files.includes(name));
	assert.match(read(included[name]), /^<\?xml/);
});

test('the author, the licence and its limit travel with the file', () => {
	assert.match(read(included.LICENSE), /Attribution-NonCommercial-ShareAlike 4\.0/);
	assert.match(read(included.NOTICE), new RegExp(entry.author));
	assert.match(read('README.md'), new RegExp(entry.author));
	assert.match(read('README.md'), /no commercial use/);
});
