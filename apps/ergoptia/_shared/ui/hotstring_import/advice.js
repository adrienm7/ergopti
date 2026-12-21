// _shared/ui/hotstring_import/advice.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Advice
 * DESCRIPTION:
 * What a migration teaches beyond the import itself (maintainer, 2026-12-21,
 * from the testimonials of users who carried years of snippets): duplicates
 * to clean up and triggers that will fire at the wrong time, each with a
 * better trigger to consider. It reads a plan (core.js plan()) and the
 * user's hotstrings, and never changes either: the dialog shows the advice
 * and the user decides.
 *
 * FEATURES & RATIONALE:
 * 1. Duplicates: the same text under several triggers (in the import, or
 *    already in Ergoptia), and near-duplicates whose texts differ only by
 *    case, spacing or final punctuation.
 * 2. Wrong-time triggers: a word trigger that is a common French or English
 *    word fires whenever that word is typed; an instant trigger that starts
 *    a common word fires inside it. The word list is the frequent words of
 *    the shipped dictionaries (_shared/dictionary/data/dictionaries), above
 *    the frequency of import_sources.json [advice], generated into
 *    _shared/ui/_generated/hotstring_import_words.js.
 * 3. Better triggers: Ergoptia's own convention ends a trigger with the
 *    magic key (★), which no word contains; a too-short instant trigger is
 *    flagged too.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT */
HOTSTRING_IMPORT.registerAdvisor(function advise(planned, data, words, settings) {
	'use strict';

	const ADVICE = HOTSTRING_IMPORT.ADVICE;
	const advice = [];
	const fold = (text) =>
		String(text)
			.normalize('NFC')
			.toLowerCase()
			.replace(/\s+/g, ' ')
			.replace(/[\s.!?…,;:]+$/u, '')
			.trim();
	const letters = (trigger) => trigger.toLowerCase().replace(/[^\p{L}]/gu, '');

	// The texts of everything the user would have after the import.
	const owners = new Map();
	const exact = new Map();
	const note = (map, key, entry) => {
		if (!map.has(key)) map.set(key, []);
		map.get(key).push(entry);
	};
	for (const section of data.sections || [])
		for (const entry of section.entries || []) {
			note(exact, entry.output, { trigger: entry.trigger, from: 'existing' });
			note(owners, fold(entry.output), {
				trigger: entry.trigger,
				from: 'existing',
				output: entry.output
			});
		}
	planned.groups.forEach((group) =>
		group.rows.forEach((row) => {
			if (row.status === HOTSTRING_IMPORT.STATUS.DUPLICATE) return;
			note(exact, row.item.output, { trigger: row.item.trigger, from: 'import' });
			note(owners, fold(row.item.output), {
				trigger: row.item.trigger,
				from: 'import',
				output: row.item.output
			});
		})
	);
	for (const [output, list] of exact) {
		const triggers = [...new Set(list.map((entry) => entry.trigger))];
		if (triggers.length > 1 && list.some((entry) => entry.from === 'import'))
			advice.push({ code: ADVICE.SAME_TEXT, triggers, output });
	}
	for (const list of owners.values()) {
		const outputs = [...new Set(list.map((entry) => entry.output))];
		if (outputs.length > 1 && list.some((entry) => entry.from === 'import'))
			advice.push({
				code: ADVICE.NEAR_DUPLICATE,
				triggers: [...new Set(list.map((entry) => entry.trigger))],
				output: outputs[0]
			});
	}

	// Triggers that fire at the wrong time.
	const prefixes = new Map();
	for (const word of words)
		for (let end = settings.prefix_min_letters; end < word.length; end++) {
			const prefix = word.slice(0, end);
			if (!prefixes.has(prefix)) prefixes.set(prefix, word);
		}
	planned.groups.forEach((group) =>
		group.rows.forEach((row) => {
			const { trigger, flags } = row.item;
			const bare = letters(trigger);
			const suggestion = trigger + settings.magic_key;
			if (bare !== trigger.toLowerCase() || !bare) {
				if (flags.auto_expand && trigger.length < settings.short_instant_trigger_letters)
					advice.push({ code: ADVICE.SHORT_INSTANT, triggers: [trigger], suggestion });
				return;
			}
			if (words.has(bare))
				advice.push({ code: ADVICE.COMMON_WORD, triggers: [trigger], word: bare, suggestion });
			else if (flags.auto_expand && prefixes.has(bare))
				advice.push({
					code: ADVICE.PREFIX_OF_WORD,
					triggers: [trigger],
					word: prefixes.get(bare),
					suggestion
				});
			else if (flags.auto_expand && trigger.length < settings.short_instant_trigger_letters)
				advice.push({ code: ADVICE.SHORT_INSTANT, triggers: [trigger], suggestion });
		})
	);
	return advice;
});
