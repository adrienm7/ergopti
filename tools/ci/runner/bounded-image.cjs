// tools/ci/runner/bounded-image.cjs
'use strict';

/** Reads one small file a CI step wrote, through a single handle, refusing a link or a change meanwhile. */
const assert = require('node:assert/strict');
const fs = require('node:fs');

/** Whether two bigint stats describe the same unchanged file. */
const same = (one, other) =>
	['dev', 'ino', 'size', 'mtimeNs', 'ctimeNs'].every((key) => one[key] === other[key]);

/**
 * Reads a regular file whole.
 * @param {string} file
 * @param {number} limit Most bytes it may hold.
 * @param {string} what Its name in a refusal.
 * @returns {Buffer} Its exact bytes.
 */
function readBounded(file, limit, what) {
	const before = fs.lstatSync(file, { bigint: true });
	assert.ok(before.isFile() && !before.isSymbolicLink(), what + ' is not a regular file');
	assert.ok(before.size > 0n && before.size <= BigInt(limit), what + ' size is invalid');
	const fd = fs.openSync(
		file,
		fs.constants.O_RDONLY | fs.constants.O_NONBLOCK | (fs.constants.O_NOFOLLOW || 0)
	);
	try {
		const acquired = fs.fstatSync(fd, { bigint: true });
		assert.ok(acquired.isFile() && same(before, acquired), what + ' changed before acquisition');
		const bytes = Buffer.alloc(Number(acquired.size) + 1);
		assert.equal(
			fs.readSync(fd, bytes, 0, bytes.length, 0),
			Number(acquired.size),
			what + ' read is incomplete or grew'
		);
		const after = fs.lstatSync(file, { bigint: true });
		assert.ok(
			after.isFile() &&
				!after.isSymbolicLink() &&
				same(acquired, fs.fstatSync(fd, { bigint: true })) &&
				same(acquired, after),
			what + ' changed during reading'
		);
		return bytes.subarray(0, Number(acquired.size));
	} finally {
		fs.closeSync(fd);
	}
}

module.exports = { readBounded };
