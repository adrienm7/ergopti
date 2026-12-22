// _shared/ui/hotstring_import/wizard/advice_actions.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Advice Actions
 * DESCRIPTION:
 * The button that follows an advice: it uses the suggested trigger, or leaves
 * out every trigger of a text but one.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS */
(function (parts) {
	'use strict';

	const { state, t } = parts;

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

	Object.assign(parts, { adviceAction });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
