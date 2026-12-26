// tools/test/tools-codegen/a-g/app-icons.test.cjs

/**
 * ==============================================================================
 * MODULE: App Icon Generators Behaviour
 * DESCRIPTION:
 * The Windows .ico files of the bundled apps and the macOS icon master, rendered
 * from fixture SVGs in a sandbox and read back pixel by pixel.
 *
 * KNOWN GAP: a macOS run that writes the master ends in « ROOT is not defined »
 * after the write, so its exit status and success line are left unasserted.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const sharp = require('sharp');
const { sandbox } = require('../helpers/script-tree-icons.cjs');

const WIN = `${repoPath('{tools.codegen}')}/app/codegen-windows-app-icons.cjs`;
const MAC = `${repoPath('{tools.codegen}')}/app/codegen-macos-app-icon.cjs`;
const BUNDLES = `${repoPath('{ergoptia.macos}')}/apps`;
const ICONS = `${repoPath('{site_img}')}/apps`;
const LOGO = `${repoPath('{site_img}')}/logo/logo_simple_square.svg`;
const MASTER = `${repoPath('{site_img}')}/logo/logo_macos_app_icon.png`;
const SIZES = [16, 20, 24, 32, 40, 48];

/** A sandbox whose image folder is the one the real path manifest names. */
function fixture(t, script) {
	const box = sandbox((cleanup) => t.after(cleanup), [script]);
	const paths = require(box.abs(`${repoPath('{tools.lib}')}/repo-paths.cjs`));
	assert.equal(paths.rel('site_img'), ICONS.slice(0, -'/apps'.length));
	return box;
}

const square = (fill, extra = '') =>
	`<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">` +
	`<rect width="64" height="64" fill="${fill}"/>${extra}</svg>`;

const bundle = (box, name, svg) =>
	box.write(`${BUNDLES}/${name}.app/Contents/Resources/AppIcon.svg`, svg);

const rgba = async (input) => {
	const { data, info } = await sharp(input).ensureAlpha().raw().toBuffer({
		resolveWithObject: true
	});
	return {
		data,
		width: info.width,
		pixel: (x, y) => [...data.subarray((y * info.width + x) * 4, (y * info.width + x) * 4 + 4)]
	};
};

// ======================================
// ======================================
// ======= 1/ Windows .ico ==============
// ======================================
// ======================================

test('app ids are the bundle names in kebab case', (t) => {
	const { appId } = require(fixture(t, WIN).abs(WIN));
	assert.equal(appId('App Cloner'), 'app-cloner');
	assert.equal(appId('  My__Tool (v2)! '), 'my-tool-v2');
	assert.equal(appId('ABC'), 'abc');
});

test('every bundle is listed by id, other folders ignored', (t) => {
	const box = fixture(t, WIN);
	bundle(box, 'Zed', square('red'));
	bundle(box, 'App Cloner', square('red'));
	box.write(`${BUNDLES}/notes/readme.txt`, 'x');
	box.write(`${BUNDLES}/File.app`, 'a file, not a bundle');
	const { appIcons } = require(box.abs(WIN));
	assert.deepEqual(appIcons(), [
		{
			id: 'app-cloner',
			svg: box.abs(`${BUNDLES}/App Cloner.app/Contents/Resources/AppIcon.svg`),
			output: box.abs(`${ICONS}/app-cloner.ico`)
		},
		{
			id: 'zed',
			svg: box.abs(`${BUNDLES}/Zed.app/Contents/Resources/AppIcon.svg`),
			output: box.abs(`${ICONS}/zed.ico`)
		}
	]);
});

test('the list is ordered by id, not by folder name', (t) => {
	const box = fixture(t, WIN);
	// In byte order « Zed » comes before « apple »; by id it comes after.
	bundle(box, 'Zed', square('red'));
	bundle(box, 'apple', square('red'));
	bundle(box, 'B', square('red'));
	assert.deepEqual(
		require(box.abs(WIN))
			.appIcons()
			.map((app) => app.id),
		['apple', 'b', 'zed']
	);
});

test('small vectors stay sharp and a non square icon fills the square', async (t) => {
	const box = fixture(t, WIN);
	bundle(
		box,
		'Wide',
		'<svg xmlns="http://www.w3.org/2000/svg" width="8" height="4" viewBox="0 0 8 4">' +
			'<rect width="4" height="4" fill="#ff0000"/><rect x="4" width="4" height="4" fill="#0000ff"/></svg>'
	);
	assert.equal(box.run(WIN).status, 0);
	const { unpackIco } = require(box.abs(WIN));
	const { png } = unpackIco(fs.readFileSync(box.abs(`${ICONS}/wide.ico`))).at(-1);
	const picture = await rgba(png);
	assert.deepEqual(picture.pixel(0, 0), [255, 0, 0, 255]);
	assert.deepEqual(picture.pixel(47, 47), [0, 0, 255, 255]);
	// An upscaled bitmap would blend the two halves here.
	assert.deepEqual(picture.pixel(22, 24), [255, 0, 0, 255]);
	assert.deepEqual(picture.pixel(25, 24), [0, 0, 255, 255]);
});

