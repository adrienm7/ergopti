// _shared/ui/hotstring_import/plan/advise_texts.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Advice on Texts
 * DESCRIPTION:
 * Finds the texts the user would have under several triggers after the import:
 * the same text, or one that differs by its case, spacing or final punctuation
 * only.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	const fold = (text) =>
		String(text)
			.normalize('NFC')
			.toLowerCase()
			.replace(/\s+/g, ' ')
			.replace(/[\s.!?…,;:]+$/u, '')
			.trim();

	/** Every hotstring the user would have after the import, its own first. */
	function hotstringsAfter(planned, data) {
		const existing = (data.sections || []).flatMap((section) =>
			(section.entries || []).map(({ trigger, output }) => ({ trigger, output, from: 'existing' }))
		);
		const imported = planned.groups
			.flatMap((group) => group.rows)
			.filter(
				(row) => row.status !== parts.STATUS.DUPLICATE && row.resolution !== parts.RESOLUTION.LEAVE
			)
			.map(({ item }) => ({ trigger: item.trigger, output: item.output, from: 'import' }));
		return [...existing, ...imported];
	}

	/** The hotstrings that share a key, in order, when the import adds one of them. */
	function sharing(hotstrings, keyOf) {
		const groups = new Map();
		for (const entry of hotstrings) {
			const key = keyOf(entry);
			if (!groups.has(key)) groups.set(key, []);
			groups.get(key).push(entry);
		}
		return [...groups.values()].filter((list) => list.some((entry) => entry.from === 'import'));
	}

	const distinct = (list, field) => [...new Set(list.map((entry) => entry[field]))];

	/**
	 * The advice on texts typed by several triggers.
	 * @param {Object} planned - plan() result.
	 * @param {Object} data - The editor model.
	 * @returns {Array<Object>} { code, triggers, output }.
	 */
	function adviseTexts(planned, data) {
		const hotstrings = hotstringsAfter(planned, data);
		const same = sharing(hotstrings, (entry) => entry.output)
			.map((list) => ({ triggers: distinct(list, 'trigger'), output: list[0].output }))
			.filter(({ triggers }) => triggers.length > 1)
			.map((found) => ({ code: parts.ADVICE.SAME_TEXT, ...found }));
		const near = sharing(hotstrings, (entry) => fold(entry.output))
			.filter((list) => distinct(list, 'output').length > 1)
			.map((list) => ({
				code: parts.ADVICE.NEAR_DUPLICATE,
				triggers: distinct(list, 'trigger'),
				output: list[0].output
			}));
		return [...same, ...near];
	}

	Object.assign(parts, { adviseTexts });
})(HOTSTRING_IMPORT_PARTS);
