// _shared/ui/hotstring_import/plan/apply.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Apply
 * DESCRIPTION:
 * Applies a plan to a copy of the user's hotstrings, as one undo step.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const byTrigger = (a, b) => (a.trigger < b.trigger ? -1 : a.trigger > b.trigger ? 1 : 0);

	/** Drops the additions this import made for a trigger; returns whether there was one. */
	function dropAdditions(changes, trigger) {
		const count = changes.length;
		for (let index = count - 1; index >= 0; index--)
			if (changes[index].op === 'add' && changes[index].entry.trigger === trigger)
				changes.splice(index, 1);
		return changes.length < count;
	}

	/** Replaces the hotstring a row conflicts with, in the category the user filed it in. */
	function replace(model, row) {
		const { trigger } = row.item;
		const replacedAdd = dropAdditions(model.changes, trigger);
		let home = null;
		for (const section of model.data.sections) {
			const entries = section.entries || [];
			for (const entry of entries.filter((candidate) => candidate.trigger === trigger)) {
				home = home || section;
				// An entry this import added leaves no trace to restore.
				if (!replacedAdd)
					model.changes.push({ op: 'remove', trigger, section: section.name, entry });
			}
			section.entries = entries.filter((entry) => entry.trigger !== trigger);
		}
		model.add(row, trigger, replacedAdd ? null : home);
	}

	/** Carries out one row; returns the summary counter it belongs to. */
	function applyRow(model, row) {
		const { trigger } = row.item;
		if (row.resolution === parts.RESOLUTION.LEAVE) return 'kept';
		if (row.status === parts.STATUS.NEW && !model.triggers.has(trigger)) {
			model.add(row, trigger);
			return 'added';
		}
		if (row.resolution === parts.RESOLUTION.REPLACE) {
			replace(model, row);
			return 'replaced';
		}
		if (row.resolution !== parts.RESOLUTION.RENAME) return 'kept';
		row.renamedTo = parts.freeTrigger(trigger, model.triggers);
		model.add(row, row.renamedTo);
		return 'renamed';
	}

	/**
	 * Applies a plan to a copy of the model. New rows are added, duplicates are
	 * kept as they are, and each conflict follows its resolution.
	 * @param {Object} planned - plan() result, with any resolution changed by the user.
	 * @param {Object} data - The editor model.
	 * @param {function(Object, Object): number} [compare] - The editor's order of entries;
	 *   by code units without it (the command line).
	 * @returns {{data: Object, undo: Object, summary: Object, changes: Array<Object>}} The new
	 *   model, the snapshot to restore and the edits in order ({ op: 'section', name,
	 *   description }, { op: 'remove', trigger, section, entry }, { op: 'add', section,
	 *   entry }), which a writer that keeps the rest of a file as it is (the command
	 *   line) replays and revert() takes back.
	 */
	function apply(planned, data, compare) {
		const model = parts.importModel(data);
		const summary = { added: 0, replaced: 0, renamed: 0, kept: 0, categories: 0 };
		for (const row of planned.groups.flatMap((group) => group.rows))
			summary[applyRow(model, row)]++;
		summary.categories = model.created.size;
		// Only a category that received a row is sorted: the others keep the order
		// the user's file has.
		for (const section of model.touched) section.entries.sort(compare || byTrigger);
		return { data: model.data, undo: parts.copyOf(data), summary, changes: model.changes };
	}

	Object.assign(parts, { byTrigger, apply });
})(HOTSTRING_IMPORT_PARTS);
