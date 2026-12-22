// _shared/ui/hotstring_import/wizard/preview.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Preview
 * DESCRIPTION:
 * Draws the preview of every source before anything is written, and keeps the
 * reader's place when it is drawn again.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS */
(function (parts) {
	'use strict';

	const { state, t } = parts;

	/**
	 * Redraws the preview without losing the reader's place: the focus goes back
	 * to the control it was on, or to the nearest one of its kind left when the
	 * redraw removed it, and an opened disclosure stays open.
	 * @param {HTMLElement} container - The preview.
	 * @param {Array<Node>} children - Its new content.
	 */
	function redraw(container, children) {
		const focused = container.contains(document.activeElement) ? document.activeElement.id : null;
		const opened = [...container.querySelectorAll('details[open]')].map((details) => details.id);
		container.replaceChildren(...children);
		for (const id of opened) {
			const details = document.getElementById(id);
			if (details) details.open = true;
		}
		if (focused === null) return;
		const [, kind, index] = /^(.*?)(?:-(\d+))?$/.exec(focused);
		let target = document.getElementById(focused);
		for (let before = Number(index) - 1; !target && before >= 0; before--)
			target = document.getElementById(`${kind}-${before}`);
		(target || document.getElementById(parts.CHOOSE_FILES_ID)).focus();
	}

	function draw() {
		const container = document.getElementById('import-groups');
		const hotstringSources = state.sources.filter((entry) => !entry.remap);
		redraw(container, [
			...[parts.drawAdvice()].filter(Boolean),
			...state.planned.groups.map((group, index) =>
				parts.drawGroup(group, state.sources.indexOf(hotstringSources[index]))
			),
			...state.sources.filter((entry) => entry.remap).map((entry) => parts.drawRemapGroup(entry))
		]);
		const count = state.planned.groups.reduce(
			(total, group) =>
				total +
				group.rows.filter((row) => row.status === 'new' || row.resolution !== 'keep').length,
			0
		);
		const confirm = document.getElementById('import-confirm');
		confirm.disabled = count === 0;
		confirm.textContent = count ? t('import.confirm', { count }) : t('import.nothing');
	}

	Object.assign(parts, { draw });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
