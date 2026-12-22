// _shared/ui/remap_import/core/parsing.js

/**
 * ==============================================================================
 * MODULE: Remap Import — Parsing
 * DESCRIPTION:
 * Registers the readers, recognizes a source, and judges every remap its
 * reader reports.
 * ==============================================================================
 */

/* global REMAP_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const { KIND, REASON, parseSexp, MODIFIER_OF_KEY } = parts;
	const formats = [];

	/** Registers a source reader: { id, detect(source) -> 0..1, parse(source, ctx) }. */
	function registerFormat(format) {
		if (
			!format ||
			typeof format.id !== 'string' ||
			typeof format.detect !== 'function' ||
			typeof format.parse !== 'function'
		)
			throw new Error('remap import: a format needs id, detect() and parse()');
		if (formats.some((known) => known.id === format.id))
			throw new Error(`remap import: ${format.id} is registered twice`);
		formats.push(Object.freeze(format));
	}

	/** The formats that recognize a source, best first. */
	function detect(source) {
		return formats
			.map((format) => {
				try {
					return { id: format.id, score: format.detect(source) };
				} catch (_) {
					return { id: format.id, score: 0 };
				}
			})
			.filter((candidate) => candidate.score > 0)
			.sort((a, b) => b.score - a.score);
	}

	/**
	 * Reads a source and judges every item.
	 * @param {Object} source - A HOTSTRING_IMPORT source ({ name, files }).
	 * @param {Object} catalog - See judge().
	 * @param {string} [formatId] - The format the user chose.
	 * @returns {{format: ?string, source: string, items: Array<Object>}} The report.
	 */
	function parse(source, catalog, formatId) {
		const id = formatId || (detect(source)[0] || {}).id;
		if (!id) return { format: null, source: source.name, items: [] };
		const format = formats.find((known) => known.id === id);
		if (!format) throw new Error(`remap import: unknown format ${id}`);
		const items = [];
		const add = (item) => items.push(item);
		format.parse(source, { KIND, REASON, add, parseSexp, MODIFIER_OF_KEY });
		return {
			format: id,
			source: source.name,
			items: items.map((item) => parts.judge(item, catalog))
		};
	}

	Object.assign(parts, { formats, registerFormat, detect, parse });
})(REMAP_IMPORT_PARTS);
