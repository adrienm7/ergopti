// tools/test/tools-codegen/h-l/linux-menu-icons-paths.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Menu Icon Paths And Pixels
 * DESCRIPTION:
 * Output paths are listed with forward slashes on every system, an output folder
 * that is not there holds no stray, and a rendered icon is full-color RGBA.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const zlib = require('node:zlib');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');

const SCRIPT = 'menu/codegen-linux-menu-icons.cjs';
const OUTPUT_DIR = shared('menu', '_generated', 'row_icons');

/** The generator as it runs where paths are written with backslashes. */
function onWindows(options = {}) {
	const disk = {
		existsSync: () => true,
		readdirSync: () => ['fr.json'],
		readFileSync: () => Buffer.from('bytes'),
		rmSync: () => {}
	};
	return load(SCRIPT, {
		...options,
		modules: {
			'node:fs': disk,
			fs: disk,
			'node:path': path.win32,
			path: path.win32,
			'../app/codegen-windows-app-icons.cjs': { appIcons: () => [] }
		}
	});
}

test('outputs() never carries a backslash', () => {
	const outputs = onWindows().exports.outputs();
	assert.equal(outputs.length, 1);
	assert.match(outputs[0], /^[^\\]+\/flags\/fr\.png$/);
});

test('a reported file is named with forward slashes', async () => {
	const run = onWindows({ main: true });
	await new Promise((resolve) => setImmediate(resolve));
	const removed = run.logs.filter((line) => line.startsWith('[OK] Removed '));
	assert.equal(removed.length, 2);
	for (const line of removed) assert.match(line, /^\[OK\] Removed [^\\]+\/fr\.json\.$/);
});

test('a missing output folder holds no stray', () => {
	const { internals } = load(SCRIPT, { expose: ['strays'], roots: [OUTPUT_DIR] });
	assert.deepEqual(internals.strays([]), []);
});

test('an icon is encoded as unfiltered 8 bit RGBA, not as a palette', async () => {
	const svg = path.join(OUTPUT_DIR, 'fixture.svg');
	const { internals } = load(SCRIPT, {
		expose: ['render'],
		files: {
			[svg]:
				'<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32"><rect width="32" height="32" fill="#646464"/></svg>'
		}
	});
	const { png } = await internals.render(svg);
	// IHDR: bit depth at byte 24, color type 6 (RGBA) at byte 25.
	assert.deepEqual([png[24], png[25]], [8, 6]);
	// Every scanline starts with filter 0: the encoder adapts none.
	const chunks = [];
	for (let at = 8; at < png.length; at += png.readUInt32BE(at) + 12)
		if (png.toString('latin1', at + 4, at + 8) === 'IDAT')
			chunks.push(png.subarray(at + 8, at + 8 + png.readUInt32BE(at)));
	const rows = zlib.inflateSync(Buffer.concat(chunks));
	const stride = 1 + 32 * 4;
	assert.equal(rows.length, 32 * stride);
	for (let row = 0; row < 32; row++) assert.equal(rows[row * stride], 0, `row ${row}`);
});
