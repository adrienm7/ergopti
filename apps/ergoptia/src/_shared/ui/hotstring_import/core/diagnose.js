// _shared/ui/hotstring_import/core/diagnose.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Diagnostics
 * DESCRIPTION:
 * Describes the structure of a file no reader recognized, so a user can send
 * it to the maintainer: kinds, key paths, element names and counts, and never
 * a single value, trigger or snippet text.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const DIAGNOSTIC_LINE_SAMPLE = 20;
	const PRINTABLE_SAMPLE_CHARS = 4096;

	/** The line statistics that describe any other text. */
	function lineStatistics(text) {
		const lines = text.split(/\r?\n/).filter((line) => line.trim());
		const delimiter = parts.guessDelimiter(text);
		const sample = lines.slice(0, DIAGNOSTIC_LINE_SAMPLE);
		return {
			kind: 'text',
			lines: lines.length,
			columns: [...new Set(sample.map((line) => line.split(delimiter).length))],
			delimiter: JSON.stringify(delimiter)
		};
	}

	/** The structure of one text, by the kind its first character announces. */
	function textStructure(text) {
		const first = text.trimStart()[0];
		if (first === '<') return { kind: 'xml', elements: parts.elementNames(text) };
		if (first === '{' || first === '[')
			try {
				const keys = new Set();
				parts.addKeyPaths(JSON.parse(text), '$', keys);
				return { kind: 'json', keys: [...keys] };
			} catch (_) {
				// Not that structure: the line statistics below still describe it.
			}
		return lineStatistics(text);
	}

	/**
	 * Describes the structure of a file no reader recognized, so a user can send
	 * it to the maintainer: kinds, key paths, element names and counts, and
	 * never a single value, trigger or snippet text.
	 * @param {Object} source - The source.
	 * @returns {Object} The report.
	 */
	function diagnose(source) {
		return {
			files: source.files.map((file) => {
				const extension = parts.extensionName(file.extension);
				const report = { extension, bytes: file.bytes.length, kind: 'binary' };
				const printable = !/[\u0000-\u0008\u000e-\u001f]/.test(
					file.text.slice(0, PRINTABLE_SAMPLE_CHARS)
				);
				return printable ? Object.assign(report, textStructure(file.text)) : report;
			})
		};
	}

	Object.assign(parts, { diagnose });
})(HOTSTRING_IMPORT_PARTS);
