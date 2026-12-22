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

	const DIAGNOSTIC_KEYS_MAX = 60;
	const DIAGNOSTIC_LIST_SAMPLE = 5;
	const DIAGNOSTIC_LINE_SAMPLE = 20;
	const PRINTABLE_SAMPLE_CHARS = 4096;

	/** Adds the key paths of a JSON value, with their types, to a bounded set. */
	function addKeyPaths(value, prefix, keys) {
		if (keys.size >= DIAGNOSTIC_KEYS_MAX || !value || typeof value !== 'object') return;
		if (Array.isArray(value)) {
			keys.add(`${prefix}[]`);
			for (const child of value.slice(0, DIAGNOSTIC_LIST_SAMPLE))
				addKeyPaths(child, `${prefix}[]`, keys);
			return;
		}
		for (const [key, child] of Object.entries(value)) {
			keys.add(`${prefix}.${key}:${Array.isArray(child) ? 'array' : typeof child}`);
			addKeyPaths(child, `${prefix}.${key}`, keys);
		}
	}

	/** The element names of a markup text, bounded. */
	function elementNames(text) {
		const names = new Set();
		for (const match of text.matchAll(/<([A-Za-z_][\w:.-]*)((?:\s+[\w:.-]+\s*=)?)/g)) {
			names.add(match[1]);
			if (names.size >= DIAGNOSTIC_KEYS_MAX) break;
		}
		return [...names];
	}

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
		if (first === '<') return { kind: 'xml', elements: elementNames(text) };
		if (first === '{' || first === '[')
			try {
				const keys = new Set();
				addKeyPaths(JSON.parse(text), '$', keys);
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
				const report = { extension: file.extension, bytes: file.bytes.length, kind: 'binary' };
				const printable = !/[\u0000-\u0008\u000e-\u001f]/.test(
					file.text.slice(0, PRINTABLE_SAMPLE_CHARS)
				);
				return printable ? Object.assign(report, textStructure(file.text)) : report;
			})
		};
	}

	Object.assign(parts, { diagnose });
})(HOTSTRING_IMPORT_PARTS);
