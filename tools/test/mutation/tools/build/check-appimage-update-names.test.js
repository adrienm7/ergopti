// tools/test/mutation/tools/build/check-appimage-update-names.test.js

/**
 * ==============================================================================
 * MODULE: AppImage Section Name Bounds Behavior Tests
 * DESCRIPTION:
 * A section name table that ends the file without a NUL: the one shape in which
 * the search for the end of a name finds nothing at all.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';

const require = createRequire(import.meta.url);
const check = require(path.join(harness.BUILD, 'linux/appimage/check-appimage-update.cjs'));

test('a section name with no NUL up to the end of the file is refused', () => {
	// Header, three section headers, then the name table as the last bytes.
	const image = Buffer.alloc(64 + 3 * 64 + 4, 0);
	image.write('\x7fELF', 0, 'latin1');
	image[4] = 2;
	image[5] = 1;
	image.writeBigUInt64LE(64n, 0x28);
	image.writeUInt16LE(64, 0x3a);
	image.writeUInt16LE(3, 0x3c);
	image.writeUInt16LE(0, 0x3e);
	image.writeBigUInt64LE(256n, 64 + 0x18);
	image.writeBigUInt64LE(4n, 64 + 0x20);
	image.fill(0xff, 256);
	assert.throws(() => check.readEmbeddedUpdateInformation(image), {
		message: 'the ELF section name is not terminated within its table'
	});
});
