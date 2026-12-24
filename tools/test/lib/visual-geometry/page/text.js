// tools/test/lib/visual-geometry/page/text.js

/**
 * ==============================================================================
 * MODULE: Text Fit Rules
 * DESCRIPTION:
 * A word is not cut over two lines (« cut-word »), a text stays inside the box
 * drawn around it with some room to its border (« tight-text »), and a column
 * is wide enough for the text it holds (« narrow-column »). Text clipped by a
 * box, drawn over another text or pushed out of the window is measured by
 * site-reading.cjs, which the gate runs beside these rules.
 *
 * FEATURES & RATIONALE:
 * 1. An address, a path or a code may break anywhere: only a word made of
 *    letters is held whole. A soft hyphen or a hyphen shows its own break.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, limits } = geometry;
	const CODE = 'code, kbd, pre, samp, textarea, [contenteditable="true"]';
	const WORD = /\p{L}{2,}/gu;

	const textNodes = (element) =>
		Array.from(element.childNodes).filter(
			(node) => node.nodeType === Node.TEXT_NODE && node.data.trim()
		);

	const texts = () =>
		model.elements().filter((element) => !model.isDrawing(element) && textNodes(element).length);

	/** Whether the run of characters around a place is an address, a path or a name in code. */
	function isAddress(text, place) {
		const before = /\S*$/.exec(text.slice(0, place))[0];
		const after = /^\S*/.exec(text.slice(place))[0];
		return /[^\s]([/@_\\:]|\.(?=\S)|\p{Ll}\p{Lu})|\{/u.test(before + after);
	}

	/** The first word of a text node drawn over two lines without a hyphen. */
	function cutWord(node) {
		for (const match of node.data.matchAll(WORD)) {
			// Scripts written without spaces break between any two characters.
			if (/[\p{sc=Han}\p{sc=Hiragana}\p{sc=Katakana}\p{sc=Hangul}\p{sc=Thai}]/u.test(match[0]))
				continue;
			if (isAddress(node.data, match.index)) continue;
			const range = document.createRange();
			range.setStart(node, match.index);
			range.setEnd(node, match.index + match[0].length);
			const rects = Array.from(range.getClientRects()).filter((rect) => rect.width > 0);
			const rows = rects.filter((rect, index) => index && rect.top > rects[index - 1].top + 2);
			if (rows.length) return { word: match[0], rects };
		}
		return null;
	}

	geometry.rules['cut-word'] = () =>
		texts()
			.filter((element) => !element.closest(CODE))
			.filter((element) => model.style(element).hyphens !== 'auto')
			.flatMap((element) =>
				textNodes(element)
					.map(cutWord)
					.filter(Boolean)
					.slice(0, 1)
					.map(({ word, rects }) => ({
						element,
						detail: `cuts the word « ${word} » over two lines`,
						boxes: rects.map(({ left, top, right, bottom }) => ({ left, top, right, bottom }))
					}))
			);

	/** The nearest drawn box around a text that shows a border or a fill, itself included. */
	function boxAround(element) {
		for (let node = element; node && node !== document.body; node = node.parentElement) {
			if (!model.inFlow(node) && !model.painted(node)) return null;
			const css = model.style(node);
			if (/auto|scroll|hidden|clip/.test(css.overflowX) && !model.painted(node)) return null;
			if (model.painted(node)) return /auto|scroll/.test(css.overflowX) ? null : node;
		}
		return null;
	}

	geometry.rules['tight-text'] = () =>
		texts().flatMap((element) => {
			// Kept spaces hang past the end of a line, where nobody sees them.
			if (/pre|break-spaces/.test(model.style(element).whiteSpace)) return [];
			const around = boxAround(element);
			if (!around || around.matches('tr, table, mark')) return [];
			const box = model.rect(around);
			const least = limits.TEXT_ROOM_EM * model.em(element);
			const line = model
				.ownLines(element)
				.find(({ left, right }) => left < box.left + least || right > box.right - least);
			if (!line) return [];
			const room = Math.min(line.left - box.left, box.right - line.right);
			// A sign in the middle of its own small button touches nothing.
			if (room >= 0 && model.textOf(element).length <= 2) return [];
			return [
				{
					element,
					detail:
						room < 0
							? `leaves its box « ${model.describe(around)} » by ${geometry.px(-room)}`
							: `is ${geometry.px(room)} from the side of its box « ${model.describe(around)} »`,
					boxes: [line, box]
				}
			];
		});

	/** The text of a block and of the code, links and strong words on its lines. */
	const inlineTexts = (element) =>
		Array.from(element.childNodes).flatMap((node) => {
			if (node.nodeType === Node.TEXT_NODE) return node.data.trim() ? [node] : [];
			if (node.nodeType !== Node.ELEMENT_NODE) return [];
			return /^inline/.test(model.style(node).display) ? inlineTexts(node) : [];
		});

	geometry.rules['narrow-column'] = () =>
		texts()
			.filter((element) => /block|list-item|flex|table-cell/.test(model.style(element).display))
			.filter((element) => !element.closest(CODE))
			// An example of code alone breaks where it can; a sentence is what is read.
			.filter((element) => textNodes(element).some((node) => /\p{L}{2,}/u.test(node.data)))
			.flatMap((element) => {
				// A line shared with names in code holds their characters too.
				const nodes = inlineTexts(element);
				const lines = model.mergeLines(nodes.flatMap(model.textRects));
				const length = nodes.reduce((sum, node) => sum + node.data.trim().length, 0);
				if (lines.length < limits.NARROW_LINES) return [];
				const perLine = length / lines.length;
				if (perLine >= limits.NARROW_CHARACTERS) return [];
				return [
					{
						element,
						detail: `holds ${Math.round(perLine)} characters a line over ${lines.length} lines`,
						boxes: [model.rect(element)]
					}
				];
			});
})(window.__visualGeometry);
