// _shared/ui/hotstring_template_transform.js

/**
 * ==============================================================================
 * MODULE: Hotstring Template Transformations
 * DESCRIPTION:
 * The « Transform text » group of the hotstrings editor: a function of the
 * template language (`|upper`, `|trim`...) is added to the variable the caret is
 * in, so a user never has to know where the bar goes. It finds that variable in
 * the text, says what the function would give on sample values, and answers the
 * new text of the variable with the part to fill in.
 *
 * FEATURES & RATIONALE:
 * 1. The engine decides: a function is offered on a tag only when the parser
 *    accepts it there, so `{key:enter}` or `{if ...}` never takes one.
 * 2. Functions add up in the order they are chosen, after those already there.
 * 3. No DOM: the page renders, the Node tests check.
 *
 * ==============================================================================
 */

'use strict';

// eslint-disable-next-line no-unused-vars
var HOTSTRING_TEMPLATE_TRANSFORM;
{
	/** The index after the tag opened at `start`, or -1 when it is not closed. */
	function endOfTag(text, start) {
		let depth = 0;
		for (let at = start; at < text.length; at++) {
			if (text[at] === '\\') at++;
			else if (text[at] === '{') depth++;
			else if (text[at] === '}' && --depth === 0) return at + 1;
		}
		return -1;
	}

	/**
	 * The tag a caret is in or right after.
	 * @param {string} text A template.
	 * @param {number} offset The caret, in UTF-16 units.
	 * @returns {?{from: number, to: number, text: string}}
	 */
	function tagAt(text, offset) {
		let at = 0;
		while (at < text.length && at < offset) {
			const doubled = text[at] === text[at + 1];
			if ((text[at] === '{' || text[at] === '}') && doubled) at += 2;
			else if (text[at] !== '{') at++;
			else {
				const to = endOfTag(text, at);
				if (to < 0) return null;
				if (offset <= to) return { from: at, to, text: text.slice(at, to) };
				at = to;
			}
		}
		return null;
	}

	/**
	 * @param {object} engine A template engine (HOTSTRING_TEMPLATE.create).
	 * @param {object} model The picker model over the same registry, whose sample
	 *   values the previews use.
	 */
	function create(engine, model) {
		/**
		 * The variable at the caret with one more function, or null when there is no
		 * variable there or it takes none.
		 * @param {string} text A template.
		 * @param {number} offset The caret.
		 * @param {object} filter A filter of the registry.
		 * @param {string} os The host system.
		 * @returns {?{from: number, to: number, text: string, select: number[]}} `select`
		 *   is the range to fill in, or the end, relative to the new tag.
		 */
		function add(text, offset, filter, os) {
			const tag = tagAt(text, offset);
			if (!tag) return null;
			const head = tag.text.slice(0, -1);
			const changed = head + filter.insert + '}';
			if (!engine.compile(changed, { os }).ok) return null;
			const placeholder = filter.select ? filter.insert.indexOf(filter.select) : -1;
			const start = placeholder < 0 ? changed.length : head.length + placeholder;
			const end = placeholder < 0 ? start : start + filter.select.length;
			return { from: tag.from, to: tag.to, text: changed, select: [start, end] };
		}

		/**
		 * What the function gives on the variable at the caret, with sample values.
		 * @returns {?{before: string, after: string}} null when there is nothing to show.
		 */
		function sample(text, offset, filter, os) {
			const added = add(text, offset, filter, os);
			if (!added) return null;
			const before = model.previewOf(tagAt(text, offset).text, os);
			const after = model.previewOf(added.text, os);
			return before.ok && after.ok ? { before: before.text, after: after.text } : null;
		}

		return Object.freeze({ add, sample });
	}

	HOTSTRING_TEMPLATE_TRANSFORM = Object.freeze({ create, tagAt });
}

// Node (tests) reads the module through a vm context or require().
if (typeof module !== 'undefined' && module.exports) module.exports = HOTSTRING_TEMPLATE_TRANSFORM;
