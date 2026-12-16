// tools/codegen/codegen-linux-menu-icons.cjs

/**
 * ==============================================================================
 * MODULE: Linux Tray Menu Row Icon Generator
 * DESCRIPTION:
 * Writes the images the Linux tray draws on the left of a menu row, under
 * static/ergopti_plus/_shared/menu/data/row_icons/:
 *   flags/<code>.png  byte copies of the site image flags/<code>.png, the flag the
 *                     Windows language rows draw (from its .bmp sidecar) and
 *                     the website shows;
 *   apps/<id>.png     each bundled app's icon, rendered from the AppIcon.svg its
 *                     macOS bundle ships, the drawing the Windows .ico comes
 *                     from (codegen-windows-app-icons.cjs, which owns the ids).
 *
 * WHY COPIES IN _shared:
 * Every Linux package format ships the _shared tree and none ships the site images
 * (the tray logo is copied there for the same reason, see
 * tools/test/test-linux-tray-icon-assets.cjs). The copies are generated, so they
 * cannot drift from their one source.
 *
 * WHY PNG AT 32 PIXELS:
 * The tray menu is a dbusmenu, whose per-row "icon-data" is PNG bytes the panel
 * scales to its menu icon size (16 px at 100 %); 32 px stays sharp at 200 %.
 *
 * WHY AN APP .png IS REWRITTEN ONLY WHEN ITS PIXELS CHANGE:
 * The rasteriser is libvips (sharp) and its anti-aliasing may differ by a
 * least-significant bit between hosts; see codegen-macos-app-icon.cjs.
 *
 * USAGE:  node tools/codegen/codegen-linux-menu-icons.cjs [--check]
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { appIcons } = require('./codegen-windows-app-icons.cjs');

const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const FLAGS_SOURCE = repoPaths.abs('site_img', 'flags');
const LOCALES_DIR = path.join(
	ROOT,
	'static',
	'ergopti_plus',
	'_shared',
	'core',
	'i18n',
	'data',
	'locales'
);
const OUTPUT_DIR = path.join(
	ROOT,
	'static',
	'ergopti_plus',
	'_shared',
	'menu',
	'data',
	'row_icons'
);

/** Side of an app icon, in pixels (see module header). */
const APP_ICON_SIZE = 32;

/** Largest channel difference treated as the same pixel (see module header). */
const PIXEL_TOLERANCE = 2;

// ==========================================
// ==========================================
// ======= 1/ Sources =======================
// ==========================================
// ==========================================

/**
 * The locale codes the drivers ship, from the shared locale catalogue.
 * @returns {string[]}
 */
function localeCodes() {
	return fs
		.readdirSync(LOCALES_DIR)
		.filter((name) => name.endsWith('.json'))
		.map((name) => name.slice(0, -'.json'.length))
		.sort();
}

/**
 * Every flag to copy, one per shipped locale. A locale without a flag fails:
 * its language row would be the only one drawn without one.
 * @returns {{code: string, source: string, output: string}[]}
 */
function flagIcons() {
	return localeCodes().map((code) => {
		const source = path.join(FLAGS_SOURCE, `${code}.png`);
		if (!fs.existsSync(source))
			throw new Error(`locale '${code}' has no flag at ${path.relative(ROOT, source)}`);
		return { code, source, output: path.join(OUTPUT_DIR, 'flags', `${code}.png`) };
	});
}

/**
 * Every bundled app icon to render, with the id the Linux menu lists it by.
 * @returns {{id: string, svg: string, output: string}[]}
 */
function appMenuIcons() {
	return appIcons().map(({ id, svg }) => ({
		id,
		svg,
		output: path.join(OUTPUT_DIR, 'apps', `${id}.png`)
	}));
}

/**
 * Every output path, relative to the repository root with forward slashes:
 * the generator registry declares exactly these.
 * @returns {string[]}
 */
function outputs() {
	return [...flagIcons(), ...appMenuIcons()].map((icon) =>
		path.relative(ROOT, icon.output).replace(/\\/g, '/')
	);
}

