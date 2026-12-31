/**
 * ==============================================================================
 * MODULE: iOS App Icon
 * DESCRIPTION:
 * Draws the icon of the app from the logo every system shows, as the catalog
 * Xcode reads. One picture serves every size: Xcode makes the smaller ones.
 *
 * FEATURES & RATIONALE:
 * 1. The square goes to its edges and nothing shows through: iOS cuts the corners
 *    itself, and Apple refuses an icon with transparency.
 * ==============================================================================
 */

import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import sharp from 'sharp';
import repoPaths from '#paths';

const { LOGO } = createRequire(import.meta.url)(repoPaths.abs('tools.lib', 'app-logo.cjs'));
/** The name project.yml gives Xcode, and the one the app then says it has. */
export const ICON = 'AppIcon';
/** The one size Xcode asks for, in pixels. */
export const ICON_SIZE = 1024; // system-api: Xcode's asset catalog
/** Pixels per inch at which a unit of an SVG is a pixel. */
const SVG_DENSITY = 72; // system-api: the density librsvg draws at

/**
 * Writes the catalog that holds the icon.
 * @param {string} catalog Its folder, named .xcassets.
 * @returns {Promise<string>} The picture it wrote.
 */
export async function writeIcon(catalog) {
	const folder = path.join(catalog, `${ICON}.appiconset`);
	fs.mkdirSync(folder, { recursive: true });
	const write = (place, content) =>
		fs.writeFileSync(
			path.join(place, 'Contents.json'),
			`${JSON.stringify({ ...content, info: { author: 'xcode', version: 1 } }, null, '\t')}\n`
		);
	write(catalog, {});
	const size = `${ICON_SIZE}x${ICON_SIZE}`;
	const filename = 'icon.png';
	write(folder, { images: [{ filename, idiom: 'universal', platform: 'ios', size }] });

	const { width } = await sharp(LOGO).metadata();
	const picture = path.join(folder, filename);
	// Drawn at its final size, not enlarged from the small one of the file.
	await sharp(LOGO, { density: (SVG_DENSITY * ICON_SIZE) / width })
		.resize(ICON_SIZE, ICON_SIZE)
		// Only the seams between two shapes let anything through, and they hold the color of both.
		.removeAlpha()
		.png()
		.toFile(picture);
	return picture;
}
