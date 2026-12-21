// tools/codegen/codegen-tray-paused-icons.cjs

/**
 * ==============================================================================
 * MODULE: Paused Tray Icon Generator
 * DESCRIPTION:
 * Draws a pause badge (two bars on a ringed disc, bottom right) on the paused
 * logos every tray shows: the Windows tray's logo_simple_disabled.ico, and the
 * Linux tray's and macOS menu bar's ergopti_tray_paused.png (variant v1) and
 * ergopti_tray_black.png (variant v2). The running logos are left as they are.
 *
 * WHY A SHAPE AND NOT ONLY A COLOUR:
 * The paused logo used to be the running logo in grey, with the same outline:
 * at tray size, for a colour-blind user, in a monochrome or high-contrast tray,
 * or seen from the corner of an eye, running and paused looked the same. A
 * badge changes the silhouette, so the state reads without colour (WCAG 1.4.1,
 * use of colour). The tooltip still names the state for screen readers.
 *
 * WHY THE BADGE IS OPAQUE AND RINGED:
 * No tray draws these logos as template images, so the badge keeps its own
 * colours: a dark disc with light bars, inside a light ring that separates it
 * from a dark menu bar as well as from a light one. Both colours are the
 * logo's own tokens (--background and --border of logo_simple.svg), read here,
 * never typed.
 *
 * WHY THE SOURCES ARE THE HAND-DRAWN GREY AND DARK LOGOS:
 * logo_simple_disabled.png and logo_black.png stay the artwork; only the
 * badged copies are generated, so regenerating never compounds a badge.
 *
 * WHY AN OUTPUT IS REWRITTEN ONLY WHEN ITS PIXELS CHANGE:
 * libvips (sharp) may differ by a least-significant bit between hosts; see
 * codegen-macos-app-icon.cjs.
 *
 * USAGE:  node tools/codegen/codegen-tray-paused-icons.cjs [--check]
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const repoPaths = require('../lib/repo-paths.cjs');
const { SHARED_REL } = require('../lib/paths.cjs');
const { packIco, unpackIco } = require('./codegen-windows-app-icons.cjs');

const ROOT = repoPaths.REPO_ROOT;
const LOGO_SVG = repoPaths.abs('site_img', 'logo', 'logo_simple.svg');
const TRAY_DATA = path.join(ROOT, SHARED_REL, 'tray', 'data');

/** Each badged output and the artwork it is drawn on. */
const OUTPUTS = Object.freeze([
	{
		source: repoPaths.abs('site_img', 'logo', 'logo_simple_disabled.png'),
		output: path.join(TRAY_DATA, 'ergopti_tray_paused.png'),
		kind: 'png'
	},
	{
		source: repoPaths.abs('site_img', 'logo', 'logo_black.png'),
		output: path.join(TRAY_DATA, 'ergopti_tray_black.png'),
		kind: 'png'
	},
	{
		source: repoPaths.abs('site_img', 'logo', 'logo_simple_disabled.png'),
		output: repoPaths.abs('site_img', 'logo', 'logo_simple_disabled.ico'),
		kind: 'ico'
	}
]);

/** Side of the PNG outputs, the size of their artwork. */
const CANVAS = 512;

/** Tray sizes of the display scales from 100 % to 300 %, plus the large view. */
const ICO_SIZES = Object.freeze([16, 20, 24, 32, 40, 48, 256]);

/**
 * The badge, in fractions of the icon side: large enough that its bars stay
 * two pixels wide at 16 px, placed over the bottom-right of the logo's disc.
 */
const BADGE = Object.freeze({
	centre: 0.72,
	radius: 0.27,
	ring: 0.045,
	barWidth: 0.065,
	barHeight: 0.22,
	barGap: 0.065
});

/** Largest channel difference treated as the same pixel (see module header). */
const PIXEL_TOLERANCE = 2;

// ==========================================
// ==========================================
// ======= 1/ Badge =========================
// ==========================================
// ==========================================

/**
 * Reads one colour token of the logo's stylesheet.
 * @param {string} svg logo_simple.svg.
 * @param {string} name Custom property name, with its dashes.
 * @returns {string} A #rrggbb colour.
 */
function logoToken(svg, name) {
	const match = svg.match(new RegExp(`${name}:\\s*(#[0-9a-fA-F]{6})\\b`));
	if (!match) throw new Error(`logo_simple.svg declares no ${name} colour`);
	return match[1];
}

/**
 * Draws the pause badge alone on a transparent square.
 * @param {number} side Square side in pixels.
 * @param {{fill: string, ring: string}} colours Disc and ring/bar colours.
 * @returns {string} SVG text.
 */
