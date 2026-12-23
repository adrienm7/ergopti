// _shared/ui/hotstring_import/plan/revert.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Undo
 * DESCRIPTION:
 * Takes an import back from the user's hotstrings as they are now.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/** Takes an added row out; returns whether the user edited it since. */
	function takeBackAdd(next, change) {
		const section = next.sections.find((candidate) => candidate.name === change.section);
		const index = section
			? section.entries.findIndex(
					(entry) =>
						entry.trigger === change.entry.trigger && parts.sameResults(entry, change.entry)
				)
			: -1;
		if (index < 0) return true;
		section.entries.splice(index, 1);
		return false;
	}

	/** Puts a replaced row back; returns whether the user gave its trigger another one since. */
	function takeBackRemove(next, change, compare) {
		const inUse = next.sections.some((section) =>
			(section.entries || []).some((entry) => entry.trigger === change.trigger)
		);
		if (inUse) return true;
		let section = next.sections.find((candidate) => candidate.name === change.section);
		if (!section) {
			section = { name: change.section, description: change.section, entries: [] };
			next.sections.push(section);
		}
		const restored = Object.assign({}, change.entry);
		delete restored.origin_id;
		section.entries.push(restored);
		section.entries.sort(compare);
		return false;
	}

	/** Drops a category the import created, once it is empty. */
	function takeBackSection(next, change) {
		const index = next.sections.findIndex((section) => section.name === change.name);
		if (index >= 0 && !(next.sections[index].entries || []).length) next.sections.splice(index, 1);
		return false;
	}

	const TAKE_BACK = { add: takeBackAdd, remove: takeBackRemove, section: takeBackSection };

	/**
	 * Takes an import back from the model as it is now: each row the import
	 * added leaves, each row it replaced comes back, and each category it
	 * created goes when it is empty. A row the user edited since the import is
	 * left as the user made it and counted, never overwritten.
	 * @param {Object} data - The current model.
	 * @param {Array<Object>} changes - apply().changes.
	 * @param {function(Object, Object): number} [compare] - The editor's order of entries.
	 * @returns {{data: Object, edited: number}} The model without the import.
	 */
	function revert(data, changes, compare) {
		const next = parts.copyOf(data);
		next.sections = next.sections || [];
		let edited = 0;
		for (const change of changes.slice().reverse())
			if (TAKE_BACK[change.op](next, change, compare || parts.byTrigger)) edited++;
		return { data: next, edited };
	}

	Object.assign(parts, { revert });
})(HOTSTRING_IMPORT_PARTS);
