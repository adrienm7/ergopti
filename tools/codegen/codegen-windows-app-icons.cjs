// tools/codegen/codegen-windows-app-icons.cjs

/**
 * ==============================================================================
 * MODULE: Windows Bundled App Icon Generator
 * DESCRIPTION:
 * Renders each bundled app's own icon (the AppIcon.svg its macOS bundle ships
 * in Contents/Resources) into apps/<id>.ico of the site images, the icon the Windows
 * tray draws on the left of the app's row in the Applications submenu.
 *
 * WHY THE SVG OF THE macOS BUNDLE:
 * It is the one drawing of each app; the Windows apps are scripts with no icon
 * resource of their own. The id is the bundle name in kebab case ("App Cloner"
 * becomes app-cloner), the id windows/apps/ui/menu/apps.ahk lists the app by.
 *
 * WHY AN .ico WITH SEVERAL SIZES:
 * Win32 menus cannot draw SVG, and a menu icon follows the small-icon size of
 * the display scale (16 px at 100 %, 24 px at 150 %, 32 px at 200 %...). The
 * driver loads the size Windows asks for once per session; every size here is
 * rendered from the vector source, never downscaled from a larger bitmap.
 *
 * WHY AN .ico IS REWRITTEN ONLY WHEN ITS PIXELS CHANGE:
 * The rasteriser is libvips (sharp) and its anti-aliasing may differ by a
 * least-significant bit between hosts; see codegen-macos-app-icon.cjs.
 *
 * USAGE:  node tools/codegen/codegen-windows-app-icons.cjs [--check]
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const BUNDLES_DIR = path.join(ROOT, 'apps', 'ergoptia', 'macos', 'apps');
const OUTPUT_DIR = repoPaths.abs('site_img', 'apps');

/** Small-icon sizes of the display scales from 100 % to 300 %. */
const SIZES = Object.freeze([16, 20, 24, 32, 40, 48]);

/** Largest channel difference treated as the same pixel (see module header). */
const PIXEL_TOLERANCE = 2;

// ==========================================
// ==========================================
// ======= 1/ Sources =======================
// ==========================================
// ==========================================

/**
 * Turns a bundle name into the id the Windows menu lists the app by.
 * @param {string} name Bundle name without ".app".
 * @returns {string} Kebab-case id.
 */
function appId(name) {
	return name
		.trim()
		.toLowerCase()
		.replace(/[^a-z0-9]+/g, '-')
		.replace(/^-|-$/g, '');
}

/**
 * Lists every bundled app with its icon source, sorted by id.
 * @returns {{id: string, svg: string, output: string}[]}
 */
function appIcons() {
	const apps = [];
	for (const entry of fs.readdirSync(BUNDLES_DIR, { withFileTypes: true })) {
		if (!entry.isDirectory() || !entry.name.endsWith('.app')) continue;
		const svg = path.join(BUNDLES_DIR, entry.name, 'Contents', 'Resources', 'AppIcon.svg');
		if (!fs.existsSync(svg))
			throw new Error(`${entry.name} ships no Contents/Resources/AppIcon.svg`);
		const id = appId(entry.name.slice(0, -'.app'.length));
		apps.push({ id, svg, output: path.join(OUTPUT_DIR, `${id}.ico`) });
	}
	if (apps.length === 0)
		throw new Error(`no bundled app under ${path.relative(ROOT, BUNDLES_DIR)}`);
	return apps.sort((a, b) => a.id.localeCompare(b.id));
}

// ==========================================
// ==========================================
// ======= 2/ Icon container ================
// ==========================================
// ==========================================

/**
 * Packs PNG images into one .ico (PNG entries are read by Windows Vista and later).
 * @param {{size: number, png: Buffer}[]} images One image per size.
 * @returns {Buffer} The .ico file.
 */
function packIco(images) {
	const header = Buffer.alloc(6 + 16 * images.length);
	header.writeUInt16LE(0, 0);
	header.writeUInt16LE(1, 2);
	header.writeUInt16LE(images.length, 4);
	let offset = header.length;
	images.forEach(({ size, png }, i) => {
		const at = 6 + 16 * i;
		header.writeUInt8(size >= 256 ? 0 : size, at);
		header.writeUInt8(size >= 256 ? 0 : size, at + 1);
		header.writeUInt8(0, at + 2);
		header.writeUInt8(0, at + 3);
		header.writeUInt16LE(1, at + 4);
		header.writeUInt16LE(32, at + 6);
		header.writeUInt32LE(png.length, at + 8);
		header.writeUInt32LE(offset, at + 12);
		offset += png.length;
	});
	return Buffer.concat([header, ...images.map((image) => image.png)]);
}

