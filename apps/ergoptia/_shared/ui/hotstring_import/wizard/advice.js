// _shared/ui/hotstring_import/wizard/advice.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Advice
 * DESCRIPTION:
 * The advice on the plan, each with the action that follows it: use the
 * suggested trigger, or import only one of several triggers of one text.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, HOTSTRING_IMPORT, HotstringEditorPort */
(function (parts) {
	'use strict';

	const { el, state, t } = parts;

	const TRIGGER_SEPARATOR = ' », « ';

	/** The imported rows of a plan that carry a trigger. */
	function rowsWith(trigger) {
		return state.planned.groups.flatMap((group) =>
			group.rows.filter((row) => row.item.trigger === trigger)
		);
	}

	/** Applies one advice, then says so. */
	function applied(change) {
		return () => {
			change();
			parts.refresh();
			parts.announce(t('import.advice.applied'));
		};
	}

	/** Uses the suggested trigger for every row of the trigger it replaces. */
	const useSuggestion = ({ triggers, suggestion }) => {
		for (const row of rowsWith(triggers[0])) state.renamed.set(row.item.key, suggestion);
	};

	/** Leaves out the rows of every trigger but the one kept. */
	const keepOnly = (keep, triggers) => {
		for (const row of triggers.filter((trigger) => trigger !== keep).flatMap(rowsWith))
			state.excluded.add(row.item.key);
	};

	/** The button that follows an advice. */
	function adviceAction(entry, id, values) {
		if (entry.suggestion)
			return parts.button(
				t('import.advice.use_suggestion', values),
				applied(() => useSuggestion(entry)),
				{ id }
			);
		// Keep the trigger the user already has, else the first one imported.
		const keep = entry.triggers.find((trigger) => !rowsWith(trigger).length) || entry.triggers[0];
		return parts.button(
			t('import.advice.keep_one', { trigger: keep }),
			applied(() => keepOnly(keep, entry.triggers)),
			{ id }
		);
	}

	/**
	 * The advice panel.
	 * @returns {?HTMLElement} The panel, or null without advice.
	 */
	function drawAdvice() {
		const advice = HOTSTRING_IMPORT.advise(state.planned, HotstringEditorPort.data());
		if (!advice.length) return null;
		const items = advice.map((entry, index) => {
			const values = {
				trigger: entry.triggers[0],
				triggers: entry.triggers.join(TRIGGER_SEPARATOR),
				word: entry.word || '',
				suggestion: entry.suggestion || ''
			};
			return el('li', {}, [
				el('span', { text: t('import.advice.' + entry.code, values) + ' ' }),
				adviceAction(entry, `import-advice-${index}`, values)
			]);
		});
		return el(
			'section',
			{ className: 'import-group import-advice', 'aria-labelledby': 'import-advice-title' },
			[
				el('h3', { id: 'import-advice-title', text: t('import.advice.title') }),
				el('p', { text: t('import.advice.hint') }),
				el('ul', {}, items)
			]
		);
	}

	Object.assign(parts, { drawAdvice });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
