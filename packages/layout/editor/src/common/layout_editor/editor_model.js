// packages/layout/editor/src/common/layout_editor/editor_model.js

/**
 * ==============================================================================
 * MODULE: Layout Editor Model
 * DESCRIPTION:
 * The pure editing half of the unified layout editor. Every edit takes a
 * source document and returns a new validated one, so the page keeps an undo
 * history of plain snapshots and never holds a half-applied change. It also
 * selects the layer a set of held modifiers reaches and simulates typing for
 * the live preview, dead keys and chains included. It touches no DOM and no
 * file: TOML and XML stay in source_io.js, which validates through the format
 * owner (layout_composer/source_model.js).
 *
 * FEATURES & RATIONALE:
 * 1. An edit that would make the source invalid throws with the format's
 *    stable code; the previous document stays the current one.
 * 2. Removing a layer, a modifier or a dead key that something still uses is
 *    refused with the referring path, never cascaded silently.
 * 3. The preview follows the format's contract only (layer selection by
 *    required/optional modifiers, rules, terminators); it does not claim what
 *    a given OS does natively — the export report says that.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
var LayoutEditorModel = (function () {
	'use strict';

	// ============================
	// ======= 1/ Constants =======
	// ============================

	const PLATFORMS = ['windows', 'macos', 'linux'];
	const MAPPING_KINDS = ['text', 'dead_key', 'action', 'key', 'disabled', 'repeat', 'magic'];
	const CAPS_MODES = ['unaffected', 'shift', 'separate'];

	const own = (value, key) => Object.prototype.hasOwnProperty.call(value, key);
	const copy = (value) => JSON.parse(JSON.stringify(value));

	/** A refused edit: a stable code and the path that refuses it. */
	class EditError extends Error {
		/** @param {string} code @param {string} path */
		constructor(code, path) {
			super(`${code}: ${path}`);
			this.name = 'EditError';
			this.code = code;
			this.path = path;
		}
	}

	/** Validates the edited copy, or throws the format's refusal. */
	function commit(next) {
		const checked = LayoutSourceIO.check(next);
		if (!checked.ok) throw new EditError(checked.error.code, checked.error.path);
		return next;
	}

	/** Refuses edits of a preserved import: its XML owns the mappings. */
	function editable(doc) {
		if (LayoutSourceIO.isPreserved(doc))
			throw new EditError('source_preserved', 'imported_keylayout');
		return copy(doc);
	}

	function layerIndex(doc, layerId) {
		const index = (doc.layers || []).findIndex((layer) => layer.id === layerId);
		if (index < 0) throw new EditError('layer_unknown', `layers.${layerId}`);
		return index;
	}

	// ==========================
	// ======= 2/ Layers ========
	// ==========================

	/** The layers in declaration order. @param {object} doc @returns {{id: string, required: string[], optional: string[]}[]} */
	function layers(doc) {
		return (doc.layers || []).map((layer) => ({
			id: layer.id,
			required: layer.required.slice(),
			optional: layer.optional.slice()
		}));
	}

	/**
	 * What a key does on a layer: the platform override when one is given and
	 * present, else the shared mapping.
	 * @param {object} doc @param {string} layerId @param {string} code @param {'windows'|'macos'|'linux'|null} [platform]
	 * @returns {{mapping: object, scope: string}|null}
	 */
	function mappingAt(doc, layerId, code, platform) {
		const layer = doc.layers[layerIndex(doc, layerId)];
		const overrides = platform && layer.platform_keys && layer.platform_keys[platform];
		if (overrides && own(overrides, code)) return { mapping: overrides[code], scope: platform };
		if (own(layer.keys, code)) return { mapping: layer.keys[code], scope: 'all' };
		return null;
	}

	/**
	 * Sets or clears what a key does on a layer.
	 * @param {object} doc @param {string} layerId @param {string} code @returns {object}
	 * @param {object|null} mapping - A format mapping, or null to clear.
	 * @param {'windows'|'macos'|'linux'|null} [platform] - Null for every OS, else one OS.
	 */
	function setMapping(doc, layerId, code, mapping, platform) {
		const next = editable(doc);
		place(next, layerId, code, mapping, platform);
		return commit(withMagicTables(next));
	}

	/** Sets or clears one cell of an editable copy, without validating it. */
	function place(next, layerId, code, mapping, platform) {
		const layer = next.layers[layerIndex(next, layerId)];
		if (platform && !PLATFORMS.includes(platform))
			throw new EditError('platform_unknown', String(platform));
		let target = layer.keys;
		if (platform) {
			layer.platform_keys = layer.platform_keys || {};
			layer.platform_keys[platform] = layer.platform_keys[platform] || {};
			target = layer.platform_keys[platform];
		}
		if (mapping === null) delete target[code];
		else target[code] = copy(mapping);
		if (platform && Object.keys(target).length === 0) delete layer.platform_keys[platform];
		if (layer.platform_keys && Object.keys(layer.platform_keys).length === 0)
			delete layer.platform_keys;
	}

	/**
	 * A magic table is independent of the keys (maintainer, 2026-11-26): it
	 * outlives the keys that name it, and is added or removed on its own
	 * (addMagicTable, removeMagicTable). A key naming a table the layout does
	 * not have creates it empty, as the format refuses a key naming a missing
	 * one; nothing is ever removed here.
	 */
	function withMagicTables(next) {
		const tables = (next.magic || []).slice();
		for (const id of magicUsed(next))
			if (!tables.some((entry) => entry.id === id)) tables.push({ id, fallback: '', rules: [] });
		if (tables.length) next.magic = tables;
		return next;
	}

	/** The magic tables the key tables and tap-hold taps of a document name. */
	function magicUsed(doc) {
		const used = new Set();
		const visit = (table) => {
			for (const mapping of Object.values(table || {}))
				if (mapping && own(mapping, 'magic')) used.add(mapping.magic);
		};
		for (const layer of doc.layers || []) {
			visit(layer.keys);
			visit(layer.ansi_keys);
			for (const table of Object.values(layer.platform_keys || {})) visit(table);
		}
		for (const entry of doc.tap_holds || []) visit({ tap: entry.tap });
		return used;
	}

	/** Adds a layer reached by holding its required modifiers. @param {object} doc @param {string} id @param {string[]} required @param {string[]} optional @returns {object} */
	function addLayer(doc, id, required, optional) {
		const next = editable(doc);
		next.layers = next.layers || [];
		next.layers.push({ id, required: required.slice(), optional: optional.slice(), keys: {} });
		return commit(next);
	}

	/** Whether a mapping names the dead key, the magic table or the modifier. */
	const names = (mapping, kind, id) =>
		kind === 'modifier'
			? (mapping.modifiers || []).includes(id)
			: own(mapping, kind) && mapping[kind] === id;

	/** Whether a layer is selected by a modifier, in any of its combinations. */
	const selectedBy = (layer, id) =>
		[layer, ...(layer.alternatives || [])].some((selector) =>
			[...selector.required, ...selector.optional].includes(id)
		);

	/**
	 * Every path naming a layer, a modifier, a dead key or a magic table, for refusals.
	 * @param {object} doc @param {string} kind @param {string} id @returns {string[]}
	 */
	function references(doc, kind, id) {
		const found = [];
		(doc.layers || []).forEach((layer, index) => {
			if (kind === 'modifier' && selectedBy(layer, id)) found.push(`layers[${index}]`);
			const tables = [
				layer.keys,
				layer.ansi_keys || {},
				...Object.values(layer.platform_keys || {})
			];
			for (const table of tables)
				for (const [code, mapping] of Object.entries(table))
					if (names(mapping, kind, id)) found.push(`layers.${layer.id}.${code}`);
		});
		for (const [code, entry] of Object.entries(doc.keys || {}))
			if (kind === 'layer' && (entry.caps_layer === id || entry.caps_shift_layer === id))
				found.push(`keys.${code}`);
		(doc.tap_holds || []).forEach((entry, index) => {
			const held =
				(kind === 'layer' && entry.hold_layer === id) ||
				(kind === 'modifier' && entry.hold_modifier === id);
			if (held || (entry.tap && names(entry.tap, kind, id))) found.push(`tap_holds[${index}]`);
		});
		(doc.shortcuts || []).forEach((entry, index) => {
			if (kind === 'modifier' && [...entry.modifiers, ...entry.send_modifiers].includes(id))
				found.push(`shortcuts[${index}]`);
		});
		(doc.dead_keys || []).forEach((entry, index) => {
			const uses = (rule) => rule.next === id || rule.input_dead_key === id;
			if (kind === 'dead_key' && entry.id !== id && entry.rules.some(uses))
				found.push(`dead_keys[${index}]`);
		});
		((doc.windows || {}).nls || []).forEach((entry, index) => {
			if (kind === 'modifier' && entry.modifiers.includes(id)) found.push(`windows.nls[${index}]`);
		});
		return found;
	}

	/** Removes a layer nothing refers to; the base layer stays. @param {object} doc @param {string} id @returns {object} */
	function removeLayer(doc, id) {
		if (id === 'base') throw new EditError('layer_base_required', 'layers.base');
		const used = references(doc, 'layer', id);
		if (used.length) throw new EditError('layer_in_use', used[0]);
		const next = editable(doc);
		next.layers.splice(layerIndex(next, id), 1);
		return commit(withMagicTables(next));
	}

	// ============================================
	// ======= 3/ Modifiers and dead keys =========
	// ============================================

	/** Adds or replaces a user-defined modifier (Kana, Roya, Loya...). @param {object} doc @param {string} id @param {string} mode @param {string[]} keys @returns {object} */
	function setModifier(doc, id, mode, keys) {
		const next = editable(doc);
		next.modifiers = (next.modifiers || []).filter((entry) => entry.id !== id);
		next.modifiers.push({ id, mode, keys: keys.slice() });
		return commit(next);
	}

	/** @param {object} doc @param {string} id @returns {object} */
	function removeModifier(doc, id) {
		const used = references(doc, 'modifier', id);
		if (used.length) throw new EditError('modifier_in_use', used[0]);
		const next = editable(doc);
		next.modifiers = (next.modifiers || []).filter((entry) => entry.id !== id);
		if (next.modifiers.length === 0) delete next.modifiers;
		return commit(next);
	}

	/** Adds a dead key, or changes its name and terminator, keeping its rules. @param {object} doc @param {string} id @param {string} name @param {string} terminator @returns {object} */
	function setDeadKey(doc, id, name, terminator) {
		const next = editable(doc);
		next.dead_keys = next.dead_keys || [];
		const existing = next.dead_keys.find((entry) => entry.id === id);
		const entry = existing || { id, terminator: '', rules: [] };
		entry.terminator = terminator;
		if (name) entry.name = name;
		else delete entry.name;
		if (!existing) next.dead_keys.push(entry);
		return commit(next);
	}

	function deadKey(doc, id) {
		const entry = (doc.dead_keys || []).find((candidate) => candidate.id === id);
		if (!entry) throw new EditError('dead_key_unknown', `dead_keys.${id}`);
		return entry;
	}

	/**
	 * Sets one composition of a dead key.
	 * @param {object} doc @param {string} id @param {string} input @returns {object}
	 * @param {{text?: string, next?: string}|null} result - Null removes it.
	 */
	function setDeadRule(doc, id, input, result) {
		const next = editable(doc);
		const entry = deadKey(next, id);
		entry.rules = entry.rules.filter((rule) => rule.input !== input);
		if (result !== null) entry.rules.push(Object.assign({ input }, copy(result)));
		return commit(next);
	}

	/**
	 * Removes one rule of a dead key, whether it is answered by a text (input)
	 * or by another dead key (input_dead_key).
	 * @param {object} doc @param {string} id @returns {object}
	 * @param {{input?: string, input_dead_key?: string}} rule - The rule to remove.
	 */
	function removeDeadRule(doc, id, rule) {
		const next = editable(doc);
		const entry = deadKey(next, id);
		entry.rules = entry.rules.filter(
			(each) => each.input !== rule.input || each.input_dead_key !== rule.input_dead_key
		);
		return commit(next);
	}

	/**
	 * Sets one rule of a magic key's table: after this context, the key types
	 * that text.
	 * @param {object} doc @param {string} id @returns {object}
	 * @param {string} after - One or two characters of text typed before.
	 * @param {string|null} types - A text of one to context_keys.types_max
	 *   characters; null removes the rule.
	 */
	function setMagicRule(doc, id, after, types) {
		const next = editable(doc);
		const entry = magicTable(next, id);
		entry.rules = entry.rules.filter((rule) => rule.after !== after);
		if (types !== null) entry.rules.push({ after, types });
		return commit(next);
	}

	/** Replaces every rule of a magic key's table at once (an imported table). @param {object} doc @param {string} id @param {{after: string, types: string}[]} rules @returns {object} */
	function setMagicRules(doc, id, rules) {
		const next = editable(doc);
		magicTable(next, id).rules = rules.map((rule) => ({ after: rule.after, types: rule.types }));
		return commit(next);
	}

	/** What a magic key types when no rule's context ends the text typed. @param {object} doc @param {string} id @param {string} fallback @returns {object} */
	function setMagicFallback(doc, id, fallback) {
		const next = editable(doc);
		magicTable(next, id).fallback = fallback;
		return commit(next);
	}

	/**
	 * Adds an empty magic table, which no key need name.
	 * @param {object} doc @param {string} id @returns {object}
	 * @throws {EditError} magic_exists for an id the layout already has.
	 */
	function addMagicTable(doc, id) {
		const next = editable(doc);
		if ((next.magic || []).some((entry) => entry.id === id))
			throw new EditError('magic_exists', `magic.${id}`);
		next.magic = (next.magic || []).concat([{ id, fallback: '', rules: [] }]);
		return commit(next);
	}

	/**
	 * Removes a magic table no key names.
	 * @param {object} doc @param {string} id @returns {object}
	 * @throws {EditError} magic_in_use naming the first key that types it.
	 */
	function removeMagicTable(doc, id) {
		const used = references(doc, 'magic', id);
		if (used.length) throw new EditError('magic_in_use', used[0]);
		const next = editable(doc);
		magicTable(next, id);
		next.magic = next.magic.filter((entry) => entry.id !== id);
		if (next.magic.length === 0) delete next.magic;
		return commit(next);
	}

	function magicTable(doc, id) {
		const entry = (doc.magic || []).find((candidate) => candidate.id === id);
		if (!entry) throw new EditError('magic_unknown', `magic.${id}`);
		return entry;
	}

	/**
	 * Removes a dead key nothing refers to.
	 * @param {object} doc @param {string} id @returns {object}
	 * @throws {EditError} dead_key_in_use naming the first use, or
	 *   dead_key_unknown for one the layout does not have.
	 */
	function removeDeadKey(doc, id) {
		const used = references(doc, 'dead_key', id);
		if (used.length) throw new EditError('dead_key_in_use', used[0]);
		const next = editable(doc);
		deadKey(next, id);
		next.dead_keys = next.dead_keys.filter((entry) => entry.id !== id);
		if (next.dead_keys.length === 0) delete next.dead_keys;
		return commit(next);
	}

	// ==============================================
	// ======= 4/ Keys, remap, shortcuts, holds =====
	// ==============================================

	/** Sets a key's properties (name, Caps Lock mode...), or clears them with null. @param {object} doc @param {string} code @param {object|null} properties @returns {object} */
	function setKeyProperties(doc, code, properties) {
		const next = editable(doc);
		next.keys = next.keys || {};
		if (properties === null || Object.keys(properties).length === 0) delete next.keys[code];
		else next.keys[code] = copy(properties);
		if (Object.keys(next.keys).length === 0) delete next.keys;
		return commit(next);
	}

	/**
	 * Makes every modifier combination of a key but the text levels act as another
	 * physical key (keys.<code>.shortcut_key), or clears it with null.
	 * @param {object} doc @param {string} code @param {string|null} target @returns {object}
	 */
	function setShortcutKey(doc, code, target) {
		const properties = Object.assign({}, (doc.keys || {})[code]);
		if (target === null) delete properties.shortcut_key;
		else properties.shortcut_key = target;
		return setKeyProperties(doc, code, properties);
	}

	/** Makes a physical key act as another one ('' disables it), or clears it. @param {object} doc @param {string} code @param {string|null} target @returns {object} */
	function setRemap(doc, code, target) {
		const next = editable(doc);
		next.remap = next.remap || {};
		if (target === null) delete next.remap[code];
		else next.remap[code] = target;
		if (Object.keys(next.remap).length === 0) delete next.remap;
		return commit(next);
	}

	const chordId = (key, modifiers) => `${key}:${modifiers.slice().sort().join(',')}`;

	/** Adds or replaces a shortcut that sends another chord than the typed text. @param {object} doc @param {object} shortcut @returns {object} */
	function setShortcut(doc, shortcut) {
		const next = editable(doc);
		const id = chordId(shortcut.key, shortcut.modifiers);
		next.shortcuts = (next.shortcuts || []).filter((e) => chordId(e.key, e.modifiers) !== id);
		next.shortcuts.push(copy(shortcut));
		return commit(next);
	}

	/** @param {object} doc @param {string} key @param {string[]} modifiers @returns {object} */
	function removeShortcut(doc, key, modifiers) {
		const next = editable(doc);
		const id = chordId(key, modifiers);
		next.shortcuts = (next.shortcuts || []).filter((e) => chordId(e.key, e.modifiers) !== id);
		if (next.shortcuts.length === 0) delete next.shortcuts;
		return commit(next);
	}

	/** Adds or replaces a key's tap-hold (tap mapping, hold layer or modifier). @param {object} doc @param {object} entry @returns {object} */
	function setTapHold(doc, entry) {
		const next = editable(doc);
		next.tap_holds = (next.tap_holds || []).filter((e) => e.key !== entry.key);
		next.tap_holds.push(copy(entry));
		return commit(withMagicTables(next));
	}

	/** @param {object} doc @param {string} key @returns {object} */
	function removeTapHold(doc, key) {
		const next = editable(doc);
		next.tap_holds = (next.tap_holds || []).filter((e) => e.key !== key);
		if (next.tap_holds.length === 0) delete next.tap_holds;
		return commit(withMagicTables(next));
	}

	/** Changes the layout metadata (name, description, author). @param {object} doc @param {object} fields @returns {object} */
	function setLayout(doc, fields) {
		const next = copy(doc);
		for (const [field, value] of Object.entries(fields)) {
			if (value === '' && field !== 'name') delete next.layout[field];
			else next.layout[field] = value;
		}
		return commit(next);
	}

	/**
	 * Sets the keyboard the layout is for beyond ISO (physical.keyboard: 'jis'
	 * or 'abnt'), or clears it with '' (an ISO keyboard).
	 * @param {object} doc @param {string} keyboard @returns {object}
	 */
	function setKeyboard(doc, keyboard) {
		const next = copy(doc);
		if (keyboard === '') delete next.physical.keyboard;
		else next.physical.keyboard = keyboard;
		return commit(next);
	}

	/** Changes one target's export settings, or clears them with null. @param {object} doc @param {string|null} target @param {object|null} settings @returns {object} */
	function setExport(doc, target, settings) {
		const next = copy(doc);
		next.exports = next.exports || {};
		if (settings === null) delete next.exports[target];
		else next.exports[target] = copy(settings);
		if (Object.keys(next.exports).length === 0) delete next.exports;
		return commit(next);
	}

	/**
	 * Moves or copies what a key does on a layer to another key, KbdEdit's drag
	 * and drop: a move swaps the two keys, a copy leaves the source as it was.
	 * Under one OS the keys change there alone: each takes, as an override, what
	 * the other did on that OS, by its own override or the shared mapping.
	 * @param {object} doc @param {string} layerId @param {string} from @param {string} to @param {'windows'|'macos'|'linux'|null} [platform] @returns {object}
	 * @param {boolean} [keep] - True copies, false swaps.
	 */
	function transferMapping(doc, layerId, from, to, platform, keep) {
		if (from === to) return doc;
		const shared = doc.layers[layerIndex(doc, layerId)].keys;
		// What a key gives the other one; an override that types nothing hides the
		// shared mapping of the key it goes to, which clearing would show again.
		const given = (code, other) => {
			const found = mappingAt(doc, layerId, code, platform);
			if (found) return found.mapping;
			return platform && own(shared, other) ? { disabled: true } : null;
		};
		// Both cells change before the magic tables are counted: swapping two
		// magic keys keeps both tables and their rules.
		const next = editable(doc);
		place(next, layerId, to, given(from, to), platform);
		if (!keep) place(next, layerId, from, given(to, from), platform);
		return commit(withMagicTables(next));
	}

	/**
	 * The layer holding the other case of a layer: the same selector with Shift
	 * added or removed, or null when the source has none.
	 * @param {object} doc @param {string} layerId @returns {{id: string, upper: boolean}|null}
	 */
	function caseLayer(doc, layerId) {
		const layer = doc.layers[layerIndex(doc, layerId)];
		const shifted = layer.required.includes('shift');
		const wanted = shifted
			? layer.required.filter((token) => token !== 'shift')
			: layer.required.concat('shift');
		const same = (a, b) => a.length === b.length && a.every((token) => b.includes(token));
		const partner = doc.layers.find(
			(entry) =>
				entry.id !== layerId &&
				same(entry.required, wanted) &&
				same(
					entry.optional.filter((t) => t !== 'shift'),
					layer.optional.filter((t) => t !== 'shift')
				)
		);
		return partner ? { id: partner.id, upper: !shifted } : null;
	}

	/**
	 * KbdEdit's automatic case mapping: sets a mapping and, when it types one
	 * letter with a one-letter other case, fills that case on the case layer.
	 * A non-empty partner cell is kept unless `overwrite` is set.
	 * @param {object} doc @param {string} layerId @param {string} code @param {object|null} mapping @param {'windows'|'macos'|'linux'|null} [platform] @param {boolean} [overwrite]
	 * @returns {object} The edited document.
	 */
	function setMappingWithCase(doc, layerId, code, mapping, platform, overwrite) {
		let next = setMapping(doc, layerId, code, mapping, platform);
		const text = mapping && typeof mapping.text === 'string' ? mapping.text : null;
		const partner = text && [...text].length === 1 ? caseLayer(next, layerId) : null;
		if (!partner) return next;
		const other = partner.upper ? text.toUpperCase() : text.toLowerCase();
		if (other === text || [...other].length !== 1) return next;
		const existing = mappingAt(next, partner.id, code, platform);
		if (existing && existing.scope === (platform || 'all') && !overwrite) return next;
		next = setMapping(next, partner.id, code, { text: other }, platform);
		return next;
	}

	/**
	 * KbdEdit's « move all keys »: every shared mapping of a layer goes to
	 * another layer, replacing its cells; `keep` copies instead of moving.
	 * @param {object} doc @param {string} from @param {string} to @param {boolean} [keep] @returns {object}
	 */
	function transferLayer(doc, from, to, keep) {
		if (from === to) return doc;
		const next = editable(doc);
		const source = next.layers[layerIndex(next, from)];
		const target = next.layers[layerIndex(next, to)];
		Object.assign(target.keys, copy(source.keys));
		if (!keep) source.keys = {};
		return commit(withMagicTables(next));
	}

	/** Replaces the Windows layout flags (KLLF and similar identifiers). @param {object} doc @param {string[]} flags @returns {object} */
	function setWindowsFlags(doc, flags) {
		const next = editable(doc);
		next.windows = next.windows || {};
		if (flags.length) next.windows.flags = flags.slice();
		else delete next.windows.flags;
		if (Object.keys(next.windows).length === 0) delete next.windows;
		return commit(next);
	}

	const nlsId = (entry) => `${entry.key}:${entry.modifiers.slice().sort().join(',')}`;

	/** Adds or replaces a Windows NLS special function on a key chord. @param {object} doc @param {object} entry @returns {object} */
	function setNls(doc, entry) {
		const next = editable(doc);
		next.windows = next.windows || {};
		next.windows.nls = (next.windows.nls || []).filter((e) => nlsId(e) !== nlsId(entry));
		next.windows.nls.push(copy(entry));
		return commit(next);
	}

	/**
	 * Removes a chord's NLS function, if it has one, as removeShortcut does.
	 * @param {object} doc @param {string} key @param {string[]} modifiers @returns {object}
	 */
	function removeNls(doc, key, modifiers) {
		const next = editable(doc);
		if (!next.windows) return commit(next);
		const id = nlsId({ key, modifiers });
		next.windows.nls = (next.windows.nls || []).filter((e) => nlsId(e) !== id);
		if (next.windows.nls.length === 0) delete next.windows.nls;
		if (Object.keys(next.windows).length === 0) delete next.windows;
		return commit(next);
	}

	// =============================
	// ======= 5/ Preview ==========
	// =============================

	/**
	 * The either-side modifier a sided one belongs to (shift_left -> shift). A
	 * custom modifier is its own family, whatever its name ends with.
	 */
	const family = (id) =>
		LayoutSource.BUILTIN_MODIFIERS.includes(id) ? id.replace(/_(left|right)$/, '') : id;

	/** Whether one selector (required, optional) accepts the held modifiers. */
	function accepts(selector, held) {
		const allowed = [...selector.required, ...selector.optional];
		const satisfied = (id) => held.some((h) => h === id || family(h) === id);
		const permitted = (h) => allowed.some((id) => id === h || id === family(h));
		return selector.required.every(satisfied) && held.every(permitted);
	}

	/**
	 * The layer a set of held modifiers reaches: a selector (the layer's own or
	 * one of its alternatives) whose required modifiers are all held, with
	 * nothing held outside required and optional; the most specific wins. Held
	 * modifiers may be sided (shift_left) or either-side (shift).
	 * @param {object} doc
	 * @param {string[]} held - Modifier ids.
	 * @returns {string|null}
	 */
	function layerFor(doc, held) {
		let best = null;
		let bestSize = -1;
		for (const layer of doc.layers || [])
			for (const selector of [layer, ...(layer.alternatives || [])])
				if (accepts(selector, held) && selector.required.length > bestSize) {
					best = layer;
					bestSize = selector.required.length;
				}
		return best ? best.id : null;
	}

	/**
	 * The rule of a pending dead key a mapping answers: by the dead key it types,
	 * or by the compose identity of its text, as the emulation engines do.
	 */
	function deadRule(pending, mapping) {
		if (own(mapping, 'dead_key'))
			return pending.rules.find((rule) => rule.input_dead_key === mapping.dead_key);
		if (!own(mapping, 'text')) return undefined;
		const identity = LayoutSource.composeIdentity(mapping);
		return pending.rules.find((rule) => rule.input === identity);
	}

	/**
	 * Types a sequence of key presses through the source.
	 * @param {object} doc
	 * @param {{code: string, held: string[]}[]} presses
	 * @param {'windows'|'macos'|'linux'|null} [platform] - The OS whose overrides apply.
	 * @returns {{text: string, pending: string|null}} The typed text and the dead
	 *   key still waiting for its next key.
	 */
	function simulate(doc, presses, platform) {
		const deadKeys = new Map((doc.dead_keys || []).map((entry) => [entry.id, entry]));
		let text = '';
		let pending = null;
		for (const press of presses) {
			// What the web emulation typed or sent ends a pending dead key, as a
			// driver's posted output does.
			if (own(press, 'text') || own(press, 'label')) {
				if (pending) text += pending.terminator;
				pending = null;
				text += own(press, 'text') ? press.text : `⟨${press.label}⟩`;
				continue;
			}
			const layerId = layerFor(doc, press.held);
			const found = layerId ? mappingAt(doc, layerId, press.code, platform) : null;
			if (!found) continue;
			const mapping = found.mapping;
			const rule = pending ? deadRule(pending, mapping) : undefined;
			if (rule) {
				if (own(rule, 'text')) text += rule.text;
				pending = own(rule, 'next') ? deadKeys.get(rule.next) : null;
				continue;
			}
			// A key no rule answers ends the pending dead key, then types as it would.
			if (pending) text += pending.terminator;
			pending = own(mapping, 'dead_key') ? deadKeys.get(mapping.dead_key) : null;
			if (own(mapping, 'text')) text += mapping.text;
		}
		return { text, pending: pending ? pending.id : null };
	}

	// The sided ids a page reports, folded onto the modifiers the emulation names.
	const EMULATION_BUILTINS = {
		shift: 'shift',
		shift_left: 'shift',
		shift_right: 'shift',
		control: 'control',
		control_left: 'control',
		control_right: 'control',
		alt: 'alt',
		alt_left: 'alt',
		alt_right: 'alt_right',
		meta: 'meta',
		meta_left: 'meta',
		meta_right: 'meta',
		caps_lock: 'caps_lock'
	};
	// Modifiers a sent key keeps as a shortcut chord rather than typing a character.
	const CHORD_MODIFIERS = new Set(['control', 'alt', 'meta']);

	/** @typedef {{code?: string, held?: string[], text?: string, label?: string}} TypedEntry */

	/**
	 * The preview's typist: the source's emulation table for one OS, performed
	 * by the shared web engine (LayoutSourceEmulation) on top of the native
	 * typing `simulate` replays, as the app's drivers perform it on top of
	 * the installed .keylayout. Each call returns the entries the preview appends:
	 * a native press `{code, held}`, an emulated `{text}`, or a shortcut `{label}`.
	 * @param {object} doc - A structured source.
	 * @param {'macos'|'linux'|'windows'} platform
	 * @returns {{owns: (code: string) => boolean,
	 *   down: (code: string, held: string[], now: number) => TypedEntry[],
	 *   up: (code: string, now: number) => TypedEntry[], tick: (now: number) => TypedEntry[],
	 *   pendingThreshold: () => (number|null)}}
	 */
	function previewTypist(doc, platform) {
		const session = LayoutSourceEmulation.newSession(
			LayoutSourceEmulation.compile(LayoutSourceIO.emulationTable(doc, platform))
		);
		// Built-in modifiers a tap-hold holds for the user.
		const holding = new Set();
		const builtins = (held) => {
			const ids = new Set(holding);
			for (const id of held) if (own(EMULATION_BUILTINS, id)) ids.add(EMULATION_BUILTINS[id]);
			return [...ids];
		};
		const entries = (actions, held) => {
			const out = [];
			for (const action of actions) {
				if (action.type === 'text') out.push({ text: action.text });
				else if (action.type === 'modifier') {
					if (action.down) holding.add(action.id);
					else holding.delete(action.id);
				} else if (action.modifiers.some((id) => CHORD_MODIFIERS.has(id)))
					out.push({ label: action.modifiers.concat(action.key).join('+') });
				else out.push({ code: action.key, held: action.modifiers.concat([...holding]) });
			}
			return out;
		};
		return {
			/** Whether the emulation owns this key (a custom modifier or a tap-hold). */
			owns: (code) => session.model.modifierKeys.has(code) || session.model.tapHolds.has(code),
			/** One press; `before` is the text typed so far, which a repeat or magic key reads. */
			down(code, held, now, before) {
				const result = LayoutSourceEmulation.press(session, code, builtins(held), now, before);
				const out = entries(result.actions, held);
				if (!result.consumed) out.push({ code, held: held.concat([...holding]) });
				return out;
			},
			up: (code, now) => entries(LayoutSourceEmulation.release(session, code, now).actions, []),
			tick: (now) => entries(LayoutSourceEmulation.tick(session, now), []),
			/** Milliseconds until a pending tap-hold becomes a hold, or null. */
			pendingThreshold: () => (session.pending ? session.pending.entry.threshold : null)
		};
	}

	/** The kind of a mapping (text, dead_key, action, key, disabled, repeat or magic). @param {object|null} mapping @returns {string|undefined} */
	function kindOf(mapping) {
		// A magic key with a text of its own (the ★ key) is a magic key first.
		if (own(mapping, 'magic')) return 'magic';
		if (own(mapping, 'repeat')) return 'repeat';
		return MAPPING_KINDS.find((kind) => own(mapping, kind));
	}

	// =============================
	// ======= 5b/ Differences =====
	// =============================

	/** A key table's entries, each OS's overrides kept under their scope. */
	function keyEntries(layer) {
		const entries = new Map();
		for (const [code, mapping] of Object.entries(layer.keys || {}))
			entries.set(`all|${code}`, mapping);
		for (const platform of PLATFORMS) {
			const overrides = (layer.platform_keys || {})[platform] || {};
			for (const [code, mapping] of Object.entries(overrides))
				entries.set(`${platform}|${code}`, mapping);
		}
		return entries;
	}

	/**
	 * The keys two documents map differently (a saved version against the
	 * current layout), layer by layer in the first document's order then the
	 * second's new layers, keys in code order within a layer.
	 * @param {object} before - The older document (a saved version).
	 * @param {object} after - The newer one (the layout shown).
	 * @returns {{layer: string, code: string, scope: string, before: object|null, after: object|null}[]}
	 *   scope is 'all' or the OS of an override; a missing layer counts its
	 *   keys as added or removed.
	 */
	function differences(before, after) {
		const layersOf = (doc) => new Map((doc.layers || []).map((layer) => [layer.id, layer]));
		const old = layersOf(before);
		const next = layersOf(after);
		const ids = [...old.keys()].concat([...next.keys()].filter((id) => !old.has(id)));
		const found = [];
		for (const id of ids) {
			const a = old.has(id) ? keyEntries(old.get(id)) : new Map();
			const b = next.has(id) ? keyEntries(next.get(id)) : new Map();
			const keys = [...new Set([...a.keys(), ...b.keys()])].sort();
			for (const key of keys) {
				const first = a.has(key) ? a.get(key) : null;
				const second = b.has(key) ? b.get(key) : null;
				if (JSON.stringify(first) === JSON.stringify(second)) continue;
				const [scope, code] = key.split('|');
				found.push({ layer: id, code, scope, before: first, after: second });
			}
		}
		return found;
	}

	// =============================
	// ======= 6/ History ==========
	// =============================

	/**
	 * Undo and redo over document snapshots, each step named (the Studio's
	 * one history, _shared/ui/edit_history.js, bounded by its HISTORY_LIMIT).
	 * @param {object} doc
	 * @returns {{current: () => object, reset: (next: object) => object, undo: () => object,
	 *   redo: () => object, canUndo: () => boolean, canRedo: () => boolean,
	 *   push: (next: object, label: {key: string, values?: object}) => object}} push: records the
	 *   document an edit returned, under the name of that edit.
	 */
	function createHistory(doc) {
		return ERGOPTI_EDIT_HISTORY.create(doc);
	}

	return {
		EditError,
		PLATFORMS,
		MAPPING_KINDS,
		CAPS_MODES,
		layers,
		mappingAt,
		setMapping,
		addLayer,
		removeLayer,
		references,
		setModifier,
		removeModifier,
		setDeadKey,
		setDeadRule,
		removeDeadRule,
		removeDeadKey,
		setMagicRule,
		setMagicRules,
		setMagicFallback,
		addMagicTable,
		removeMagicTable,
		setKeyProperties,
		setShortcutKey,
		setRemap,
		setShortcut,
		removeShortcut,
		setTapHold,
		removeTapHold,
		setLayout,
		setKeyboard,
		setExport,
		transferMapping,
		caseLayer,
		setMappingWithCase,
		transferLayer,
		setWindowsFlags,
		setNls,
		removeNls,
		layerFor,
		simulate,
		previewTypist,
		kindOf,
		differences,
		createHistory
	};
})();
