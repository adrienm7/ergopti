// tools/site-seo/lib/share-image.js

/**
 * ==============================================================================
 * MODULE: Share Images
 * DESCRIPTION:
 * Renders one static 1200×630 share image per page at build time, from the
 * page's own title and description, so every link shared on a social network,
 * a chat or an answer engine shows a card that names the page instead of one
 * picture for the whole site.
 *
 * FEATURES & RATIONALE:
 * 1. The image a page needs is the one its `og:image` names under the share
 *    directory; pages with their own image are left alone.
 * 2. The card is an SVG template rasterised by sharp (already a site
 *    dependency through enhanced-img), so no browser runs during the build.
 * 3. Text is wrapped by an estimated glyph width and cut with an ellipsis, so a
 *    long title never runs off the card, nor a description over the address.
 * ==============================================================================
 */

import { escapeHtml } from './html.js';

/** The lines of text a card holds above its address, title and description together. */
const TEXT_LINES = 5;
const DESCRIPTION_LINES = 3;
/** A title stays inside the card even in DejaVu Sans Bold, the widest of its fonts, which a build machine may use. */
const TITLE = Object.freeze({ characters: 26, lines: 3, size: 56 });
/** A card has flat colors: sixteen shades keep its letters smooth for a third of the bytes. */
const PNG = Object.freeze({ palette: true, colours: 16, dither: 0, compressionLevel: 9 });

/**
 * Wraps text into lines of an estimated width.
 * @param {string} text The text.
 * @param {number} maxChars Characters per line.
 * @param {number} maxLines Lines kept; the last one ends with an ellipsis when cut.
 * @returns {string[]} The lines.
 */
export function wrapText(text, maxChars, maxLines) {
	const words = text.replace(/\s+/g, ' ').trim().split(' ');
	const lines = [];
	let line = '';
	for (const word of words) {
		const candidate = line ? `${line} ${word}` : word;
		if (candidate.length <= maxChars || !line) line = candidate;
		else {
			lines.push(line);
			line = word;
		}
	}
	if (line) lines.push(line);
	if (lines.length <= maxLines)
		return lines.map((entry) =>
			entry.length > maxChars ? `${entry.slice(0, maxChars - 1)}…` : entry
		);
	const kept = lines.slice(0, maxLines);
	const last = kept[maxLines - 1];
	kept[maxLines - 1] = `${last.length > maxChars - 1 ? last.slice(0, maxChars - 1) : last}…`;
	return kept;
}

/**
 * The SVG of one share card.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{title: string, description: string, label: string}} card The page title (site
 *   name suffix removed), description and the URL label.
 * @returns {string} The SVG document.
 */
export function shareCardSvg(config, card) {
	const { width, height, background, accent, foreground } = config.share_image;
	const titleLines = wrapText(card.title, TITLE.characters, TITLE.lines);
	const room = Math.min(DESCRIPTION_LINES, TEXT_LINES - titleLines.length);
	const descriptionLines = wrapText(card.description, 62, room);
	const font = "'Noto Sans', 'DejaVu Sans', 'Liberation Sans', Arial, sans-serif";
	const titleY = 200;
	const descriptionY = titleY + titleLines.length * 76 + 30;
	return [
		`<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}">`,
		`<rect width="${width}" height="${height}" fill="${background}"/>`,
		`<rect x="0" y="0" width="16" height="${height}" fill="${accent}"/>`,
		`<text x="80" y="110" font-family="${font}" font-size="34" font-weight="700" fill="${accent}">${escapeHtml(config.site_name)}</text>`,
		...titleLines.map(
			(line, index) =>
				`<text x="80" y="${titleY + index * 76}" font-family="${font}" font-size="${TITLE.size}" font-weight="800" fill="${foreground}">${escapeHtml(line)}</text>`
		),
		...descriptionLines.map(
			(line, index) =>
				`<text x="80" y="${descriptionY + index * 42}" font-family="${font}" font-size="30" fill="${foreground}" fill-opacity="0.78">${escapeHtml(line)}</text>`
		),
		`<text x="80" y="${height - 60}" font-family="${font}" font-size="28" fill="${foreground}" fill-opacity="0.6">${escapeHtml(card.label)}</text>`,
		'</svg>'
	].join('\n');
}

/**
 * The share cards the pages of a build need.
 * @param {Readonly<object>} config The validated configuration.
 * @param {Array<object>} pages Page records.
 * @param {Set<string>} files The output's relative file paths.
 * @returns {Array<{file: string, title: string, description: string, label: string}>}
 *   One card per missing image under the share directory.
 */
export function missingShareCards(config, pages, files) {
	const prefix = `${config.origin}/${config.share_image.directory}/`;
	const cards = new Map();
	for (const page of pages) {
		const image = page.og.image;
		if (!image || !image.startsWith(prefix)) continue;
		const file = `${config.share_image.directory}/${image.slice(prefix.length)}`;
		if (files.has(file) || cards.has(file)) continue;
		if (!/^[a-z0-9-]+\.png$/.test(image.slice(prefix.length)))
			throw new Error(`site-seo share image: invalid name ${image}`);
		const title = (page.og.title ?? page.title ?? '').replace(
			new RegExp(`\\s*[—|–-]\\s*${config.site_name}$`),
			''
		);
		if (!title) throw new Error(`site-seo share image: ${page.path} has no title for its card`);
		cards.set(file, {
			file,
			title,
			description: page.og.description ?? page.description ?? '',
			label: `${new URL(config.origin).host}${page.path === '/' ? '' : page.path}`
		});
	}
	return [...cards.values()];
}

/**
 * Rasterises a card to PNG.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{title: string, description: string, label: string}} card The card.
 * @returns {Promise<Buffer>} The PNG bytes.
 */
export async function renderShareCard(config, card) {
	const { default: sharp } = await import('sharp');
	return sharp(Buffer.from(shareCardSvg(config, card)))
		.png(PNG)
		.toBuffer();
}
