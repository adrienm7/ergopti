// _shared/ui/hotstring_import/core/registry.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Registries
 * DESCRIPTION:
 * The readers and the placeholder syntaxes the adapters register, and the
 * catalogue row of each source tool.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const formats = [];
	const syntaxes = new Map();

	/**
	 * The catalogue row of a source tool.
	 * @param {string} id - The tool id.
	 * @returns {Object|undefined} The row of import_sources.json.
	 */
	function catalogueEntry(id) {
		return parts.deps.sources().sources.find((row) => row.id === id);
	}

	/**
	 * Registers a source reader.
	 * @param {Object} format - { id, detect(source) -> 0..1, parse(source, ctx) }.
	 * @returns {Object} The format.
	 */
	function registerFormat(format) {
		if (!format || typeof format.id !== 'string' || !format.id)
			throw new Error('hotstring import: a format needs an id');
		if (typeof format.detect !== 'function' || typeof format.parse !== 'function')
			throw new Error(`hotstring import: format ${format.id} needs detect() and parse()`);
		if (formats.some((known) => known.id === format.id))
			throw new Error(`hotstring import: format ${format.id} is registered twice`);
		if (!catalogueEntry(format.id))
			throw new Error(`hotstring import: format ${format.id} is not in import_sources.json`);
		formats.push(Object.freeze(format));
		return format;
	}

	/**
	 * Registers a placeholder syntax several tools share (adapters/_*.js), such
	 * as TextExpander's % macros, read by aText and Breevy too.
	 * @param {string} id - The syntax id.
	 * @param {function(string, Object): Object} translator - (body, ctx) -> translate() result.
	 */
	function registerSyntax(id, translator) {
		if (syntaxes.has(id)) throw new Error(`hotstring import: syntax ${id} is registered twice`);
		syntaxes.set(id, translator);
	}

	Object.assign(parts, { formats, syntaxes, catalogueEntry, registerFormat, registerSyntax });
})(HOTSTRING_IMPORT_PARTS);
