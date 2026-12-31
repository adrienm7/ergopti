// tools/test/test-tray-paused-icon-shape.cjs

/**
 * ==============================================================================
 * MODULE: Paused Tray Icon Shape Guard
 * DESCRIPTION:
 * The paused logo of every tray (the Windows .ico, the Linux tray's and macOS
 * menu bar's two PNG variants) differs from the running logo by its outline,
 * not only by its colours, and each badged file is the current output of
 * {tools}/codegen/menu/codegen-tray-paused-icons.cjs.
 *
 * ROOT CAUSE ENCODED:
 * The paused logo was the running logo turned grey: its alpha mask was the
 * same pixel for pixel, so running and paused read alike without colour
 * vision, in a monochrome tray or at a glance. The guard compares the opaque
 * silhouettes of each pair and fails while they match.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const repoPaths = require('../lib/repo-paths.cjs');
const { SHARED_REL } = require('../lib/paths.cjs');
const { unpackIco } = require('../codegen/app/codegen-windows-app-icons.cjs');

const ROOT = repoPaths.REPO_ROOT;
const TRAY_DATA = path.join(ROOT, SHARED_REL, 'tray', 'data');
const TRAY_GENERATED = path.join(TRAY_DATA, '..', '_generated');
const LOGO_DIR = repoPaths.abs('site_img', 'logo');

/** Alpha above which a pixel belongs to the silhouette. */
const OPAQUE = 128;
/** Share of the icon the outlines must differ by: the badge covers about 20 %. */
const MIN_SHAPE_CHANGE = 0.02;

/**
 * The silhouette of one image at a given side.
 * @param {Buffer} png Image bytes.
 * @param {number} side Side to compare at.
 * @returns {Promise<Uint8Array>} One 0/1 per pixel.
 */
async function silhouette(png, side) {
	const sharp = require('sharp');
	const raw = await sharp(png).resize(side, side, { fit: 'fill' }).ensureAlpha().raw().toBuffer();
	const mask = new Uint8Array(side * side);
	for (let i = 0; i < mask.length; i++) mask[i] = raw[i * 4 + 3] > OPAQUE ? 1 : 0;
	return mask;
}

/**
 * Share of pixels whose silhouette differs between two images.
 * @param {Buffer} running Running logo.
 * @param {Buffer} paused Paused logo.
 * @param {number} side Comparison side.
 * @returns {Promise<number>}
 */
async function shapeChange(running, paused, side) {
	const a = await silhouette(running, side);
	const b = await silhouette(paused, side);
	let differing = 0;
	for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) differing++;
	return differing / a.length;
}

async function main() {
	const pairs = [
		[
			'ergopti_tray.png vs ergopti_tray_paused.png',
			path.join(TRAY_DATA, 'ergopti_tray.png'),
			path.join(TRAY_GENERATED, 'ergopti_tray_paused.png')
		],
		[
			'ergopti_tray_white.png vs ergopti_tray_black.png',
			path.join(TRAY_DATA, 'ergopti_tray_white.png'),
			path.join(TRAY_GENERATED, 'ergopti_tray_black.png')
		]
	];
	for (const [name, running, paused] of pairs) {
		const change = await shapeChange(fs.readFileSync(running), fs.readFileSync(paused), 64);
		assert.ok(
			change >= MIN_SHAPE_CHANGE,
			`${name}: the paused outline differs by ${(change * 100).toFixed(1)} %, under ${MIN_SHAPE_CHANGE * 100} %`
		);
	}

	// The Windows tray loads the size Windows asks for: every one must carry the badge.
	const running = unpackIco(fs.readFileSync(path.join(LOGO_DIR, 'logo_simple.ico')));
	const paused = unpackIco(fs.readFileSync(path.join(LOGO_DIR, 'logo_simple_disabled.ico')));
	const largestRunning = running.reduce((best, image) => (image.size > best.size ? image : best));
	assert.ok(
		paused.length >= 2,
		'logo_simple_disabled.ico carries the tray sizes, not one large image'
	);
	for (const image of paused) {
		const change = await shapeChange(largestRunning.png, image.png, image.size);
		assert.ok(
			change >= MIN_SHAPE_CHANGE,
			`logo_simple_disabled.ico ${image.size} px: the paused outline differs by ${(change * 100).toFixed(1)} %`
		);
	}

	const check = spawnSync(
		process.execPath,
		[require.resolve('../codegen/menu/codegen-tray-paused-icons.cjs'), '--check'],
		{ encoding: 'utf8' }
	);
	assert.equal(check.status, 0, `the paused icons are stale:\n${check.stdout}${check.stderr}`);
	console.log('[OK] Every paused tray icon differs from the running one by its outline.');
}

main().catch((err) => {
	console.error(`[FAIL] ${err.message}`);
	process.exit(1);
});
