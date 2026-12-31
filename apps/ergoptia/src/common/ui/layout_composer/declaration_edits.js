// packages/layout/editor/src/common/layout_composer/declaration_edits.js

/**
 * ==============================================================================
 * MODULE: Layout Composer Declaration Edits
 * DESCRIPTION:
 * Makes, changes, reads and writes the declaration composer_model.js composes a
 * layout from (its header holds the schema). A page loads it after the model.
 * ==============================================================================
 */

/* global LayoutComposer */
/* exported LayoutComposerEdits */
var LayoutComposerEdits = (function () {
	'use strict';

	const { SCHEMA_VERSION, LAYER_IDS, ROW_FIELDS, SHORTCUT_MODIFIERS, OVERRIDE_TARGETS } =
		LayoutComposer;
	const hasOwn = (object, key) => Object.prototype.hasOwnProperty.call(object, key);
	const isTable = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);
	const copy = (value) => JSON.parse(JSON.stringify(value));

	/** A new declaration: every layer from one source, no overrides, dormant until saved. */
	function emptyDeclaration(name, convention, sourceId) {
		const layers = {};
		for (const layer of LAYER_IDS) layers[layer] = { source: sourceId };
		return {
			schema_version: SCHEMA_VERSION,
			name,
			keycode_convention: convention,
			layers,
			shortcuts: {},
			overrides: {}
		};
	}

	/** Takes a layer from a source (another layer of it when `from` is given). */
	function setLayerSource(declaration, layer, sourceId, from) {
		const spec = { source: sourceId };
		if (from !== undefined && from !== layer) spec.layer = from;
		declaration.layers[layer] = spec;
	}

	/** Sets the number-row options; "native" and false give the layout's own rows back. */
	function setRowOptions(declaration, order, edges) {
		declaration.rows = { order, edges };
	}

	/** Sets or, with null, removes the shortcuts entry of a modifier (or "default"). */
	function setShortcutSource(declaration, modifier, spec) {
		if (!declaration.shortcuts) declaration.shortcuts = {};
		if (spec === null) delete declaration.shortcuts[modifier];
		else declaration.shortcuts[modifier] = copy(spec);
	}

	/** Overrides one key of one layer (text, null, or {copy}). */
	function setOverride(declaration, target, code, value) {
		if (!declaration.overrides) declaration.overrides = {};
		if (!hasOwn(declaration.overrides, target)) declaration.overrides[target] = {};
		declaration.overrides[target][code] = copy(value);
	}

	/** Gives a key the layer's own cell back. */
	function clearOverride(declaration, target, code) {
		const entries = declaration.overrides && declaration.overrides[target];
		if (!entries) return;
		delete entries[code];
		if (Object.keys(entries).length === 0) delete declaration.overrides[target];
	}

	/**
	 * The declaration as the file stores it: fixed key order, tab indentation,
	 * final newline, so the same composition is always the same bytes.
	 */
	function writeDeclaration(declaration) {
		const ordered = {
			schema_version: declaration.schema_version,
			name: declaration.name,
			keycode_convention: declaration.keycode_convention,
			layers: {},
			shortcuts: {},
			overrides: {}
		};
		if (declaration.rows !== undefined) {
			ordered.rows = {};
			for (const field of ROW_FIELDS)
				if (hasOwn(declaration.rows, field)) ordered.rows[field] = declaration.rows[field];
		}
		for (const layer of LAYER_IDS)
			if (declaration.layers && hasOwn(declaration.layers, layer))
				ordered.layers[layer] = declaration.layers[layer];
		for (const modifier of ['default'].concat(SHORTCUT_MODIFIERS))
			if (declaration.shortcuts && hasOwn(declaration.shortcuts, modifier))
				ordered.shortcuts[modifier] = declaration.shortcuts[modifier];
		for (const target of OVERRIDE_TARGETS) {
			const entries = declaration.overrides && declaration.overrides[target];
			if (!entries) continue;
			ordered.overrides[target] = {};
			for (const code of Object.keys(entries).sort())
				ordered.overrides[target][code] = entries[code];
		}
		return JSON.stringify(ordered, null, '\t') + '\n';
	}

	/**
	 * Reads a stored declaration.
	 * @param {string|null} text - The file content, or null when there is none.
	 * @returns {{declaration: object|null, problem: string|null}}
	 */
	function readDeclaration(text) {
		if (text === null || text === undefined) return { declaration: null, problem: null };
		let parsed;
		try {
			parsed = JSON.parse(text);
		} catch (error) {
			return { declaration: null, problem: 'declaration_not_json' };
		}
		if (!isTable(parsed)) return { declaration: null, problem: 'declaration_invalid' };
		return { declaration: parsed, problem: null };
	}

	return {
		emptyDeclaration,
		setLayerSource,
		setShortcutSource,
		setRowOptions,
		setOverride,
		clearOverride,
		writeDeclaration,
		readDeclaration
	};
})();
