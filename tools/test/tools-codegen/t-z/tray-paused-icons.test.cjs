// tools/test/tools-codegen/t-z/tray-paused-icons.test.cjs

/**
 * ==============================================================================
 * MODULE: Paused Tray Icon Generator Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-tray-paused-icons.cjs on flat fixture artwork, then
 * samples the written pixels: where the badge and its two bars are, which
 * colour each takes from the logo's tokens, what stays untouched, and when an
 * output is rewritten or reported stale.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const sharp = require('sharp');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { sandbox } = require('../helpers/script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/menu/codegen-tray-paused-icons.cjs`;
const LOGO = repoPaths.rel('site_img', 'logo');
const SVG = `${LOGO}/logo_simple.svg`;
const GREY = `${LOGO}/logo_simple_disabled.png`;
const DARK = `${LOGO}/logo_black.png`;
const TRAY = `${repoPaths.rel('ergoptia.shared')}/tray/_generated`;
const PAUSED = `${TRAY}/ergopti_tray_paused.png`;
const BLACK = `${TRAY}/ergopti_tray_black.png`;
const ICO = `${LOGO}/logo_simple_disabled.ico`;
const OUTPUTS = [PAUSED, BLACK, ICO];

const FILL = [0x10, 0x20, 0x30, 255];
const RING = [0xd0, 0xe0, 0xf0, 255];
const RED = [200, 0, 0, 255];
const BLUE = [0, 0, 200, 255];
const CLEAR = [0, 0, 0, 0];
const logoSvg = (fill, ring) =>
	`<svg><style>:root { --background: ${fill}; --border:${ring}; }</style></svg>`;

// ==========================================
// ==========================================
// ======= 1/ Helpers =======================
// ==========================================
// ==========================================

/** A flat 64 px artwork whose top-left quarter is transparent. */
function artwork([r, g, b]) {
	const side = 64;
	const data = Buffer.alloc(side * side * 4);
	for (let y = 0; y < side; y++)
		for (let x = 0; x < side; x++)
			if (x >= side / 2 || y >= side / 2) data.set([r, g, b, 255], (y * side + x) * 4);
	return sharp(data, { raw: { width: side, height: side, channels: 4 } })
		.png()
		.toBuffer();
}

