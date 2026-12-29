// _shared/ui/hotstring_editor/space_marks.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Visible Non-Breaking Spaces
 * DESCRIPTION:
 * A non-breaking space looks like a space, so a French « : » or « » » typed
 * with one, or a pasted text carrying one, could not be told apart from a
 * plain space in the list or the form. The editor now marks each one: « ␣ »
 * for a non-breaking space (U+00A0) and « ˽ » for a narrow one (U+202F), each
 * named on hover and for assistive technology.
 *
 * FEATURES & RATIONALE:
 * 1. The character stays in the page: the mark holds it (drawn at no width)
 *    and shows its glyph beside it, so the text the form saves and a copy from
 *    the list keep the exact character.
 * 2. In the output field a mark is one uneditable unit, like a key chip:
 *    Backspace removes the space, typing beside it never lands inside it.
 * 3. A final line break is followed by a filler BR: without it the browser
 *    puts the next typed text before the break.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var SPACE_MARKS = (function () {
	'use strict';

	const KINDS = Object.freeze({
		'\u00A0': { glyph: '␣', key: 'editor.hotstrings.space_nbsp' },
		'\u202F': { glyph: '˽', key: 'editor.hotstrings.space_narrow_nbsp' }
	});
	const SPACES = /[\u00A0\u202F]/g;

	/**
	 * Marks the spaces of an already escaped HTML text.
	 * @param {string} html - Escaped text (no markup inside is touched: the
	 *   spaces never occur in a tag the escaper writes).
	 * @returns {string} The HTML with each space marked.
	 */
	function html(htmlText) {
		return htmlText.replace(SPACES, (c) => {
			const kind = KINDS[c];
			return (
				'<mark class="ws" data-glyph="' +
				kind.glyph +
				'" title="' +
				escapeHtml(_t(kind.key)) +
				'">' +
				c +
				'</mark>'
			);
		});
	}

	/**
	 * Splits a text into text nodes and marked spaces for the output field.
	 * @param {string} text - Plain text.
	 * @returns {Node[]} The nodes, in order.
	 */
	function nodes(text) {
		const out = [];
		let last = 0;
		text.replace(SPACES, (c, at) => {
			if (at > last) out.push(document.createTextNode(text.slice(last, at)));
			const mark = document.createElement('mark');
			mark.className = 'ws';
			mark.contentEditable = 'false';
			mark.dataset.glyph = KINDS[c].glyph;
			mark.title = _t(KINDS[c].key);
			mark.textContent = c;
			out.push(mark);
			last = at + c.length;
			return c;
		});
		if (last < text.length) out.push(document.createTextNode(text.slice(last)));
		return out;
	}

	/**
	 * A browser draws no line after a last BR and puts the next typed text before
	 * it, so a filler BR holds that line open. The field never saves it.
	 * @param {HTMLElement} field - The output field.
	 * @returns {HTMLElement} The same field.
	 */
	function holdFinalBreak(field) {
		const last = Array.from(field.childNodes)
			.filter((n) => n.nodeType !== 3 || n.textContent !== '')
			.pop();
		if (last && last.nodeType === 1 && last.dataset.enter) {
			const filler = document.createElement('br');
			filler.dataset.filler = 'true';
			field.appendChild(filler);
		}
		return field;
	}

	return Object.freeze({ html, nodes, holdFinalBreak });
})();
