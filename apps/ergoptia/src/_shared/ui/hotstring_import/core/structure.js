// _shared/ui/hotstring_import/core/structure.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Structure of a File
 * DESCRIPTION:
 * What a file is made of, for the diagnostics: its key paths and types, or its
 * element names, bounded, and never a value.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const DIAGNOSTIC_KEYS_MAX = 60;

	const DIAGNOSTIC_LIST_SAMPLE = 5;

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
			// One object alone may hold more keys than the report may list.
			if (keys.size >= DIAGNOSTIC_KEYS_MAX) return;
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

	Object.assign(parts, { addKeyPaths, elementNames });
})(HOTSTRING_IMPORT_PARTS);