/**
 * Reads back the PNG entries of an .ico written by packIco.
 * @param {Buffer} ico The .ico file.
 * @returns {{size: number, png: Buffer}[]}
 */
function unpackIco(ico) {
	if (ico.readUInt16LE(0) !== 0 || ico.readUInt16LE(2) !== 1) throw new Error('not an .ico file');
	const images = [];
	for (let i = 0; i < ico.readUInt16LE(4); i++) {
		const at = 6 + 16 * i;
		const size = ico.readUInt8(at) || 256;
		const length = ico.readUInt32LE(at + 8);
		const offset = ico.readUInt32LE(at + 12);
		images.push({ size, png: ico.subarray(offset, offset + length) });
	}
	return images;
}

// ==========================================
// ==========================================
// ======= 3/ Rendering =====================
// ==========================================
// ==========================================

/**
 * Renders one SVG at every size, straight from the vectors.
 * @param {string} svgPath Source SVG.
 * @returns {Promise<{size: number, png: Buffer, raw: Buffer}[]>}
 */
async function render(svgPath) {
	const sharp = require('sharp');
	const source = fs.readFileSync(svgPath);
	const meta = await sharp(source).metadata();
	const images = [];
	for (const size of SIZES) {
		const png = await sharp(source, { density: (72 * size) / meta.width })
			.resize(size, size, { fit: 'fill' })
			.ensureAlpha()
			.png({ compressionLevel: 9, adaptiveFiltering: false, palette: false })
			.toBuffer();
		const raw = await sharp(png).ensureAlpha().raw().toBuffer();
		images.push({ size, png, raw });
	}
	return images;
}

/**
 * Tells whether an output's images show the rendered pictures within PIXEL_TOLERANCE.
 * @param {{size: number, png: Buffer}[]|null} current The images it holds, null without a file.
 * @param {{size: number, raw: Buffer}[]} rendered Fresh rendering.
 * @returns {Promise<boolean>}
 */
async function sameImages(current, rendered) {
	if (current === null || current.length !== rendered.length) return false;
	const sharp = require('sharp');
	for (let i = 0; i < rendered.length; i++) {
		if (current[i].size !== rendered[i].size) return false;
		const raw = await sharp(current[i].png).ensureAlpha().raw().toBuffer();
		if (raw.length !== rendered[i].raw.length) return false;
		for (let k = 0; k < raw.length; k++)
			if (Math.abs(raw[k] - rendered[i].raw[k]) > PIXEL_TOLERANCE) return false;
	}
	return true;
}

/**
 * Writes the outputs whose pictures changed; with --check, names them and exits 1.
 * @param {{output: string, render: function(): Promise<object[]>, read: function(Buffer): object[],
 *   pack: function(object[]): Buffer}[]} entries One per output: its fresh images, the images
 *   its file holds and the bytes of new ones.
 * @param {string} script Path of the generator from the root, for its messages.
 * @param {string} subject What the outputs are, for the last line.
 */
async function publishIcons(entries, script, subject) {
	const check = process.argv.includes('--check');
	let stale = 0;
	for (const entry of entries) {
		const rendered = await entry.render();
		const current = fs.existsSync(entry.output) ? entry.read(fs.readFileSync(entry.output)) : null;
		if (await sameImages(current, rendered)) continue;
		const relative = path.relative(ROOT, entry.output).replace(/\\/g, '/');
		if (check) {
			console.error(`[ERROR] ${relative} is stale; run node ${script}`);
			stale++;
			continue;
		}
		fs.mkdirSync(path.dirname(entry.output), { recursive: true });
		fs.writeFileSync(entry.output, entry.pack(rendered));
		console.log(`[OK] Generated ${relative}.`);
	}
	if (stale > 0) process.exit(1);
	console.log(`[OK] ${subject} are current.`);
}

/** Runs publishIcons as a script: a failure is one line and exit status 1. */
function runIconGenerator(entries, script, subject) {
	publishIcons(entries, script, subject).catch((err) => {
		console.error(`[ERROR] ${err.message}`);
		process.exit(1);
	});
}

module.exports = { SIZES, appId, appIcons, packIco, unpackIco, runIconGenerator };

if (require.main === module)
	runIconGenerator(
		appIcons().map((app) => ({
			output: app.output,
			render: () => render(app.svg),
			read: unpackIco,
			pack: packIco
		})),
		path.relative(ROOT, __filename).replace(/\\/g, '/'),
		'Windows bundled app icons'
	);
