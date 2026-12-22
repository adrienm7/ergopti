// _shared/ui/hotstring_import/wizard/group_parts.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Content of a Source
 * DESCRIPTION:
 * What the preview of a source holds under its header: its counts, rows and
 * notes, or the structure report of a source nothing recognizes.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS */
(function (parts) {
	'use strict';

	const { el, t } = parts;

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

	Object.assign(parts, { diagnosticParts, recognizedParts });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
