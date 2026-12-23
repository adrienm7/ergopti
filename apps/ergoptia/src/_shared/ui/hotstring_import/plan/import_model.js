// _shared/ui/hotstring_import/plan/import_model.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Model Being Built
 * DESCRIPTION:
 * The copy of the user's hotstrings an import writes in: it files a row in its
 * category, takes another out of the way of a replacement, and records each
 * edit in order so a writer can replay it and revert() can take it back.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const copyOf = (value) => JSON.parse(JSON.stringify(value));

	/** The entry an imported item becomes. */
	const entryOf = (item, trigger, off) =>
		Object.assign(
			{ trigger, output: item.output },
			item.flags,
			{ is_case_sensitive_strict: item.flags.is_case_sensitive === true },
			item.template ? { template: true } : {},
			item.alternatives ? { alternatives: item.alternatives.slice(), pick: item.pick } : {},
			item.priority === undefined ? {} : { priority: item.priority },
			off ? { enabled: false } : {}
		);

	/** Whether a row arrives turned off: a new one by its choice, another as its source had it. */
	const isOff = ({ status, resolution, item }) =>
		status === parts.STATUS.NEW ? resolution === parts.RESOLUTION.OFF : item.enabled === false;

	/**
	 * Opens the copy an import writes in.
	 * @param {Object} data - The editor model.
	 * @returns {Object} { data, triggers, changes, created, touched, add(row, trigger, section) }.
	 */
	function importModel(data) {
		const next = copyOf(data);
		next.sections = next.sections || [];
		const taken = new Set(next.sections.map((section) => section.name));
		const byName = new Map(next.sections.map((section) => [section.name, section]));
		const created = new Map();
		const changes = [];
		const touched = new Set();
		const triggers = new Set(
			next.sections.flatMap((section) => (section.entries || []).map((entry) => entry.trigger))
		);
		const sectionFor = (category) => {
			if (category.existing) return byName.get(category.existing);
			const key = parts.foldName(category.name);
			if (!created.has(key)) {
				const name = parts.sectionId(category.name, taken);
				const section = { name, description: category.name, entries: [] };
				next.sections.push(section);
				changes.push({ op: 'section', name, description: section.description });
				created.set(key, section);
			}
			return created.get(key);
		};
		return {
			data: next,
			triggers,
			changes,
			created,
			touched,
			/** Files a row's item under a trigger, in a section or in its category. */
			add(row, trigger, into) {
				const section = into || sectionFor(row.category);
				const entry = entryOf(row.item, trigger, isOff(row));
				section.entries.push(entry);
				changes.push({ op: 'add', section: section.name, entry });
				touched.add(section);
				triggers.add(trigger);
			}
		};
	}

	Object.assign(parts, { copyOf, importModel });
})(HOTSTRING_IMPORT_PARTS);