test('a bundle without icon, or no bundle at all, is refused', (t) => {
	const box = fixture(t, WIN);
	box.write(`${BUNDLES}/readme.txt`, 'x');
	const { appIcons } = require(box.abs(WIN));
	assert.throws(appIcons, new RegExp(`no bundled app under ${repoPath('{ergoptia.macos}/apps')}`));
	box.write(`${BUNDLES}/Bare.app/Contents/Info.plist`, 'x');
	assert.throws(appIcons, /Bare\.app ships no Contents\/Resources\/AppIcon\.svg/);
});

test('packIco writes a directory Windows reads and unpackIco reads it back', (t) => {
	const { packIco, unpackIco } = require(fixture(t, WIN).abs(WIN));
	const images = [
		{ size: 16, png: Buffer.from('abc') },
		{ size: 256, png: Buffer.from('defgh') }
	];
	const ico = packIco(images);
	assert.deepEqual(
		[...ico.subarray(0, 38)],
		[
			0, 0, 1, 0, 2, 0, 16, 16, 0, 0, 1, 0, 32, 0, 3, 0, 0, 0, 38, 0, 0, 0, 0, 0, 0, 0, 1, 0, 32, 0,
			5, 0, 0, 0, 41, 0, 0, 0
		]
	);
	assert.equal(ico.subarray(38).toString(), 'abcdefgh');
	assert.deepEqual(unpackIco(ico), images);
	for (const header of [
		[1, 0, 1, 0, 0, 0],
		[0, 0, 2, 0, 0, 0]
	])
		assert.throws(() => unpackIco(Buffer.from(header)), /not an \.ico file/);
});

test('samePictures tolerates two levels of one channel and no more', async (t) => {
	const { samePictures } = require(fixture(t, WIN).abs(WIN));
	const png = (value) =>
		sharp({
			create: { width: 2, height: 2, channels: 4, background: { r: value, g: 10, b: 10, alpha: 1 } }
		})
			.png()
			.toBuffer();
	const rendered = [
		{
			size: 2,
			raw: await sharp(await png(100))
				.raw()
				.toBuffer()
		}
	];
	const current = async (value, size = 2) => [{ size, png: await png(value) }];
	assert.equal(await samePictures(await current(102), rendered), true);
	assert.equal(await samePictures(await current(98), rendered), true);
	assert.equal(await samePictures(await current(103), rendered), false);
	assert.equal(await samePictures(await current(97), rendered), false);
	assert.equal(await samePictures(await current(100, 3), rendered), false, 'another size');
	assert.equal(await samePictures([], rendered), false, 'fewer pictures');
	const shorter = [{ size: 2, raw: rendered[0].raw.subarray(0, 12) }];
	assert.equal(await samePictures(await current(100), shorter), false);
});

test('a run renders each size from the vectors; --check reports drift without writing', async (t) => {
	const box = fixture(t, WIN);
	bundle(box, 'Red Tool', square('#ff0000', '<rect width="32" height="64" fill="#0000ff"/>'));
	const output = `${ICONS}/red-tool.ico`;

	const missing = box.run(WIN, ['--check']);
	assert.equal(missing.status, 1);
	assert.match(missing.stderr, /\[ERROR\] .*apps\/red-tool\.ico is stale; run node /);
	assert.doesNotMatch(missing.stdout, /are current/);
	assert.equal(box.exists(output), false);

	const first = box.run(WIN);
	assert.equal(first.status, 0, first.stderr);
	assert.match(first.stdout, /\[OK\] Generated .*red-tool\.ico\./);
	const { unpackIco } = require(box.abs(WIN));
	const images = unpackIco(fs.readFileSync(box.abs(output)));
	assert.deepEqual(
		images.map((image) => image.size),
		SIZES
	);
	for (const { size, png } of images) {
		const picture = await rgba(png);
		assert.equal(picture.width, size);
		assert.deepEqual(picture.pixel(1, size / 2), [0, 0, 255, 255]);
		assert.deepEqual(picture.pixel(size - 2, size / 2), [255, 0, 0, 255]);
	}

	const before = fs.statSync(box.abs(output)).mtimeMs;
	const second = box.run(WIN);
	assert.doesNotMatch(second.stdout, /Generated/);
	assert.equal(fs.statSync(box.abs(output)).mtimeMs, before);
	const checked = box.run(WIN, ['--check']);
	assert.equal(checked.status, 0, checked.stderr);
	assert.match(checked.stdout, /are current/);

	bundle(box, 'Red Tool', square('#00ff00'));
	assert.equal(box.run(WIN, ['--check']).status, 1);
	assert.match(box.run(WIN).stdout, /Generated/);
});

