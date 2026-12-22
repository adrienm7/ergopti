// _shared/ui/hotstring_import/wizard/group.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — One Source
 * DESCRIPTION:
 * The preview of one source: its format, which can be changed, its counts, its
 * rows, what is not imported and why, and what could not be read. A source
 * nothing recognizes gets a structure report the user can copy and send.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, HOTSTRING_IMPORT */
(function (parts) {
	'use strict';

	const { el, state, t } = parts;

	/** The format of a source, detected or chosen. */
	function formatField(entry, id, chosen) {
		const change = (event) => {
			entry.format = event.target.value || null;
			parts.refresh();
		};
		const options = HOTSTRING_IMPORT.formats.map((format) =>
			el('option', {
				value: format.id,
				selected: format.id === chosen,
				text: HOTSTRING_IMPORT.catalogueEntry(format.id).name
			})
		);
		return el('select', { id, on: { change } }, [
			el('option', { value: '', text: t('import.format_unknown') }),
			...options
		]);
	}

	function drawGroup(group, index) {
		const titleId = `import-title-${index}`;
		const formatId = `import-format-${index}`;
		const entry = state.sources[index];
		const header = el('header', { className: 'import-group-head' }, [
			el('h3', { id: titleId, text: group.source }),
			el('label', { for: formatId, text: t('import.format_label') }),
			formatField(entry, formatId, group.format),
			parts.removeButton(entry, index)
		]);
		return parts.groupSection(titleId, [
			header,
			...(group.format
				? parts.recognizedParts(group, index)
				: parts.diagnosticParts(group.diagnostic))
		]);
	}

	Object.assign(parts, { drawGroup });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
