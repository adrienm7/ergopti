// tools/social-preview/misfits.js

/**
 * ==============================================================================
 * MODULE: Social Preview Misfits
 * DESCRIPTION:
 * Runs in the page of the social preview and names each word that is cut,
 * leaves its card or touches another, and each card out of its place. The
 * board behind them is cut and covered on purpose, so it is not measured.
 *
 * FEATURES & RATIONALE:
 * 1. Words are measured by the ink of their letters: the line boxes of the
 *    tight title overlap their neighbors where no ink does.
 * 2. A classic script, added by render.cjs: the page itself stays the picture
 *    and nothing else.
 * ==============================================================================
 */

var SocialPreviewMisfits = (function () {
	'use strict';

	/** Half a pixel is under what a reader sees and what a browser rounds. */
	const TOLERANCE = 0.5;

	/** How far apart two parts of one grid may be measured. */
	const GRID = 0.1;

	/** The free edge under the last line, as a share of the picture's height. */
	const FOOTER_MARGIN = 0.02;

	/** Letters are measured at this size, where a canvas's whole pixels are exact enough. */
	const MEASURED_PX = 1000;

	const pen = document.createElement('canvas').getContext('2d');

	/** The ink of a text drawn on one line box of its element. */
	function inkOf(words, element, line) {
		const { fontStyle, fontWeight, fontSize, fontFamily } = getComputedStyle(element);
		pen.font = `${fontStyle} ${fontWeight} ${fontSize} ${fontFamily}`;
		// The browser draws a line of text on a whole pixel.
		const baseline = Math.round(line.top + pen.measureText(words).fontBoundingBoxAscent);
		pen.font = `${fontStyle} ${fontWeight} ${MEASURED_PX}px ${fontFamily}`;
		const ink = pen.measureText(words);
		const scale = parseFloat(fontSize) / MEASURED_PX;
		return {
			left: line.left,
			right: line.right,
			top: baseline - ink.actualBoundingBoxAscent * scale,
			bottom: baseline + ink.actualBoundingBoxDescent * scale
		};
	}

	/** Every line of words, by its ink; the title's words may lean on each other. */
	function wordBoxes(root) {
		const boxes = [];
		const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
		for (let node = walker.nextNode(); node; node = walker.nextNode()) {
			// The glow is the title's words again, blurred.
			if (node.parentElement.closest('[aria-hidden]')) continue;
			const range = document.createRange();
			range.selectNodeContents(node);
			const lines = [...range.getClientRects()];
			for (const line of lines)
				boxes.push({
					name: `« ${node.data} »`,
					card: node.parentElement.closest('.card'),
					sentence: node.parentElement.closest('h1'),
					lines: lines.length,
					...inkOf(node.data, node.parentElement, line)
				});
		}
		return boxes;
	}

	/** Every line drawing and the logo. */
	function pictureBoxes(root) {
		return [...root.querySelectorAll('svg, img')].map((picture) => {
			const { left, right, top, bottom } = picture.getBoundingClientRect();
			const near = picture.closest('p, li, h2')?.textContent.trim() ?? picture.classList.value;
			return {
				name: `the picture beside « ${near} »`,
				card: picture.closest('.card'),
				lines: 1,
				...{ left, right, top, bottom }
			};
		});
	}

	function within(box, area) {
		return (
			box.left >= area.left - TOLERANCE &&
			box.right <= area.right + TOLERANCE &&
			box.top >= area.top - TOLERANCE &&
			box.bottom <= area.bottom + TOLERANCE
		);
	}

	function overlap(a, b) {
		return (
			Math.min(a.right, b.right) - Math.max(a.left, b.left) > TOLERANCE &&
			Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > TOLERANCE
		);
	}

	/** The space a card leaves inside its padding. */
	function insideOf(card) {
		const frame = card.getBoundingClientRect();
		const style = getComputedStyle(card);
		return {
			left: frame.left + parseFloat(style.paddingLeft),
			right: frame.right - parseFloat(style.paddingRight),
			top: frame.top + parseFloat(style.paddingTop),
			bottom: frame.bottom - parseFloat(style.paddingBottom)
		};
	}

	function pictureArea(margin) {
		return {
			left: margin * innerWidth,
			top: margin * innerHeight,
			right: (1 - margin) * innerWidth,
			bottom: (1 - margin) * innerHeight
		};
	}

	function wrongBoxes(boxes, margin) {
		const area = pictureArea(margin);
		return boxes.flatMap((box, index) => [
			...(box.lines > 1 ? [`${box.name} is broken over ${box.lines} lines`] : []),
			...(within(box, area) ? [] : [`${box.name} is too near an edge`]),
			...(box.card && !within(box, insideOf(box.card)) ? [`${box.name} leaves its card`] : []),
			...boxes
				.slice(index + 1)
				.filter(
					(other) => overlap(box, other) && !(box.sentence && box.sentence === other.sentence)
				)
				.map((other) => `${box.name} and ${other.name} overlap`)
		]);
	}

	function wrongCards(boxes, margin) {
		const title = document.querySelector('h1').getBoundingClientRect();
		const words = boxes.filter((box) => !box.card && box.top > title.top);
		const lowest = Math.max(...words.map(({ bottom }) => bottom));
		return [...document.querySelectorAll('.card')].flatMap((card) => {
			const box = card.getBoundingClientRect();
			return [
				...(within(box, pictureArea(margin)) ? [] : ['a card is too near an edge']),
				...(box.top < lowest ? ['a card covers the title'] : [])
			];
		});
	}

	/** On the small keyboard, the two hands stand a little apart. */
	function wrongKeyboard() {
		const boxes = [...document.querySelectorAll('.small-key')].map((key) =>
			key.getBoundingClientRect()
		);
		const gaps = boxes
			.slice(1)
			.map((box, index) => ({
				row: box.top === boxes[index].top,
				gap: box.left - boxes[index].right
			}))
			.filter(({ row }) => row)
			.map(({ gap }) => gap);
		const rows = new Set(boxes.map(({ top }) => top)).size;
		const narrow = Math.min(...gaps);
		return gaps.filter((gap) => gap > narrow + TOLERANCE).length === rows
			? []
			: ['the two hands of the small keyboard are not set apart'];
	}

	/** The line under the cards touches neither them nor the picture's edge. */
	function wrongFooter() {
		const line = document.querySelector('.footer').getBoundingClientRect();
		const cards = [...document.querySelectorAll('.card')].map((card) =>
			card.getBoundingClientRect()
		);
		return line.top >= Math.max(...cards.map(({ bottom }) => bottom)) &&
			line.bottom <= (1 - FOOTER_MARGIN) * innerHeight
			? []
			: ['the line under the cards is out of its place'];
	}

	/** The parts that must stand at one height, and be one size, in every card. */
	const SHARED = ['.promise', '.demo', '.groups', 'h3', 'li', 'li span'];

	/** The cards share one grid: the same divider, headings, rows and size of text. */
	function wrongGrid() {
		const cards = [...document.querySelectorAll('.card')];
		return SHARED.flatMap((part) => {
			const places = cards.map((card) => {
				const element = card.querySelector(part);
				const { top, height } = element.getBoundingClientRect();
				return [top, height, parseFloat(getComputedStyle(element).fontSize)];
			});
			const apart = (at) => {
				const values = places.map((place) => place[at]);
				return Math.max(...values) - Math.min(...values) > GRID;
			};
			// The groups end with their own last line: only their divider is shared.
			const compared = part === '.groups' ? [0] : [0, 1];
			return [...compared, ...(part.startsWith('li') || part === 'h3' ? [2] : [])].some(apart)
				? [`« ${part} » is not the same in the three cards`]
				: [];
		});
	}

	/**
	 * What does not fit on the page shown.
	 * @param {number} margin - The free edge, as a share of the picture's width and height.
	 * @returns {string[]} One sentence per misfit, none when all of it fits.
	 */
	function find(margin) {
		const text = document.querySelector('.text');
		const boxes = [...wordBoxes(text), ...pictureBoxes(text)];
		return [
			...new Set([
				...wrongBoxes(boxes, margin),
				...wrongCards(boxes, margin),
				...wrongKeyboard(),
				...wrongFooter(),
				...wrongGrid()
			])
		];
	}

	return { find };
})();
