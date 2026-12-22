// _shared/ui/hotstring_import/core/parsing.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Parsing
 * DESCRIPTION:
 * Recognizes a source and reads it with the chosen reader, or with the best
 * detected one.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * Ranks the formats that recognize a source, best first.
	 * @param {Object} source - The source.
	 * @returns {Array<{id: string, score: number}>} The candidates.
	 */
	function detect(source) {
		const candidates = [];
		for (const format of parts.formats) {
			let score = 0;
			try {
				score = format.detect(source, parts.context());
			} catch (_) {
				score = 0;
			}
			if (score > 0) candidates.push({ id: format.id, score });
		}
		return candidates.sort((a, b) => b.score - a.score);
	}

	/**
	 * Reads a source with the chosen format, or with the best detected one.
	 * @param {Object} source - The source.
	 * @param {string} [formatId] - The format the user picked.
	 * @returns {Object} { format, source, items, skipped, warnings } or { format: null, diagnostic }.
	 */
	function parse(source, formatId) {
		const id = formatId || (detect(source)[0] || {}).id;
		if (!id) return { format: null, source: source.name, diagnostic: parts.diagnose(source) };
		const format = parts.formats.find((known) => known.id === id);
		if (!format) throw new Error(`hotstring import: unknown format ${id}`);
		const collect = parts.collector(source, id);
		for (const file of source.files)
			if (file.replaced) collect.warn(parts.WARN.ENCODING_REPLACED, file.path);
		format.parse(source, parts.context(), collect);
		return collect.result;
	}

	Object.assign(parts, { detect, parse });
})(HOTSTRING_IMPORT_PARTS);