/** A tree holding the generator and fixture artwork. */
async function tree() {
	return sandbox({
		copy: [
			SCRIPT,
			`${repoPath('{tools.codegen}')}/app/codegen-windows-app-icons.cjs`,
			`${repoPath('{tools.lib}')}/paths.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			'manifest/paths.json'
		],
		files: {
			[SVG]: logoSvg('#102030', '#d0e0f0'),
			[GREY]: await artwork(RED),
			[DARK]: await artwork(BLUE),
			[`${TRAY}/.keep`]: ''
		}
	});
}

/** Decodes a PNG into a sampler taking fractions of its side. */
async function picture(png) {
	const { data, info } = await sharp(png).ensureAlpha().raw().toBuffer({ resolveWithObject: true });
	const at = (fx, fy) => {
		const i = (Math.floor(fy * info.height) * info.width + Math.floor(fx * info.width)) * 4;
		return [...data.subarray(i, i + 4)];
	};
	return { width: info.width, height: info.height, at };
}

/** The entries of an .ico: declared side and PNG bytes. */
function icoEntries(bytes) {
	assert.equal(bytes.readUInt16LE(2), 1, 'an icon file');
	return Array.from({ length: bytes.readUInt16LE(4) }, (_, i) => {
		const at = 6 + 16 * i;
		const length = bytes.readUInt32LE(at + 8);
		const offset = bytes.readUInt32LE(at + 12);
		return { side: bytes[at] || 256, png: bytes.subarray(offset, offset + length) };
	});
}

const near = (actual, expected, label) =>
	assert.ok(
		actual.every((v, i) => Math.abs(v - expected[i]) <= 2),
		`${label}: ${actual} is not ${expected}`
	);

// ==========================================
// ==========================================
// ======= 2/ Badge =========================
// ==========================================
// ==========================================

test('the badge is a ringed disc with two rounded bars at the bottom right', async () => {
	const box = await tree();
	try {
		const result = box.run(SCRIPT);
		assert.equal(result.status, 0, result.stderr);
		for (const [file, art] of [
			[PAUSED, RED],
			[BLACK, BLUE]
		]) {
			const img = await picture(box.bytes(file));
			assert.deepEqual([img.width, img.height], [512, 512]);
			const samples = [
				// Across the middle: ring, fill, bar, gap, bar, fill, ring.
				[0.47, 0.72, RING],
				[0.52, 0.72, FILL],
				[0.61, 0.72, FILL],
				[0.63, 0.72, RING],
				[0.682, 0.72, RING],
				[0.695, 0.72, FILL],
				[0.72, 0.72, FILL],
				[0.745, 0.72, FILL],
				[0.758, 0.72, RING],
				[0.81, 0.72, RING],
				[0.83, 0.72, FILL],
				[0.97, 0.72, RING],
				// Bar height.
				[0.655, 0.595, FILL],
				[0.655, 0.62, RING],
				[0.655, 0.82, RING],
				[0.655, 0.845, FILL],
				// Rounded bar corner.
				[320.5 / 512, 313.5 / 512, FILL],
				// Outside the disc the artwork and its transparency stay.
				[0.43, 0.72, art],
				[0.72, 0.43, art],
				[0.72, 0.47, RING],
				[0.25, 0.75, art],
				[0.25, 0.25, CLEAR]
			];
			for (const [x, y, colour] of samples) near(img.at(x, y), colour, `${file} at ${x},${y}`);
		}
	} finally {
		box.remove();
	}
});

test('the Windows icon holds the paused logo badged at every tray size', async () => {
	const box = await tree();
	try {
		assert.equal(box.run(SCRIPT).status, 0);
		const entries = icoEntries(box.bytes(ICO));
		assert.deepEqual(
			entries.map((e) => e.side),
			[16, 20, 24, 32, 40, 48, 256]
		);
		for (const { side, png } of entries) {
			const img = await picture(png);
			assert.deepEqual([img.width, img.height], [side, side]);
			// The badge scales with the icon: fill between the bars, red outside.
			near(img.at(0.25, 0.75), RED, `${side}: artwork`);
			assert.notDeepEqual(img.at(0.72, 0.72), RED, `${side}: badge centre`);
		}
		const large = await picture(entries.at(-1).png);
		near(large.at(0.655, 0.72), RING, 'bar');
		near(large.at(0.72, 0.72), FILL, 'gap');
	} finally {
		box.remove();
	}
});

// ==========================================
// ==========================================
// ======= 3/ Staleness =====================
// ==========================================
// ==========================================

test('--check names every stale output, writes nothing and fails', async () => {
	const box = await tree();
	try {
		const result = box.run(SCRIPT, ['--check']);
		assert.equal(result.status, 1);
		for (const file of OUTPUTS) {
			assert.ok(result.stderr.includes(`[ERROR] ${file} is stale; run npm run gen`), result.stderr);
			assert.ok(!box.exists(file));
		}
		assert.ok(!result.stdout.includes('are current'));
	} finally {
		box.remove();
	}
});

test('a current output is left alone and passes --check', async () => {
	const box = await tree();
	try {
		const first = box.run(SCRIPT);
		for (const file of OUTPUTS) assert.ok(first.stdout.includes(`[OK] Generated ${file}.`));
		// Same pictures, other bytes: the files must not be rewritten.
		const repacked = await sharp(box.bytes(PAUSED)).png({ compressionLevel: 1 }).toBuffer();
		assert.ok(!repacked.equals(box.bytes(PAUSED)));
		box.write(PAUSED, repacked);
		for (const args of [[], ['--check']]) {
			const again = box.run(SCRIPT, args);
			assert.equal(again.status, 0, again.stderr);
			assert.ok(!again.stdout.includes('Generated'), again.stdout);
			assert.ok(again.stdout.includes('[OK] Paused tray icons are current.'));
		}
		assert.ok(box.bytes(PAUSED).equals(repacked));
	} finally {
		box.remove();
	}
});

test('only the outputs drawn from a changed source are reported', async () => {
	const box = await tree();
	try {
		assert.equal(box.run(SCRIPT).status, 0);
		box.write(DARK, await artwork([0, 200, 0]));
		const result = box.run(SCRIPT, ['--check']);
		assert.equal(result.status, 1);
		assert.ok(result.stderr.includes(`${BLACK} is stale`));
		assert.ok(!result.stderr.includes(PAUSED) && !result.stderr.includes(ICO), result.stderr);
		box.write(SVG, logoSvg('#ffffff', '#000000'));
		const recoloured = box.run(SCRIPT, ['--check']);
		for (const file of OUTPUTS) assert.ok(recoloured.stderr.includes(`${file} is stale`));
	} finally {
		box.remove();
	}
});

test('a logo without one of its two colour tokens stops the run', async () => {
	const box = await tree();
	try {
		for (const [token, svg] of [
			['--background', '<svg>--border: #d0e0f0;</svg>'],
			['--border', '<svg>--background: #102030; --border: #fff;</svg>']
		]) {
			box.write(SVG, svg);
			const result = box.run(SCRIPT);
			assert.equal(result.status, 1);
			assert.ok(
				result.stderr.includes(`[ERROR] logo_simple.svg declares no ${token} colour`),
				result.stderr
			);
			for (const file of OUTPUTS) assert.ok(!box.exists(file));
		}
	} finally {
		box.remove();
	}
});
