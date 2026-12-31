// apps/ergoptia/src/android/tools/store-pictures.cjs

/**
 * ==============================================================================
 * MODULE: Pictures Of The Store Page
 * DESCRIPTION:
 * Draws what Google Play asks beside the texts: eight pictures of the phone, an icon
 * and a banner, for each language, in out/store. Each picture of the phone is one of
 * the website's (make-pictures.cjs), which shows the real keyboard and is checked
 * against what it says; only the words above it are added here.
 *
 * USAGE:  node {tools.build}/mobile/android.cjs store
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
const repoPaths = require('#paths');
const { manifest } = require('#products');

const OUT = repoPaths.abs('ergoptia.android', 'out', 'store');
const { LOGO } = require(repoPaths.abs('tools.lib', 'app-logo.cjs'));
const FONT = {
	font: 'Atkinson Hyperlegible',
	fontfile: repoPaths.abs(
		'lab.ui',
		'fonts/atkinson-hyperlegible/atkinson-hyperlegible-latin-400-normal.ttf'
	)
};
/** What Google Play asks, in pixels: https://support.google.com/googleplay/android-developer/answer/9866151 */
const PHONE = { width: 1080, height: 1920 };
const BANNER = { width: 1024, height: 500 };
const ICON = 512;
const MARGIN = 60;
/** A color from its hue in degrees, its saturation and its lightness, in hundredths, as pango reads it. */
function color(hue, saturation, lightness) {
	const reach = (saturation * Math.min(lightness, 100 - lightness)) / 100;
	const part = (shift) => {
		const at = (shift + hue / 30) % 12;
		const value = lightness - reach * Math.max(-1, Math.min(at - 3, 9 - at, 1));
		return Math.round((value / 100) * 255)
			.toString(16)
			.padStart(2, '0');
	};
	return `#${part(0)}${part(8)}${part(4)}`;
}
/** The hue of the first theme of the keyboard, then that of its accent. */
const [[HUE, ACCENT]] = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('packages', 'features', 'touch-keyboard', 'catalog', 'common', 'look.json'),
		'utf8'
	)
).hues;
const LOOKS = {
	light: {
		...{ back: color(HUE, 35, 86), ink: color(HUE, 60, 10) },
		...{ card: color(HUE, 0, 100), mark: color(ACCENT, 75, 40) }
	},
	dark: {
		...{ back: color(HUE, 60, 13), ink: color(HUE, 0, 100) },
		...{ card: color(HUE, 40, 24), mark: color(ACCENT, 90, 72) }
	}
};
const PNG = { palette: true, colours: 256, effort: 10, compressionLevel: 9 };

const { pictures, banner } = JSON.parse(
	fs.readFileSync(repoPaths.abs('ergoptia.android', 'data', 'store-pictures.json'), 'utf8')
);
const LANGUAGES = Object.keys(banner);

/** Words in one color, on as many lines as the width asks. */
const words = (text, { width, points, ink, align = 'centre' }) =>
	sharp({
		text: {
			...FONT,
			text: `<span foreground="${ink}" size="${points}pt">${text}</span>`,
			...{ width, align, rgba: true, dpi: 72 }
		}
	})
		.png()
		.toBuffer({ resolveWithObject: true });

const canvas = ({ width, height }, background) =>
	sharp({ create: { width, height, channels: 3, background } });

/** The field of an application, with what is already written in it and the cursor. */
async function field(text, { card, ink, mark }) {
	const width = PHONE.width - 2 * MARGIN;
	const said = await words(text, { width, points: 60, ink, align: 'left' });
	const height = said.info.height + MARGIN;
	const cursor = MARGIN / 2 + said.info.width + 8;
	const box = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}">
<rect width="${width}" height="${height}" rx="${MARGIN / 2}" fill="${card}"/>
<rect x="${cursor}" y="${MARGIN / 2}" width="5" height="${said.info.height}" fill="${mark}"/>
</svg>`;
	return sharp(Buffer.from(box))
		.composite([{ input: said.data, left: MARGIN / 2, top: MARGIN / 2 }])
		.png()
		.toBuffer();
}

/** One picture of the phone under its words, at the bottom of the screen as a keyboard stands. */
async function phone({ scene, look, written, ...said }, language) {
	const colors = LOOKS[look];
	const width = PHONE.width - 2 * MARGIN;
	const title = await words(said[language], { width, points: 76, ink: colors.ink });
	const top = 3 * MARGIN + title.info.height;
	const shown = await sharp(repoPaths.abs('site_img', 'phone', `${scene}-${look}.png`))
		.resize({ width: PHONE.width, height: PHONE.height - top, fit: 'inside' })
		.png()
		.toBuffer({ resolveWithObject: true });
	const low = PHONE.height - shown.info.height;
	const centered = (info) => Math.round((PHONE.width - info.width) / 2);
	const layers = [
		{ input: title.data, left: centered(title.info), top: 2 * MARGIN },
		{ input: shown.data, left: centered(shown.info), top: low }
	];
	if (written) {
		const input = await field(written, colors);
		const { height } = await sharp(input).metadata();
		layers.push({ input, left: MARGIN, top: low - height - MARGIN });
	}
	return canvas(PHONE, colors.back).composite(layers).png(PNG).toBuffer();
}

/** The banner: the logo, the name of the app and one sentence. */
async function wide(language) {
	const side = BANNER.height - 4 * MARGIN;
	const { back, ink } = LOOKS.dark;
	const left = 3 * MARGIN + side;
	const width = BANNER.width - left - MARGIN;
	const name = await words(manifest.products.app.current.display, {
		...{ width, points: 84, ink, align: 'left' }
	});
	const line = await words(banner[language], { width, points: 38, ink, align: 'left' });
	const height = name.info.height + MARGIN / 2 + line.info.height;
	const top = Math.round((BANNER.height - height) / 2);
	return canvas(BANNER, back)
		.composite([
			{
				input: await sharp(LOGO).resize(side, side).png().toBuffer(),
				...{ left: MARGIN * 1.5, top: 2 * MARGIN }
			},
			{ input: name.data, left, top },
			{ input: line.data, left, top: Math.round(top + name.info.height + MARGIN / 2) }
		])
		.removeAlpha()
		.png()
		.toBuffer();
}

async function main() {
	const icon = await sharp(LOGO).resize(ICON, ICON).png().toBuffer();
	for (const language of LANGUAGES) {
		const folder = path.join(OUT, language);
		fs.mkdirSync(folder, { recursive: true });
		fs.writeFileSync(path.join(folder, 'icon.png'), icon);
		fs.writeFileSync(path.join(folder, 'banner.png'), await wide(language));
		for (const [index, picture] of pictures.entries())
			fs.writeFileSync(path.join(folder, `phone-${index + 1}.png`), await phone(picture, language));
	}
	console.log(`${pictures.length} pictures, an icon and a banner in ${LANGUAGES.length} languages`);
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

module.exports = Object.freeze({ BANNER, ICON, LANGUAGES, PHONE, phone, pictures, wide });
