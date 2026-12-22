// _shared/ui/hotstring_import/wizard/ways_in.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Ways In
 * DESCRIPTION:
 * The parts of the dialog that take the exports: the drop zone with its two
 * pickers, the box to paste one, and the default category.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, HotstringEditorPort */
(function (parts) {
	'use strict';

	const { el, t } = parts;

	/** A hidden picker of files, or of one folder. */
	function picker(id, label, folder) {
		return el('input', {
			type: 'file',
			id,
			multiple: true,
			webkitdirectory: folder,
			hidden: true,
			'aria-label': label,
			on: { change: parts.onPicked }
		});
	}

	/** The drop zone and its two buttons. */
	function sourcePickers() {
		const fileInput = picker('import-files', t('import.choose_files'), false);
		const folderInput = picker('import-folder', t('import.choose_folder'), true);
		const className = 'btn btn-s';
		return el(
			'div',
			{
				id: 'import-drop',
				className: 'import-drop',
				on: { dragover: parts.onDragOver, dragleave: parts.onDragLeave, drop: parts.onDrop }
			},
			[
				el('p', { text: t('import.drop') }),
				el('div', { className: 'import-actions' }, [
					parts.button(
						t('import.choose_files'),
						() => HotstringEditorPort.pickFiles() || fileInput.click(),
						{
							id: parts.CHOOSE_FILES_ID,
							className
						}
					),
					// Dropping a folder works everywhere; its picker needs the input.
					parts.button(t('import.choose_folder'), () => folderInput.click(), {
						className,
						hidden: HotstringEditorPort.hostPicksFiles()
					})
				]),
				fileInput,
				folderInput
			]
		);
	}

	/** The box to paste an export in. */
	function pasteBox() {
		return el('details', { className: 'import-paste' }, [
			el('summary', { text: t('import.paste_label') }),
			el('label', {
				for: 'import-paste-text',
				className: 'theme-sr-only',
				text: t('import.paste_label')
			}),
			el('textarea', { id: 'import-paste-text', rows: '6', spellcheck: 'false' }),
			parts.button(t('import.paste_read'), parts.onPasted, { className: 'btn btn-s' })
		]);
	}

	/** The category of the snippets their source files in none. */
	function categoryField() {
		return el('div', { className: 'fg' }, [
			el('label', { for: 'import-category', text: t('import.default_category_label') }),
			el('input', {
				id: 'import-category',
				type: 'text',
				value: t('import.default_category'),
				on: { change: parts.refresh }
			})
		]);
	}

	Object.assign(parts, { sourcePickers, pasteBox, categoryField });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
