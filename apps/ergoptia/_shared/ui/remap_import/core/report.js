// _shared/ui/remap_import/core/report.js

/**
 * ==============================================================================
 * MODULE: Remap Import — Reports
 * DESCRIPTION:
 * Which reports a source gets, and the tap-hold sections the user reviews and
 * pastes.
 * ==============================================================================
 */

/* global REMAP_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * The reports a source gets: its hotstrings, its remaps, or both when the
	 * two readers share one file (an AutoHotkey script; the catalogue's
	 * same_file_as). Otherwise the better recognized kind wins: a remap file is
	 * reported, never imported as hotstrings.
	 * @param {Object} source - A HOTSTRING_IMPORT source.
	 * @param {Array<{id: string, score: number}>} hotstrings - HOTSTRING_IMPORT.detect(source).
	 * @param {function(string): Object} entryOf - HOTSTRING_IMPORT.catalogueEntry.
	 * @returns {{hotstrings: ?string, remaps: ?string}} The reader of each report; both null
	 *   for a source nothing recognizes.
	 */
	function reports(source, hotstrings, entryOf) {
		const remap = parts.detect(source)[0];
		const hotstring = hotstrings[0];
		if (!remap || !hotstring)
			return { hotstrings: hotstring ? hotstring.id : null, remaps: remap ? remap.id : null };
		if (entryOf(remap.id).same_file_as === hotstring.id)
			return { hotstrings: hotstring.id, remaps: remap.id };
		return remap.score > hotstring.score
			? { hotstrings: null, remaps: remap.id }
			: { hotstrings: hotstring.id, remaps: null };
	}

	/**
	 * The [tap_hold.keys.<id>] sections of the items that map, the last one of
	 * a key winning as in the source tools.
	 * @param {Array<Object>} items - Judged items.
	 * @returns {string} The TOML fragment ('' when nothing maps).
	 */
	function fragment(items) {
		const byKey = new Map();
		for (const item of items) if (item.maps) byKey.set(item.key, item.setting);
		const lines = [];
		for (const [key, setting] of byKey) {
			lines.push(`[tap_hold.keys.${key}]`);
			for (const [field, value] of Object.entries(setting))
				lines.push(`${field} = ${JSON.stringify(value)}`);
			lines.push('');
		}
		return lines.join('\n');
	}

	Object.assign(parts, { reports, fragment });
})(REMAP_IMPORT_PARTS);