// ==========================================
// ==========================================
// ======= 2/ Rendering =====================
// ==========================================
// ==========================================

/**
 * Renders one SVG at APP_ICON_SIZE, straight from the vectors.
 * @param {string} svgPath Source SVG.
 * @returns {Promise<{png: Buffer, raw: Buffer}>}
 */
async function render(svgPath) {
	const sharp = require('sharp');
	const source = fs.readFileSync(svgPath);
	const meta = await sharp(source).metadata();
	const png = await sharp(source, { density: (72 * APP_ICON_SIZE) / meta.width })
		.resize(APP_ICON_SIZE, APP_ICON_SIZE, { fit: 'fill' })
		.ensureAlpha()
		.png({ compressionLevel: 9, adaptiveFiltering: false, palette: false })
		.toBuffer();
	const raw = await sharp(png).ensureAlpha().raw().toBuffer();
	return { png, raw };
}

/**
 * Tells whether an existing PNG holds the rendered picture within PIXEL_TOLERANCE.
 * @param {string} pngPath Existing output.
 * @param {Buffer} raw Fresh rendering, raw RGBA.
 * @returns {Promise<boolean>}
 */
async function isCurrentPicture(pngPath, raw) {
	if (!fs.existsSync(pngPath)) return false;
	const sharp = require('sharp');
	const current = await sharp(fs.readFileSync(pngPath)).ensureAlpha().raw().toBuffer();
	if (current.length !== raw.length) return false;
	for (let k = 0; k < raw.length; k++)
		if (Math.abs(current[k] - raw[k]) > PIXEL_TOLERANCE) return false;
	return true;
}

// ==========================================
// ==========================================
// ======= 3/ Main ==========================
// ==========================================
// ==========================================

/**
 * Lists files in the output folders that no source produces any more.
 * @param {string[]} expected Absolute output paths.
 * @returns {string[]} Absolute paths of the strays.
 */
function strays(expected) {
	const wanted = new Set(expected.map((file) => path.resolve(file)));
	const found = [];
	for (const folder of ['flags', 'apps']) {
		const dir = path.join(OUTPUT_DIR, folder);
		if (!fs.existsSync(dir)) continue;
		for (const name of fs.readdirSync(dir)) {
			const file = path.resolve(dir, name);
			if (!wanted.has(file)) found.push(file);
		}
	}
	return found;
}

async function main() {
	const check = process.argv.includes('--check');
	let stale = 0;
	const report = (file, what) => {
		const relative = path.relative(ROOT, file).replace(/\\/g, '/');
		if (check) {
			console.error(
				`[ERROR] ${relative} ${what}; run node tools/codegen/codegen-linux-menu-icons.cjs`
			);
			stale++;
			return false;
		}
		console.log(`[OK] ${what === 'is stray' ? 'Removed' : 'Generated'} ${relative}.`);
		return true;
	};

	const flags = flagIcons();
	for (const flag of flags) {
		const bytes = fs.readFileSync(flag.source);
		if (fs.existsSync(flag.output) && fs.readFileSync(flag.output).equals(bytes)) continue;
		if (!report(flag.output, 'is stale')) continue;
		fs.mkdirSync(path.dirname(flag.output), { recursive: true });
		fs.writeFileSync(flag.output, bytes);
	}

	const apps = appMenuIcons();
	for (const app of apps) {
		const rendered = await render(app.svg);
		if (await isCurrentPicture(app.output, rendered.raw)) continue;
		if (!report(app.output, 'is stale')) continue;
		fs.mkdirSync(path.dirname(app.output), { recursive: true });
		fs.writeFileSync(app.output, rendered.png);
	}

	for (const stray of strays([...flags, ...apps].map((icon) => icon.output))) {
		if (report(stray, 'is stray')) fs.rmSync(stray);
	}

	if (stale > 0) process.exit(1);
	console.log('[OK] Linux tray menu row icons are current.');
}

module.exports = { APP_ICON_SIZE, outputs };

if (require.main === module)
	main().catch((err) => {
		console.error(`[ERROR] ${err.message}`);
		process.exit(1);
	});