function badgeSvg(side, colours) {
	const c = BADGE.centre * side;
	const r = BADGE.radius * side;
	const ring = BADGE.ring * side;
	const w = BADGE.barWidth * side;
	const h = BADGE.barHeight * side;
	const gap = BADGE.barGap * side;
	const top = c - h / 2;
	const left = c - gap / 2 - w;
	const right = c + gap / 2;
	const n = (v) => Number(v.toFixed(3));
	return (
		`<svg xmlns="http://www.w3.org/2000/svg" width="${side}" height="${side}" viewBox="0 0 ${side} ${side}">` +
		`<circle cx="${n(c)}" cy="${n(c)}" r="${n(r)}" fill="${colours.ring}"/>` +
		`<circle cx="${n(c)}" cy="${n(c)}" r="${n(r - ring)}" fill="${colours.fill}"/>` +
		`<rect x="${n(left)}" y="${n(top)}" width="${n(w)}" height="${n(h)}" rx="${n(w / 4)}" fill="${colours.ring}"/>` +
		`<rect x="${n(right)}" y="${n(top)}" width="${n(w)}" height="${n(h)}" rx="${n(w / 4)}" fill="${colours.ring}"/>` +
		'</svg>'
	);
}

// ==========================================
// ==========================================
// ======= 2/ Rendering =====================
// ==========================================
// ==========================================

/**
 * Draws the badge on one artwork at one size.
 * @param {string} source Artwork PNG.
 * @param {number} side Output side.
 * @param {{fill: string, ring: string}} colours Badge colours.
 * @returns {Promise<{size: number, png: Buffer, raw: Buffer}>}
 */
async function renderAt(source, side, colours) {
	const sharp = require('sharp');
	const art = await sharp(source)
		.resize(side, side, { fit: 'fill' })
		.ensureAlpha()
		.png()
		.toBuffer();
	const png = await sharp(art)
		.composite([{ input: Buffer.from(badgeSvg(side, colours)), top: 0, left: 0 }])
		.ensureAlpha()
		.png({ compressionLevel: 9, adaptiveFiltering: false, palette: false })
		.toBuffer();
	const raw = await sharp(png).ensureAlpha().raw().toBuffer();
	return { size: side, png, raw };
}

/**
 * Renders every image of one output.
 * @param {{source: string, kind: string}} entry Output declaration.
 * @param {{fill: string, ring: string}} colours Badge colours.
 * @returns {Promise<{size: number, png: Buffer, raw: Buffer}[]>}
 */
async function render(entry, colours) {
	const sizes = entry.kind === 'ico' ? ICO_SIZES : [CANVAS];
	const images = [];
	for (const side of sizes) images.push(await renderAt(entry.source, side, colours));
	return images;
}

/**
 * Decodes the images an existing output holds.
 * @param {{output: string, kind: string}} entry Output declaration.
 * @returns {{size: number, png: Buffer}[]|null} Null when the file is missing.
 */
function currentImages(entry) {
	if (!fs.existsSync(entry.output)) return null;
	const bytes = fs.readFileSync(entry.output);
	return entry.kind === 'ico' ? unpackIco(bytes) : [{ size: CANVAS, png: bytes }];
}

/**
 * Tells whether an existing output holds the rendered pictures within PIXEL_TOLERANCE.
 * @param {{output: string, kind: string}} entry Output declaration.
 * @param {{size: number, raw: Buffer}[]} rendered Fresh rendering.
 * @returns {Promise<boolean>}
 */
async function isCurrent(entry, rendered) {
	const sharp = require('sharp');
	const current = currentImages(entry);
	if (current === null || current.length !== rendered.length) return false;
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
 * The badge colours, read from the logo.
 * @returns {{fill: string, ring: string}}
 */
function badgeColours() {
	const svg = fs.readFileSync(LOGO_SVG, 'utf8');
	return { fill: logoToken(svg, '--background'), ring: logoToken(svg, '--border') };
}

async function main() {
	const check = process.argv.includes('--check');
	const colours = badgeColours();
	let stale = 0;
	for (const entry of OUTPUTS) {
		const rendered = await render(entry, colours);
		const relative = path.relative(ROOT, entry.output).replace(/\\/g, '/');
		if (await isCurrent(entry, rendered)) continue;
		if (check) {
			console.error(
				`[ERROR] ${relative} is stale; run node tools/codegen/codegen-tray-paused-icons.cjs`
			);
			stale++;
			continue;
		}
		const bytes = entry.kind === 'ico' ? packIco(rendered) : rendered[0].png;
		fs.writeFileSync(entry.output, bytes);
		console.log(`[OK] Generated ${relative}.`);
	}
	if (stale > 0) process.exit(1);
	console.log('[OK] Paused tray icons are current.');
}

module.exports = { OUTPUTS, ICO_SIZES, BADGE, badgeSvg, badgeColours };

if (require.main === module)
	main().catch((err) => {
		console.error(`[ERROR] ${err.message}`);
		process.exit(1);
	});
