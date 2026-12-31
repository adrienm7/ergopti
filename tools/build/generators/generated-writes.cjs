// tools/build/generators/generated-writes.cjs

/**
 * ==============================================================================
 * MODULE: Generated File Writes
 * DESCRIPTION:
 * Preloaded into every registered generator by run-generator.cjs: a whole-file
 * write leaves an identical file untouched, and replaces a different one in a
 * single step.
 *
 * FEATURES & RATIONALE:
 * 1. Nearly every output of a run is identical. Writing it again changes its
 *    date, which wakes watchers and voids the caches of the tools reading it.
 * 2. A plain write truncates first. A check that reads the file at that moment
 *    sees half of it; after a rename it sees the old text or the new one.
 * 3. The preload covers the generators as they are, future ones included. The
 *    generator still computes its whole output, so drift stays visible.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const nativeWrite = fs.writeFileSync;
// What Windows answers while an editor or a scanner holds the target open.
const HELD_CODES = new Set(['EACCES', 'EBUSY', 'EPERM']);
const RENAME_ATTEMPTS = 20;
const RENAME_WAIT_MS = 50;

/** Renames, waiting for a reader that briefly holds the target. */
function replace(temporary, target) {
	for (let attempt = 1; ; attempt++) {
		try {
			fs.renameSync(temporary, target);
			return;
		} catch (error) {
			if (!HELD_CODES.has(error.code) || attempt === RENAME_ATTEMPTS) throw error;
			Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, RENAME_WAIT_MS);
		}
	}
}

/** Whether the options ask for anything beyond a whole write in an encoding. */
function isPlain(options) {
	if (options === undefined || options === null || typeof options === 'string') return true;
	return Object.keys(options).every((key) => key === 'encoding');
}

/** The bytes of a whole write, or null for data only Node knows how to write. */
function toBytes(data, options) {
	if (ArrayBuffer.isView(data)) return Buffer.from(data.buffer, data.byteOffset, data.byteLength);
	if (typeof data !== 'string') return null;
	return Buffer.from(data, (typeof options === 'string' ? options : options?.encoding) ?? 'utf8');
}

/**
 * Writes a whole file: nothing when its bytes are already these, otherwise
 * through a sibling temporary file and a rename.
 * @param {string} file Target path.
 * @param {string|Uint8Array} data Whole content.
 * @param {string|{encoding?: string}} [options] As fs.writeFileSync takes them.
 */
function writeGenerated(file, data, options) {
	const bytes = typeof file === 'string' && isPlain(options) ? toBytes(data, options) : null;
	const existing = bytes && fs.statSync(file, { throwIfNoEntry: false });
	if (!bytes || (existing && !existing.isFile())) {
		nativeWrite(file, data, options);
		return;
	}
	if (existing && existing.size === bytes.length && fs.readFileSync(file).equals(bytes)) return;
	replaceWhole(file, bytes, existing);
}

/** Puts the bytes at a path through a sibling temporary file and a rename. */
function replaceWhole(file, bytes, existing) {
	// A link keeps pointing at its target: the target is what is replaced.
	const target = existing ? fs.realpathSync(file) : path.resolve(file);
	const temporary = `${target}.${process.pid}.tmp`;
	try {
		nativeWrite(temporary, bytes);
		if (existing) fs.chmodSync(temporary, existing.mode);
		replace(temporary, target);
	} catch (error) {
		fs.rmSync(temporary, { force: true });
		throw error;
	}
}

fs.writeFileSync = writeGenerated;
