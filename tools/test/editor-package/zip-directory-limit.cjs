// tools/test/editor-package/zip-directory-limit.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor ZIP Directory Limit Tests
 * DESCRIPTION:
 * The central directory starts where the last entry ends and has a size of its
 * own: both must fit the plain format's 32 bits, one below the ZIP64 marker.
 * Declared lengths stand for data no test can allocate.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { Zip } = loadEditorPackage();
const LAST = 0xfffffffe;
const tooLarge = { message: 'zip: archive too large' };
const allocating = new Error('allocating the archive');
const Bytes = Uint8Array;
// The archive itself is never allocated: asking for it proves the limits passed.
globalThis.Uint8Array = new Proxy(Bytes, {
	construct(target, args, newTarget) {
		if (args[0] > 0x40000000) throw allocating;
		return Reflect.construct(target, args, newTarget);
	}
});

/** Bytes that claim a length and hold nothing. */
function claimed(length) {
	const bytes = new Bytes(0);
	Object.defineProperty(bytes, 'length', { value: length });
	Object.defineProperty(bytes, Symbol.iterator, { value: () => [][Symbol.iterator]() });
	Object.setPrototypeOf(bytes, globalThis.Uint8Array.prototype);
	return bytes;
}

// The directory's offset: one entry, its 30-byte header and 1-byte name.
assert.throws(
	() => Zip.pack([{ path: 'a', bytes: claimed(LAST - 31) }]),
	(e) => e === allocating
);
assert.throws(() => Zip.pack([{ path: 'a', bytes: claimed(LAST - 30) }]), tooLarge);

// The directory's size: an empty entry whose name alone nears the limit.
const Encoder = globalThis.TextEncoder;
const named = (length) => {
	globalThis.TextEncoder = class {
		encode() {
			return claimed(length);
		}
	};
	try {
		return Zip.pack([{ path: 'a', bytes: new Bytes(0) }]);
	} finally {
		globalThis.TextEncoder = Encoder;
	}
};
assert.throws(
	() => named(LAST - 46),
	(e) => e === allocating
);
assert.throws(() => named(LAST - 45), tooLarge);

console.log('editor-package zip-directory-limit: OK');
