// _shared/ui/hotstring_import/wizard/dialog.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Dialog
 * DESCRIPTION:
 * Builds the dialog once: a labelled dialog that keeps the focus (the editor's
 * openModal), native controls, and a status line every change is announced in.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, HotstringEditorPort */
(function (parts) {
	'use strict';

	const { el, state, t } = parts;

	/** Undo, close and import. */
	function footer() {
		return el('footer', { className: 'modal-foot' }, [
			parts.button(t('import.undo'), parts.onUndo, {
				id: 'import-undo',
				className: 'btn btn-s',
				hidden: true
			}),
			parts.button(HotstringEditorPort.t('common.close'), () => parts.close(), {
				className: 'btn btn-s'
			}),
			parts.button(t('import.nothing'), parts.onConfirm, {
				id: 'import-confirm',
				className: 'btn btn-p',
				disabled: true
			})
		]);
	}

	/** Escape closes the dialog, unless it cancels a character being composed. */
	function onKeydown(event) {
		if (event.key === 'Escape' && !event.isComposing && event.keyCode !== 229) parts.close();
	}

	function build() {
		if (state.built) return;
		state.built = true;
		const section = el(
			'section',
			{
				className: 'modal import-modal',
				role: 'dialog',
				'aria-modal': 'true',
				'aria-labelledby': 'import-title'
			},
			[
				el('h2', { id: 'import-title', text: t('import.title') }),
				el('p', { className: 'import-intro', text: t('import.intro') }),
				el('section', {
					id: 'import-detected',
					className: 'import-detected',
					'aria-labelledby': 'import-detected-title'
				}),
				parts.sourcePickers(),
				parts.pasteBox(),
				parts.whereToFind(),
				parts.categoryField(),
				el('div', { id: 'import-groups' }),
				el('p', { id: 'import-status', className: 'import-status', role: 'status' }),
				footer()
			]
		);
		document.body.append(
			el('div', { className: 'overlay', id: parts.MODAL_ID, on: { keydown: onKeydown } }, [section])
		);
	}

	Object.assign(parts, { build });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