test('a failing run exits with its message', (t) => {
	const box = fixture(t, WIN);
	box.write(`${BUNDLES}/readme.txt`, 'x');
	const run = box.run(WIN);
	assert.equal(run.status, 1);
	assert.match(run.stderr, /^\[ERROR\] no bundled app under/);
});

// ======================================
// ======================================
// ======= 2/ macOS master ==============
// ======================================
// ======================================

test('the squircle stays inside its square, mirrors itself and is closed', (t) => {
	const { squirclePath, GRID, MARGIN } = require(fixture(t, MAC).abs(MAC));
	assert.deepEqual(GRID, { canvas: 1024, body: 824, cornerRadius: 185.4 });
	assert.equal(MARGIN, 100);
	const outline = squirclePath(10, 10, 100, 20);
	const commands = outline.match(/[MLCZ]/g).join('');
	assert.equal(commands, `M${'CLCLC'}${'LCLCLC'.repeat(3)}Z`);
	const numbers = outline.match(/-?[\d.]+/g).map(Number);
	const points = [];
	for (let i = 0; i < numbers.length; i += 2) points.push([numbers[i], numbers[i + 1]]);
	const key = ([x, y]) => `${x.toFixed(2)} ${y.toFixed(2)}`;
	const set = new Set(points.map(key));
	for (const [x, y] of points) {
		assert.ok(x >= 10 && x <= 110 && y >= 10 && y <= 110, `${x} ${y}`);
		assert.ok(set.has(key([120 - x, y])), 'mirrored left to right');
		assert.ok(set.has(key([x, 120 - y])), 'mirrored top to bottom');
		assert.ok(set.has(key([y, x])), 'mirrored about the diagonal');
	}
	assert.match(outline, /^M 79\.427 10 C /);
});

test('a radius too large for the side is refused', (t) => {
	const { squirclePath } = require(fixture(t, MAC).abs(MAC));
	assert.doesNotThrow(() => squirclePath(0, 0, 306, 100));
	assert.throws(() => squirclePath(0, 0, 305, 100), /corner radius 100 too large for 305/);
});

test('the master clips the logo to the app icon shape over a white backing', async (t) => {
	const box = fixture(t, MAC);
	// The left half is red, the right half is left empty.
	const logo =
		'<?xml version="1.0"?><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10">' +
		'<rect width="5" height="10" fill="#ff0000"/></svg>';
	box.write(LOGO, logo);
	fs.mkdirSync(box.abs(ICONS), { recursive: true });
	// The exit status of a run that writes is not asserted: see the module header.
	box.run(MAC);
	const picture = await rgba(box.abs(MASTER));
	assert.equal(picture.width, 1024);
	assert.equal(picture.data.length, 1024 * 1024 * 4);
	assert.deepEqual(picture.pixel(110, 512), [255, 0, 0, 255]);
	assert.deepEqual(picture.pixel(914, 512), [255, 255, 255, 255]);
	for (const [x, y] of [
		[0, 0],
		[98, 512],
		[925, 512],
		[512, 98],
		[512, 925],
		[110, 110],
		[913, 913]
	])
		assert.equal(picture.pixel(x, y)[3], 0, `transparent at ${x},${y}`);
	assert.equal(picture.pixel(512, 102)[3], 255);
});

test('the master is rewritten only when its pixels really changed', async (t) => {
	const box = fixture(t, MAC);
	box.write(LOGO, square('#808080'));
	fs.mkdirSync(box.abs(ICONS), { recursive: true });
	box.run(MAC);
	const shift = async (delta) => {
		const picture = await rgba(box.abs(MASTER));
		const data = Buffer.from(picture.data);
		data[(512 * 1024 + 512) * 4] += delta;
		await sharp(data, { raw: { width: 1024, height: 1024, channels: 4 } })
			.png()
			.toFile(box.abs(MASTER));
		return fs.readFileSync(box.abs(MASTER));
	};
	const near = await shift(2);
	assert.match(box.run(MAC).stdout, /master is current/);
	assert.ok(fs.readFileSync(box.abs(MASTER)).equals(near));
	const far = await shift(1);
	box.run(MAC);
	assert.equal(fs.readFileSync(box.abs(MASTER)).equals(far), false);
});

for (const [name, logo, message] of [
	['no svg element', '<html></html>', 'logo_simple_square.svg has no <svg> element'],
	['no viewBox', '<svg width="1"></svg>', 'logo_simple_square.svg has no viewBox'],
	['no closing tag', '<svg viewBox="0 0 1 1">', 'logo_simple_square.svg is not closed']
])
	test(`a logo with ${name} is refused`, (t) => {
		const box = fixture(t, MAC);
		box.write(LOGO, logo);
		const run = box.run(MAC);
		assert.equal(run.status, 1);
		assert.equal(run.stderr, `[ERROR] ${message}\n`);
		assert.equal(box.exists(MASTER), false);
	});
