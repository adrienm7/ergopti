// _shared/ui/hotstring_import/core/advisor.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Advice
 * DESCRIPTION:
 * Runs the advice reader (advice.js) on a plan with the word list of the page.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS, HOTSTRING_IMPORT_WORDS */
(function (parts) {
	'use strict';

	let advisor = null;
	let wordSet = null;

	/**
	 * Registers the advice reader (advice.js), once.
	 * @param {function(Object, Object, Set<string>, Object): Array<Object>} fn - (plan, model, words, settings).
	 */
	function registerAdvisor(fn) {
		if (advisor) throw new Error('hotstring import: the advisor is registered twice');
		advisor = fn;
	}

	/**
	 * The advice on a plan: duplicates to clean up and triggers that would fire
	 * at the wrong time, each with a better trigger to consider.
	 * @param {Object} planned - plan() result.
	 * @param {Object} data - The editor model.
	 * @returns {Array<Object>} { code, triggers, word?, suggestion?, output? }.
	 */
	function advise(planned, data) {
		if (!advisor) throw new Error('hotstring import: the page must load advice.js');
		const table = parts.dependency(
			() => (typeof HOTSTRING_IMPORT_WORDS !== 'undefined' ? HOTSTRING_IMPORT_WORDS : undefined),
			'HOTSTRING_IMPORT_WORDS'
		);
		if (!wordSet) wordSet = new Set(table.words);
		return advisor(planned, data, wordSet, table.settings);
	}

	Object.assign(parts, { registerAdvisor, advise });
})(HOTSTRING_IMPORT_PARTS);
