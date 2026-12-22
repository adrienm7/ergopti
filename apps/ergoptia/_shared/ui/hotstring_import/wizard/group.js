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

	/** A closed list of notes with their count, or nothing without a note. */
	function notes(id, title, texts) {
		if (!texts.length) return [];
		const items = texts.map((text) => el('li', { text }));
		return [
			el('details', { id }, [
				el('summary', { text: `${title} (${texts.length})` }),
				el('ul', {}, items)
			])
		];
	}

	/** The structure report of a source no reader recognized. */
	function diagnosticParts(diagnostic) {
		const text = JSON.stringify(diagnostic, null, 2);
		return [
			el('p', { text: t('import.diagnostic_hint') }),
			parts.report(t('import.diagnostic_title'), text),
			parts.button(t('import.copy_report'), () => parts.copy(text, t('import.copied')))
		];
	}

	/** The counts, the rows and the notes of a recognized source. */
	function recognizedParts(group, index) {
		const counts = { new: 0, duplicate: 0, conflict: 0, skipped: group.skipped.length };
		group.rows.forEach((row) => counts[row.status]++);
		const skipped = group.skipped.map(
			({ label, where, code, detail }) =>
				`${label || where} — ${t('import.skip.' + code)}${detail ? ' (' + detail + ')' : ''}`
		);
		const warnings = group.warnings.map(
			({ where, code }) => `${where} — ${t('import.warn.' + code)}`
		);
		return [
			el('p', { text: t('import.group_counts', counts) }),
			...(group.rows.length ? [parts.rowsTable(group, index)] : []),
			...notes(`import-skipped-${index}`, t('import.skipped_title'), skipped),
			...notes(`import-warnings-${index}`, t('import.warnings_title'), warnings)
		];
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
			...(group.format ? recognizedParts(group, index) : diagnosticParts(group.diagnostic))
		]);
	}

	Object.assign(parts, { drawGroup });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
