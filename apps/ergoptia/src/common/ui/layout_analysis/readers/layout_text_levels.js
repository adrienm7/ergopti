// packages/analysis/analyzer/src/common/readers/layout_text_levels.js

/**
 * ==============================================================================
 * MODULE: Text Levels of a Layout Source
 * DESCRIPTION:
 * Reads the four levels of text of any Ergopti source, and says what of the
 * source they leave out. A phone keyboard has those four levels alone, so the
 * phone page of the Lab opens a source through this file; a page loads it
 * after layout_formats.js.
 * ==============================================================================
 */

/* global LAYOUT_FORMATS */
// eslint-disable-next-line no-unused-vars
var LAYOUT_TEXT_LEVELS = (function () {
	'use strict';

	const { TEXT_LEVEL_SELECTORS, mappingCell, sourceDeadKeys, sourceCommands } = LAYOUT_FORMATS;

	/** The combinations a layer answers, « alt_right » as « alt »: a source for macOS says one, toSource the other. */
	function selectorsOf(layer) {
		const plain = (ids) => (ids || []).map((id) => (id === 'alt_right' ? 'alt' : id));
		return [layer, ...(layer.alternatives || [])].map((selector) => ({
			required: plain(selector.required),
			optional: plain(selector.optional)
		}));
	}

	/** Whether a layer is the one these held modifiers reach, whatever Caps Lock does. */
	function answers(layer, held) {
		return selectorsOf(layer).some(
			({ required, optional }) =>
				required.every((id) => held.includes(id)) &&
				held.every((id) => required.includes(id) || optional.includes(id))
		);
	}

	/**
	 * Reads the four text levels of any Ergopti source into the library shape,
	 * key by key as the source writes them: toSource's reverse for a layout
	 * without levels of its own, and what a phone keyboard keeps of the others.
	 * Unlike the compiled .keylayout, a level the source leaves empty stays
	 * empty, and a key no Mac has (a thumb key) keeps its characters.
	 * @param {object} doc - A structured source.
	 * @returns {object} The layout: {id, name, rows, dead, command}.
	 */
	function fromTextLevels(doc) {
		const rows = {};
		TEXT_LEVEL_SELECTORS.forEach((selector, level) => {
			const held = selector === '' ? [] : selector.split('+');
			const layer = (doc.layers || []).find((candidate) => answers(candidate, held));
			for (const [code, mapping] of Object.entries((layer && layer.keys) || {})) {
				const cell = mappingCell(mapping);
				if (cell === null) continue;
				rows[code] = rows[code] || Array(TEXT_LEVEL_SELECTORS.length).fill(null);
				rows[code][level] = cell;
			}
		});
		return {
			id: doc.layout.id,
			name: doc.layout.name || doc.layout.id,
			rows,
			dead: sourceDeadKeys(doc),
			command: sourceCommands(doc, rows)
		};
	}

	/**
	 * What fromTextLevels leaves out of a source: a layer no text level reaches,
	 * and on the others each key that types no character of its own (a magic or
	 * repeat key, an action, another key). The shortcut letters are no loss: a
	 * level of text has no place for them.
	 * @param {object} doc - A structured source.
	 * @returns {{what: string, detail: string}[]} The losses, as the readers write them.
	 */
	function textLevelLosses(doc) {
		const unmapped = new Map();
		const lose = (what, detail) => unmapped.set(`${what} ${detail}`, { what, detail });
		const levels = TEXT_LEVEL_SELECTORS.map((selector) =>
			selector === '' ? [] : selector.split('+')
		);
		for (const layer of doc.layers || []) {
			const keys = Object.entries(layer.keys);
			const shortcuts = layer.required.length === 1 && layer.required[0] === 'meta';
			if (shortcuts || keys.length === 0) continue;
			if (!levels.some((held) => answers(layer, held))) {
				lose('layer', layer.id);
				continue;
			}
			for (const [code, mapping] of keys) {
				if (typeof mapping.magic === 'string' || typeof mapping.repeat === 'number')
					lose('rule', code);
				else if (mapping.action !== undefined || mapping.key !== undefined) lose('special', code);
			}
		}
		return Array.from(unmapped.values());
	}

	return Object.freeze({ fromTextLevels, textLevelLosses });
})();
