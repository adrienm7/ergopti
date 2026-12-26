// tools/test/tools-codegen/a-g/app-icons-output.test.cjs

/**
 * ==============================================================================
 * MODULE: App Icon Generators Written Bytes
 * DESCRIPTION:
 * The PNG encoding of the written icons, what counts as an outdated macOS master,
 * a rasterizer that returns the wrong size, and the paths a Windows run reports.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const zlib = require('node:zlib');
const sharp = require('sharp');
const { sandbox } = require('../helpers/script-tree-icons.cjs');

const WIN = `${repoPath('{tools.codegen}')}/app/codegen-windows-app-icons.cjs`;
const MAC = `${repoPath('{tools.codegen}')}/app/codegen-macos-app-icon.cjs`;
const ICONS = `${repoPath('{site_img}')}/apps`;
const ICON = `${ICONS}/shade.ico`;
const SOURCE = `${repoPath('{ergoptia.macos}')}/apps/Shade.app/Contents/Resources/AppIcon.svg`;
const LOGO = `${repoPath('{site_img}')}/logo/logo_simple_square.svg`;
const MASTER = `${repoPath('{site_img}')}/logo/logo_macos_app_icon.png`;

/** A diagonal gradient: the picture an adaptive filter or a palette would change. */
const GRADIENT =
	'<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">' +
	'<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#f00"/>' +
	'<stop offset="1" stop-color="#00f"/></linearGradient></defs>' +
	'<rect width="64" height="64" fill="url(#g)"/></svg>';

/** Preloaded into a run: one side of the rasterized size comes back one short. */
const SKEWED_SHARP = `
const Module = require('node:module');
const load = Module._load;
Module._load = function (request, ...rest) {
	const real = load.call(this, request, ...rest);
	if (request !== 'sharp') return real;
	return Object.assign((...args) => {
		const image = real(...args);
		const raw = image.raw.bind(image);
		image.raw = (...options) => {
			const out = raw(...options);
			const toBuffer = out.toBuffer.bind(out);
			out.toBuffer = async (wanted) => {
				const result = await toBuffer(wanted);
				if (wanted && wanted.resolveWithObject) result.info[process.env.SKEWED_SIDE] -= 1;
				return result;
			};
			return out;
		};
		return image;
	}, real);
};
`;

function macTree(t, logo = GRADIENT) {
	const box = sandbox((cleanup) => t.after(cleanup), [MAC]);
	box.write(LOGO, logo);
	return box;
}

/** Asserts an 8-bit RGBA PNG whose every row is stored unfiltered. */
function assertPlainRgba(png) {
	assert.equal(png.readUInt8(24), 8, 'bit depth');
	assert.equal(png.readUInt8(25), 6, 'color type RGBA, not a palette');
	const width = png.readUInt32BE(16);
	const chunks = [];
	for (let at = 8; at < png.length; at += 12 + png.readUInt32BE(at))
		if (png.toString('ascii', at + 4, at + 8) === 'IDAT')
			chunks.push(png.subarray(at + 8, at + 8 + png.readUInt32BE(at)));
	const rows = zlib.inflateSync(Buffer.concat(chunks));
	const filters = new Set();
	for (let at = 0; at < rows.length; at += 1 + width * 4) filters.add(rows[at]);
	assert.deepEqual([...filters], [0]);
}

/** Replaces the master with an edited copy of its pixels. */
async function editMaster(box, height, edit = () => {}) {
	const pixels = await sharp(box.abs(MASTER)).ensureAlpha().raw().toBuffer();
	const data = Buffer.alloc(1024 * height * 4);
	pixels.copy(data);
	edit(data);
	await sharp(data, { raw: { width: 1024, height, channels: 4 } })
		.png()
		.toFile(box.abs(MASTER));
}

test('the macOS master is written as an unfiltered RGBA PNG', (t) => {
	const box = macTree(t);
	box.run(MAC);
	assertPlainRgba(fs.readFileSync(box.abs(MASTER)));
});

test('the Windows icons hold unfiltered RGBA PNG pictures', (t) => {
	const box = sandbox((cleanup) => t.after(cleanup), [WIN]);
	box.write(SOURCE, GRADIENT);
	assert.equal(box.run(WIN).status, 0);
	const { unpackIco } = require(box.abs(WIN));
	for (const { png } of unpackIco(fs.readFileSync(box.abs(ICON)))) assertPlainRgba(png);
});

test('a master of another height, or off in its very first channel, is rewritten', async (t) => {
	const box = macTree(t);
	box.run(MAC);
	const written = fs.readFileSync(box.abs(MASTER));
	for (const [label, height, edit] of [
		['one row short', 1023],
		['one row long', 1025],
		['first channel', 1024, (data) => (data[0] += 3)]
	]) {
		await editMaster(box, height, edit);
		assert.doesNotMatch(box.run(MAC).stdout, /master is current/, label);
		assert.ok(fs.readFileSync(box.abs(MASTER)).equals(written), label);
	}
});

test('samePictures compares the very first channel', async (t) => {
	const box = sandbox((cleanup) => t.after(cleanup), [WIN]);
	const { samePictures } = require(box.abs(WIN));
	const png = await sharp({
		create: { width: 2, height: 2, channels: 4, background: { r: 100, g: 10, b: 10, alpha: 1 } }
	})
		.png()
		.toBuffer();
	const raw = await sharp(png).raw().toBuffer();
	raw[0] += 3;
	assert.equal(await samePictures([{ size: 2, png }], [{ size: 2, raw }]), false);
});

test('a logo with a > inside an attribute still renders', (t) => {
	const box = macTree(t, GRADIENT.replace('viewBox="0 0 64 64">', 'viewBox="0 0 64 64" x="]]>">'));
	box.run(MAC);
	assert.ok(box.exists(MASTER));
});

for (const side of ['width', 'height'])
	test(`a rasterised ${side} off the icon grid is refused and nothing is written`, (t) => {
		const box = macTree(t);
		box.write('skewed-sharp.cjs', SKEWED_SHARP);
		const run = box.run(MAC, [], {
			NODE_OPTIONS: `--require ${box.abs('skewed-sharp.cjs')}`,
			SKEWED_SIDE: side
		});
		const size = side === 'width' ? '1023x1024' : '1024x1023';
		assert.equal(run.status, 1);
		assert.equal(run.stderr, `[ERROR] rendered ${size}, expected 1024\n`);
		assert.equal(box.exists(MASTER), false);
	});

test('a radius that fills exactly half the side is accepted', (t) => {
	const { squirclePath } = require(macTree(t).abs(MAC));
	assert.match(squirclePath(0, 0, 1.52866483 * 100 * 2, 100), /^M /);
});

test('paths are reported with forward slashes where the separator is a backslash', (t) => {
	const box = sandbox((cleanup) => t.after(cleanup), [WIN]);
	box.write(SOURCE, GRADIENT);
	box.write(
		'windows-relative.cjs',
		"const path = require('node:path');\npath.relative = path.win32.relative;\n"
	);
	const env = { NODE_OPTIONS: `--require ${box.abs('windows-relative.cjs')}` };
	const stale = box.run(WIN, ['--check'], env);
	assert.equal(
		stale.stderr,
		`[ERROR] ${ICON} is stale; run node ${repoPath('{tools}')}/codegen/app/codegen-windows-app-icons.cjs\n`
	);
	const run = box.run(WIN, [], env);
	assert.equal(run.status, 0, run.stderr);
	assert.ok(run.stdout.startsWith(`[OK] Generated ${ICON}.\n`), run.stdout);
});
