// tools/test/tools-codegen/t-z/tray-paused-icons-bytes.test.cjs

/**
 * ==============================================================================
 * MODULE: Paused Tray Icons Codegen, Bytes and Names
 * DESCRIPTION:
 * The badge drawing states at most three decimals, the written PNG uses no row
 * filter, and a stale file is named with forward slashes on every OS.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const sharp = require('sharp');
const { load } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = 'menu/codegen-tray-paused-icons.cjs';

/** Loads the generator's functions, spying on what it asks the image library. */
function generator(modules = {}) {
	return load(SCRIPT, { expose: ['badgeSvg', 'renderAt', 'OUTPUTS'], modules }).internals;
}

test('the badge drawing states no more than three decimals', () => {
	const svg = generator().badgeSvg(33, { fill: '#102030', ring: '#d0e0f0' });
	const decimals = [...svg.matchAll(/\d+\.(\d+)/g)].map((match) => match[1].length);
	assert.equal(Math.max(...decimals), 3);
});

test('the written PNG leaves its rows unfiltered', async () => {
	const api = generator({ sharp });
	const { png } = await api.renderAt(api.OUTPUTS[0].source, 32, {
		fill: '#102030',
		ring: '#d0e0f0'
	});
	const data = [];
	for (let at = 8; at < png.length; at += png.readUInt32BE(at) + 12)
		if (png.toString('latin1', at + 4, at + 8) === 'IDAT')
			data.push(png.subarray(at + 8, at + 8 + png.readUInt32BE(at)));
	const rows = zlib.inflateSync(Buffer.concat(data));
	const stride = 1 + 32 * 4;
	const filters = new Set();
	for (let at = 0; at < rows.length; at += stride) filters.add(rows[at]);
	assert.deepEqual([...filters], [0]);
});

test('a written output is named with forward slashes where paths use backslashes', async () => {
	const windows = {
		...path,
		relative: (from, to) => path.relative(from, to).split(path.sep).join('\\')
	};
	// No output exists, so each is generated; the writes are dropped.
	const files = { ...fs, existsSync: () => false, writeFileSync: () => {} };
	const run = load(SCRIPT, { main: true, modules: { path: windows, fs: files } });
	// main() is asynchronous: wait for its closing report.
	while (!run.logs.includes('[OK] Paused tray icons are current.') && run.errors.length === 0)
		await new Promise((resolve) => setTimeout(resolve, 20));
	assert.equal(run.logs.length, 4, run.errors.join('\n'));
	for (const line of run.logs.slice(0, 3))
		assert.match(line, /^\[OK\] Generated [^\\]+\/[^\\]+\.$/);
});
