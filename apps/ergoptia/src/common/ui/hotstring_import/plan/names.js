// common/ui/hotstring_import/plan/names.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Names
 * DESCRIPTION:
 * The names an import gives: a category matched whatever its case and accents,
 * the id of a new section, and a free trigger after a conflict.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * Folds a category name for matching: case, accents and spacing. Letters of
	 * every script count, with the marks that are part of them: names that differ
	 * must never fold to the same one, or an import mixes two categories.
	 * @param {string} name - The name.
	 * @returns {string} The folded name, a name without a letter as it is.
	 */
	function foldName(name) {
		const text = String(name || '').trim();
		const words = text
			.normalize('NFD')
			.replace(/[\u0300-\u036f]/g, '')
			.toLowerCase()
			.replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ')
			.trim();
		return words || text;
	}

	/**
	 * A section id for a new category: lowercase ASCII words joined by « _ »,
	 * unique among the taken ids.
	 * @param {string} name - The category name.
	 * @param {Set<string>} taken - The ids in use.
	 * @returns {string} The id.
	 */
	function sectionId(name, taken) {
		const words = foldName(name).match(/[a-z0-9]+/g) || ['imported'];
		const base = words.join('_');
		let id = base;
		for (let index = 2; taken.has(id); index++) id = `${base}_${index}`;
		taken.add(id);
		return id;
	}

	/**
	 * The first free trigger after a conflict: trigger2, trigger3…
	 * @param {string} trigger - The trigger.
	 * @param {Set<string>} taken - The triggers in use.
	 * @returns {string} The free trigger.
	 */
	function freeTrigger(trigger, taken) {
		for (let index = 2; ; index++) {
			const candidate = trigger + index;
			if (!taken.has(candidate)) return candidate;
		}
	}

	Object.assign(parts, { foldName, sectionId, freeTrigger });
})(HOTSTRING_IMPORT_PARTS);
