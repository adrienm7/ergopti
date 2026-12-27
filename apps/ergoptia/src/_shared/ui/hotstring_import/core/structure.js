// _shared/ui/hotstring_import/core/structure.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Structure of a File
 * DESCRIPTION:
 * What a file is made of, for the diagnostics: its key paths and types, or its
 * element names, bounded, and never a value nor a name the user chose.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const DIAGNOSTIC_KEYS_MAX = 60;

	const DIAGNOSTIC_LIST_SAMPLE = 5;

	// The report is made to be sent: a name of the file is written only when it
	// is one of these, since a file may be indexed by the user's own triggers.
	const STRUCTURE_NAMES = new Set(
		(
			'abbreviation abbreviationMode action author auto_expand body category children ' +
			'collection comboText combos content created data date description dontautoexpand ' +
			'enabled entries executesAsJavaScript expansion final_result flags folder folders ' +
			'format formatted global_vars group groupInfo groups id is_case_sensitive is_word ' +
			'items key keyword label language library list long match matches matchingMode meta ' +
			'modified name options output params phrase plainText priority replace replacement ' +
			'rules sections settings shift short shortcut snippet snippetType snippets ' +
			'snippetsTE2 substitutionText text title trigger triggers type useLooseMatch uuid ' +
			'value vars version'
		).split(' ')
	);

	/** The element names the known exports and web pages are built of. */
	const ELEMENT_NAMES = new Set(
		(
			'a array b body br data date dict div expansions false head html i integer key li ' +
			'meta p phrase plist real span string table tbody td th thead title tr true ul'
		).split(' ')
	);

	/** The file extensions the report may name. */
	const EXTENSIONS = new Set(
		(
			'ahk alfredsnippets bin csv htm html json md plist rtf rtfd textexpander toml tsv txt ' +
			'xlsx xml yaml yml zip'
		).split(' ')
	);

	/** The type of a JSON value as the report names it. */
	const typeName = (value) => (Array.isArray(value) ? 'array' : typeof value);

	/** Adds the key paths of a JSON value, with their types, to a bounded set. */
	function addKeyPaths(value, prefix, keys, depth = 1) {
		if (keys.size >= DIAGNOSTIC_KEYS_MAX || !value || typeof value !== 'object') return;
		if (Array.isArray(value)) {
			keys.add(`${prefix}[]`);
			for (const child of value.slice(0, DIAGNOSTIC_LIST_SAMPLE))
				addKeyPaths(child, `${prefix}[]`, keys, depth + 1);
			return;
		}
		const entries = Object.entries(value);
		for (const [key, child] of entries) {
			// One object alone may hold more keys than the report may list.
			if (keys.size >= DIAGNOSTIC_KEYS_MAX) return;
			const path = `${prefix}.${STRUCTURE_NAMES.has(key) ? key : '*'}`;
			keys.add(`${path}:${typeName(child)}`);
			addKeyPaths(child, path, keys, depth + 1);
		}
		const others = entries.filter(([key]) => !STRUCTURE_NAMES.has(key)).length;
		if (others && keys.size < DIAGNOSTIC_KEYS_MAX)
			keys.add(`${prefix}.* (${others} keys, depth ${depth})`);
	}

	/** The element names of a markup text, the unknown ones only counted. */
	function elementNames(text) {
		const names = new Set();
		const others = new Set();
		for (const match of text.matchAll(/<([A-Za-z_][\w:.-]*)/g))
			(ELEMENT_NAMES.has(match[1]) ? names : others).add(match[1]);
		return others.size ? [...names, `* (${others.size} other names)`] : [...names];
	}

	/** A file extension as the report may tell it. */
	const extensionName = (extension) =>
		!extension || EXTENSIONS.has(extension) ? extension : 'other';

	Object.assign(parts, { addKeyPaths, elementNames, extensionName });
})(HOTSTRING_IMPORT_PARTS);
