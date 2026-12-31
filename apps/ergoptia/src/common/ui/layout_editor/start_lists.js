// packages/layout/editor/src/common/layout_editor/start_lists.js

/**
 * ==============================================================================
 * MODULE: Layout Editor « Start from » Lists
 * DESCRIPTION:
 * The layouts « Start from » offers, in groups: what the editor saved in the
 * app, the layouts the user keeps, the library. Pure: the page draws them.
 * ==============================================================================
 */

'use strict';

const LayoutEditorStart = (function () {
	/**
	 * What « Start from » lists, by display name: the sources the editor saved in
	 * the app, the layouts the user keeps, then the library. Each option value
	 * carries its group, so none takes a library id.
	 * @param {{file: string, name: string}[]} saved
	 * @param {{id: string, name: string}[]} own
	 * @param {{id: string, name: string}[]} library
	 * @returns {{id: string, entries: {value: string, id: string, name: string, layout: object}[]}[]}
	 */
	function groups(saved, own, library) {
		const group = (id, prefix, layouts, idOf) => ({
			id,
			entries: layouts
				.map((layout) => ({
					value: prefix + idOf(layout),
					id: idOf(layout),
					name: layout.name,
					layout
				}))
				.sort((a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: 'base' }))
		});
		return [
			group('saved', 'saved:', saved, (source) => source.file),
			group('own', 'own:', own, (layout) => layout.id),
			group('library', '', library, (layout) => layout.id)
		];
	}

	/** The groups that still hold a layout once searched by name, in their order. */
	function filter(lists, query) {
		const wanted = query.trim().toLowerCase();
		return lists
			.map(({ id, entries }) => ({
				id,
				entries: entries.filter(({ name }) => !wanted || name.toLowerCase().includes(wanted))
			}))
			.filter(({ entries }) => entries.length > 0);
	}

	/** The chosen option as { group, id, layout }, or null when none is. */
	function choice(lists, value) {
		for (const { id: group, entries } of lists) {
			const entry = entries.find((candidate) => candidate.value === value);
			if (entry) return { group, id: entry.id, layout: entry.layout };
		}
		return null;
	}

	return { groups, filter, choice };
})();
