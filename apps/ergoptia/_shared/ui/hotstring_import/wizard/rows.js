// _shared/ui/hotstring_import/wizard/rows.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Rows of a Source
 * DESCRIPTION:
 * The table of a source's hotstrings: new, already there or in conflict, with
 * the choice a conflict needs, the category and the translations to check.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, HotstringEditorPort */
(function (parts) {
	'use strict';

	const { el, t } = parts;

	const OUTPUT_PREVIEW_CHARS = 80;
	// Each id has its import.col.* or import.resolution.* key.
	const ROW_COLUMNS = ['status', 'trigger', 'output', 'category', 'resolution'];
	const RESOLUTIONS = ['keep', 'replace', 'rename'];

	/** The choice of a row that conflicts. */
	function resolutionField(row, id) {
		if (row.status === 'new') return el('span', { text: '—' });
		const change = (event) => {
			row.resolution = event.target.value;
			parts.draw();
		};
		const options = RESOLUTIONS.map((value) =>
			el('option', {
				value,
				selected: row.resolution === value,
				text: t('import.resolution.' + value)
			})
		);
		// The visible label repeats the column's name: at a high zoom the
		// header row is off screen. The trigger tells the lists apart.
		return el('label', { for: id, className: 'import-resolution' }, [
			`${t('import.col.resolution')} `,
			el('span', { className: 'theme-sr-only', text: row.item.trigger }),
			el('select', { id, on: { change } }, options)
		]);
	}

	/** The output of an item, shortened, its braces as typed and not as their {{} escapes. */
	function shownOutput(item) {
		const shown = item.template ? item.output : item.output.replace(/\{([{}])\}/g, '$1');
		return shown.length > OUTPUT_PREVIEW_CHARS ? shown.slice(0, OUTPUT_PREVIEW_CHARS) + '…' : shown;
	}

	/** The category a row goes to: an existing one by its title, or a new one. */
	function categoryName({ existing, name }) {
		if (!existing) return t('import.category_new', { name });
		const section = HotstringEditorPort.data().sections.find((known) => known.name === existing);
		return (section && section.description) || existing;
	}

	function rowsTable(group, groupIndex) {
		const rows = group.rows.map((row, rowIndex) => {
			const place = row.against === 'import' ? ` (${t('import.against_import')})` : '';
			const checks = row.item.lookalikes.map((code) =>
				el('li', { text: t('import.lookalike.' + code) })
			);
			return el(
				'tr',
				{ className: `import-row ${row.status}`, 'data-importRow': `${groupIndex}:${rowIndex}` },
				[
					el('td', { text: t('import.status.' + row.status) + place }),
					el('th', { scope: 'row' }, [el('code', { text: row.item.trigger })]),
					el('td', {}, [
						el('code', { text: shownOutput(row.item) }),
						checks.length ? el('ul', { className: 'import-checks' }, checks) : null
					]),
					el('td', { text: categoryName(row.category) }),
					el('td', {}, [resolutionField(row, `import-resolution-${groupIndex}-${rowIndex}`)])
				]
			);
		});
		const columns = ROW_COLUMNS.map((column) => t('import.col.' + column));
		return parts.table(group.source, columns, rows);
	}

	Object.assign(parts, { rowsTable });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
