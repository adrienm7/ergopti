// _shared/ui/hotstring_import/readers/plist.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Property Lists
 * DESCRIPTION:
 * Parses an XML property list, the format of the macOS exports, into plain
 * values.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/** The entries of a <dict>, whose opening tag was read. */
	function readDict(scanner) {
		const result = {};
		for (;;) {
			const next = scanner.tag();
			if (next.closing) return result;
			if (next.name !== 'key') scanner.fail('<key> expected');
			const key = scanner.textUntil('key');
			result[key] = readValue(scanner, scanner.tag());
		}
	}

	/** The values of an <array>, whose opening tag was read. */
	function readArray(scanner) {
		const result = [];
		for (;;) {
			const next = scanner.tag();
			if (next.closing) return result;
			result.push(readValue(scanner, next));
		}
	}

	/** The value of the element whose opening tag was read. */
	function readValue(scanner, { name, empty }) {
		if (name === 'plist') {
			const inner = readValue(scanner, scanner.tag());
			if (!scanner.tag().closing) scanner.fail('</plist> expected');
			return inner;
		}
		if (name === 'dict') return empty ? {} : readDict(scanner);
		if (name === 'array') return empty ? [] : readArray(scanner);
		if (name === 'true' || name === 'false') return name === 'true';
		if (empty) return '';
		const raw = scanner.textUntil(name);
		return name === 'integer' || name === 'real' ? Number(raw) : raw;
	}

	/**
	 * Parses an XML property list (the format of macOS exports).
	 * @param {string} text - The XML.
	 * @returns {*} The value of its root element.
	 */
	function parsePlist(text) {
		const scanner = parts.plistScanner(text);
		return readValue(scanner, scanner.tag());
	}

	Object.assign(parts, { parsePlist });
})(HOTSTRING_IMPORT_PARTS);
