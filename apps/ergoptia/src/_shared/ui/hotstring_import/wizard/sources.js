// _shared/ui/hotstring_import/wizard/sources.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Sources
 * DESCRIPTION:
 * Files each source with the reports it gets: its hotstrings, its key remaps,
 * or both.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, HOTSTRING_IMPORT, REMAP_IMPORT */
(function (parts) {
	'use strict';

	const { state, t } = parts;

	/**
	 * Reads one source and files its reports: one, or both when the source
	 * holds hotstrings and remaps.
	 * @param {string} name - The source's name.
	 * @param {function(): Promise<Array<{path: string, bytes: Uint8Array}>>} read - Reads its files.
	 */
	async function addSource(name, read) {
		try {
			const source = HOTSTRING_IMPORT.makeSource(name, await read());
			const reports = REMAP_IMPORT.reports(
				source,
				HOTSTRING_IMPORT.detect(source),
				HOTSTRING_IMPORT.catalogueEntry
			);
			if (reports.hotstrings || !reports.remaps)
				state.sources.push({ source, format: reports.hotstrings, remap: null });
			if (reports.remaps) state.sources.push({ source, format: null, remap: reports.remaps });
		} catch (_) {
			state.unread.push(name);
		}
	}

	/** Shows the preview of what was just read, and says so. */
	function sourcesRead() {
		parts.refresh();
		const read = new Set(state.sources.map((entry) => entry.source)).size;
		parts.announce(
			state.unread.length
				? state.unread.map((name) => t('import.read_error', { name })).join(' ')
				: t('import.read_done', { count: read })
		);
		state.unread = [];
	}

	Object.assign(parts, { addSource, sourcesRead });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
