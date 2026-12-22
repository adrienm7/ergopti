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
				other: entry.triggers[1] || '',
				word: entry.word || '',
				suggestion: entry.suggestion || ''
			};
			return el('li', {}, [
				el('span', { text: t('import.advice.' + entry.code, values) + ' ' }),
				parts.adviceAction(entry, `import-advice-${index}`, values)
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
