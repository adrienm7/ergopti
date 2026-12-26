// tools/test/test-lib-driver-roots.cjs

/**
 * ==============================================================================
 * MODULE: Driver Root Discovery Test
 * DESCRIPTION:
 * Finds the drivers of a planted tree by their marker folder, and tells the paths
 * inside one from every neighbour.
 *
 * ROOT CAUSE ENCODED:
 * The gates that walk « every driver » start here: a driver not found makes
 * each of them pass on one system fewer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { driverNames, isDriverMarkerPath } = require('../lib/drivers/driver-roots.cjs');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-drivers-'));
try {
	for (const folder of ['zeta', 'alpha', 'mid', '_shared'])
		fs.mkdirSync(path.join(root, folder, '_generated'), { recursive: true });
	fs.mkdirSync(path.join(root, 'notes', 'generated'), { recursive: true });
	fs.writeFileSync(path.join(root, 'file'), '');
	const list = fs.readdirSync;
	// The order of a folder's listing is the file system's own.
	fs.readdirSync = (...args) => list(...args).reverse();
	try {
		assert.deepEqual(driverNames(root), ['alpha', 'mid', 'zeta']);
		const real = { exists: fs.existsSync };
		fs.existsSync = () => true;
		try {
			assert.ok(!driverNames(root).includes('file'), 'only a folder is a driver');
		} finally {
			fs.existsSync = real.exists;
		}
	} finally {
		fs.readdirSync = list;
	}
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

for (const [parts, inside] of [
	[['windows', '_generated', 'x.ahk'], true],
	[['windows', '_generated', 'sub', 'x.ahk'], true],
	[['windows', '_generated'], false],
	[['windows', 'core', '_generated', 'x.ahk'], false],
	[['windows', 'core', 'x.ahk'], false],
	[['_shared', '_generated', 'x.json'], false],
	[['shared_', '_generated', 'x.json'], true]
])
	assert.equal(isDriverMarkerPath(parts), inside, parts.join('/'));
console.log('[OK] driver roots: a driver is a folder with its marker, the shared tree is none.');
