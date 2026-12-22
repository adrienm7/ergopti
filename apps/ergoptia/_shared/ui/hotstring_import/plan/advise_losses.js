// _shared/ui/hotstring_import/plan/advise_losses.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Advice on Lost Triggers
 * DESCRIPTION:
 * Finds the triggers another one fires before (",d" at once hides ",date"),
 * judged by the editor's own rules (_shared/ui/hotstring_trigger_conflicts.js)
 * over what would be on after the import, with the imported one of the two to
 * turn off.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS, HOTSTRING_TRIGGER_CONFLICTS, DEFAULT_TERMINATOR_CHARS */
(function (parts) {
	'use strict';

	/** Whether a row would be on after the import, under its own trigger. */
	function comesOn({ status, resolution, item }) {
		return status === parts.STATUS.NEW
			? resolution === parts.RESOLUTION.ADD
			: resolution === parts.RESOLUTION.REPLACE && item.enabled !== false;
	}

	/**
	 * The advice on triggers that would never fire. A renamed row is left out: its
	 * trigger is only known once the import runs.
	 * @param {Object} planned - plan() result.
	 * @param {Object} data - The editor model.
	 * @returns {Array<Object>} { code, triggers: [lost, winner], off: the one to turn off }.
	 */
	function adviseLosses(planned, data) {
		const rows = planned.groups.flatMap((group) => group.rows);
		const replaced = new Set(
			rows
				.filter((row) => row.resolution === parts.RESOLUTION.REPLACE)
				.map((row) => row.item.trigger)
		);
		const imported = new Set(
			rows.filter(comesOn).map(({ item }) => ({ trigger: item.trigger, ...item.flags }))
		);
		const active = (data.sections || [])
			.flatMap((section) => section.entries || [])
			.filter((entry) => entry.enabled !== false && !replaced.has(entry.trigger));
		const lost = HOTSTRING_TRIGGER_CONFLICTS.losses([...active, ...imported], {
			terminators: [...DEFAULT_TERMINATOR_CHARS]
		});
		return [...lost]
			.map(([entry, { by }]) => ({
				code: parts.ADVICE.SHADOWED,
				triggers: [entry.trigger, by.trigger],
				off: [entry, by].find((candidate) => imported.has(candidate))
			}))
			.filter(({ off }) => off)
			.map((advice) => ({ ...advice, off: advice.off.trigger }));
	}

	Object.assign(parts, { adviseLosses });
})(HOTSTRING_IMPORT_PARTS);
