// packages/layout/keyviz/src/web/exporter.js

/**
 * ==============================================================================
 * MODULE: Board Export
 * DESCRIPTION:
 * Turns the board a page shows into a standalone SVG file or a PNG image, as
 * it looks: the colours, sizes and fonts the page's stylesheets give it are
 * copied onto the copy, so the file needs no stylesheet.
 *
 * FEATURES & RATIONALE:
 * 1. Computed styles, not the stylesheet: the page's theme, its own colour
 *    classes (a frequency scale) and the accessibility settings all end up in
 *    the file without this package knowing them.
 * 2. The PNG is the same SVG drawn on a canvas at twice its size, so both
 *    files show one drawing.
 * 3. Browser only: it needs the live DOM's computed styles.
 * ==============================================================================
 */

const SVG_NS = 'http://www.w3.org/2000/svg';

// The properties that decide how a board element looks.
const PROPERTIES = Object.freeze([
	'fill',
	'fill-opacity',
	'stroke',
	'stroke-width',
	'stroke-dasharray',
	'stroke-opacity',
	'opacity',
	'font-family',
	'font-size',
	'font-weight',
	'paint-order',
	'filter'
]);

// Interaction state the file must not keep: focus, tab stops, roles.
const DROPPED = Object.freeze(['tabindex', 'role', 'aria-pressed', 'aria-describedby']);

/**
 * A standalone copy of a board's SVG, every element carrying its computed look.
 * @param {SVGSVGElement} svg - The live board.
 * @param {{background?: string}} [options] - A colour painted under the keys.
 * @returns {string} The SVG file's text.
 */
export function boardSvgText(svg, options = {}) {
	const copy = svg.cloneNode(true);
	const live = [svg, ...svg.querySelectorAll('*')];
	const copied = [copy, ...copy.querySelectorAll('*')];
	live.forEach((element, index) => {
		const target = copied[index];
		const computed = getComputedStyle(element);
		const style = PROPERTIES.map((name) => `${name}:${computed.getPropertyValue(name)}`).join(';');
		target.setAttribute('style', style);
		for (const name of DROPPED) target.removeAttribute(name);
		target.removeAttribute('class');
	});
	const [x, y, width, height] = copy.getAttribute('viewBox').split(/\s+/).map(Number);
	copy.setAttribute('xmlns', SVG_NS);
	copy.setAttribute('width', String(width));
	copy.setAttribute('height', String(height));
	if (options.background) {
		const rect = document.createElementNS(SVG_NS, 'rect');
		for (const [name, value] of Object.entries({ x, y, width, height, fill: options.background }))
			rect.setAttribute(name, String(value));
		copy.insertBefore(rect, copy.firstChild);
	}
	return new XMLSerializer().serializeToString(copy);
}

/**
 * The board as a PNG image, twice its drawn size.
 * @param {string} svgText - From boardSvgText.
 * @returns {Promise<Blob>} The PNG.
 * @throws {Error} When the browser cannot draw the SVG.
 */
export function boardPngBlob(svgText) {
	const url = URL.createObjectURL(new Blob([svgText], { type: 'image/svg+xml' }));
	return new Promise((resolve, reject) => {
		const image = new Image();
		image.onload = () => {
			const canvas = document.createElement('canvas');
			canvas.width = image.naturalWidth * 2;
			canvas.height = image.naturalHeight * 2;
			const context = canvas.getContext('2d');
			context.scale(2, 2);
			context.drawImage(image, 0, 0);
			URL.revokeObjectURL(url);
			canvas.toBlob((blob) => {
				if (blob) resolve(blob);
				else reject(new Error('keyviz: the browser could not encode the PNG'));
			}, 'image/png');
		};
		image.onerror = () => {
			URL.revokeObjectURL(url);
			reject(new Error('keyviz: the browser could not draw the board SVG'));
		};
		image.src = url;
	});
}

/**
 * Offers a file to download.
 * @param {Blob} blob - Its content.
 * @param {string} name - Its file name.
 */
export function download(blob, name) {
	const url = URL.createObjectURL(blob);
	const link = document.createElement('a');
	link.href = url;
	link.download = name;
	document.body.append(link);
	link.click();
	link.remove();
	setTimeout(() => URL.revokeObjectURL(url), 0);
}

/**
 * A file name from a layout name: letters, digits and dashes.
 * @param {string} name
 * @returns {string}
 */
export function fileStem(name) {
	const stem = name
		.normalize('NFKD')
		.replace(/[̀-ͯ]/g, '')
		.replace(/[^\p{L}\p{N}]+/gu, '-')
		.replace(/^-+|-+$/g, '')
		.toLowerCase();
	return stem === '' ? 'keyboard' : stem;
}
