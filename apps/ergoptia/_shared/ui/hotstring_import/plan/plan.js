// _shared/ui/hotstring_import/plan/plan.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Plan
 * DESCRIPTION:
 * Compares what was read with the user's hotstrings, before anything is
 * written.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/** The user's first hotstring of each trigger, and each category by its folded names. */
	function indexModel(data) {
		const existing = new Map();
		const categories = new Map();
		for (const section of data.sections || []) {
			for (const entry of section.entries || [])
				if (!existing.has(entry.trigger)) existing.set(entry.trigger, entry);
			categories.set(parts.foldName(section.description || section.name), section.name);
			categories.set(parts.foldName(section.name), section.name);
		}
		return { existing, categories, seen: new Map() };
	}

	/** New, duplicate or conflict: an item against the hotstring its trigger has. */
	function statusAgainst(item, other) {
		if (!other) return parts.STATUS.NEW;
		return other.output === item.output && (other.template === true) === item.template
			? parts.STATUS.DUPLICATE
			: parts.STATUS.CONFLICT;
	}

	/** What happens to a row unless the user decides otherwise: a snippet the source had off arrives off. */
	function defaultResolution(item, status) {
		return status === parts.STATUS.NEW && item.enabled === false
			? parts.RESOLUTION.OFF
			: parts.DEFAULT_RESOLUTION[status];
	}

	/** One planned row, compared with the user's hotstrings and the items before it. */
	function planRow(item, index, defaultCategory) {
		const name = item.category.length ? item.category.join(' / ') : defaultCategory;
		const before = index.existing.get(item.trigger);
		const earlier = index.seen.get(item.trigger);
		const status = statusAgainst(item, before || earlier);
		if (!earlier) index.seen.set(item.trigger, { output: item.output, template: item.template });
		return {
			item,
			status,
			category: { name, existing: index.categories.get(parts.foldName(name)) || null },
			against: before ? 'existing' : earlier ? 'import' : null,
			resolution: defaultResolution(item, status)
		};
	}

	/**
	 * Compares every parsed item with the user's hotstrings and with the items
	 * before it, and places it in a category.
	 * @param {Array<Object>} results - parse() results.
	 * @param {Object} data - The editor model { sections: [{ name, description, entries }] }.
	 * @param {Object} options - { defaultCategory: string } the category of items without a folder.
	 * @returns {Object} The plan { groups: [{ format, source, rows, skipped, warnings }] }.
	 */
	function plan(results, data, options) {
		if (!options || typeof options.defaultCategory !== 'string' || !options.defaultCategory)
			throw new Error('hotstring import: plan() needs a default category name');
		const index = indexModel(data);
		const groups = results.map((result) => {
			const { format, source } = result;
			if (!format)
				return {
					format: null,
					source,
					rows: [],
					skipped: [],
					warnings: [],
					diagnostic: result.diagnostic
				};
			const rows = result.items.map((item) => planRow(item, index, options.defaultCategory));
			return { format, source, rows, skipped: result.skipped, warnings: result.warnings };
		});
		return { groups };
	}

	Object.assign(parts, { plan });
})(HOTSTRING_IMPORT_PARTS);
