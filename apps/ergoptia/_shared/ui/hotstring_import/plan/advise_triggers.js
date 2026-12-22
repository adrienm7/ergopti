// _shared/ui/hotstring_import/plan/advise_triggers.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Advice on Triggers
 * DESCRIPTION:
 * Finds the triggers that would fire at the wrong time: a common word, the
 * start of one, or a very short instant trigger, each with the magic key to
 * add.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/** The first word of the list each prefix starts. */
	function wordPrefixes(words, minimum) {
		const prefixes = new Map();
		for (const word of words)
			for (let end = minimum; end < word.length; end++) {
				const prefix = word.slice(0, end);
				if (!prefixes.has(prefix)) prefixes.set(prefix, word);
			}
		return prefixes;
	}

	/** Why a trigger would fire at the wrong time: { code, word? }, or null. */
	function riskOf({ trigger, flags }, words, prefixes, settings) {
		const bare = trigger.toLowerCase().replace(/[^\p{L}]/gu, '');
		const isWord = bare !== '' && bare === trigger.toLowerCase();
		if (isWord && words.has(bare)) return { code: parts.ADVICE.COMMON_WORD, word: bare };
		if (!flags.auto_expand) return null;
		if (isWord && prefixes.has(bare))
			return { code: parts.ADVICE.PREFIX_OF_WORD, word: prefixes.get(bare) };
		return trigger.length < settings.short_instant_trigger_letters
			? { code: parts.ADVICE.SHORT_INSTANT }
			: null;
	}

	/**
	 * The advice on triggers that fire at the wrong time.
	 * @param {Object} planned - plan() result.
	 * @param {Set<string>} words - The common words.
	 * @param {Object} settings - The advice settings.
	 * @returns {Array<Object>} { code, triggers, word?, suggestion }.
	 */
	function adviseTriggers(planned, words, settings) {
		const prefixes = wordPrefixes(words, settings.prefix_min_letters);
		return (
			planned.groups
				.flatMap((group) => group.rows)
				// A row left out, or turned off, fires nowhere.
				.filter(
					({ resolution }) => ![parts.RESOLUTION.LEAVE, parts.RESOLUTION.OFF].includes(resolution)
				)
				.map(({ item }) => ({ item, risk: riskOf(item, words, prefixes, settings) }))
				.filter(({ risk }) => risk)
				.map(({ item, risk }) => ({
					...risk,
					triggers: [item.trigger],
					suggestion: item.trigger + settings.magic_key
				}))
		);
	}

	Object.assign(parts, { adviseTriggers });
})(HOTSTRING_IMPORT_PARTS);
