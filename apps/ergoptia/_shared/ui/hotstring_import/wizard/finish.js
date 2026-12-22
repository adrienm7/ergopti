// _shared/ui/hotstring_import/wizard/finish.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Import and Undo
 * DESCRIPTION:
 * Writes the planned import through the editor's own save, and takes it back
 * in one step while the window is open.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, HOTSTRING_IMPORT, HotstringEditorPort */
(function (parts) {
	'use strict';

	const { state, t } = parts;

	function onConfirm() {
		if (!state.planned) return;
		const applied = HOTSTRING_IMPORT.apply(
			state.planned,
			HotstringEditorPort.data(),
			HotstringEditorPort.compare
		);
		HotstringEditorPort.replace(applied.data);
		state.lastImport = applied;
		const { summary } = applied;
		state.sources = [];
		state.planned = null;
		state.renamed.clear();
		state.excluded.clear();
		document.getElementById('import-groups').replaceChildren();
		document.getElementById('import-undo').hidden = false;
		const confirm = document.getElementById('import-confirm');
		confirm.disabled = true;
		confirm.textContent = t('import.nothing');
		parts.announce(t('import.done', summary));
	}

	function onUndo() {
		if (!state.lastImport) return;
		const reverted = HOTSTRING_IMPORT.revert(
			HotstringEditorPort.data(),
			state.lastImport.changes,
			HotstringEditorPort.compare
		);
		HotstringEditorPort.replace(reverted.data);
		state.lastImport = null;
		document.getElementById('import-undo').hidden = true;
		parts.announce(
			reverted.edited ? t('import.undone_edited', { count: reverted.edited }) : t('import.undone')
		);
	}

	Object.assign(parts, { onConfirm, onUndo });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
