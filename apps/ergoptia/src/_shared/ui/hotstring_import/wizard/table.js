// _shared/ui/hotstring_import/wizard/table.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Groups and Tables
 * DESCRIPTION:
 * What the group of a source is made of, whatever it holds: its section, its
 * header and its table.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS */
(function (parts) {
	'use strict';

	const { el, state, t } = parts;

	/** The section of one source, named by its title. */
	function groupSection(titleId, children) {
		return el('section', { className: 'import-group', 'aria-labelledby': titleId }, children);
	}

	/** The button that takes a source out of the import. */
	function removeButton(entry, index) {
		const label = t('import.remove_source');
		return parts.button(
			label,
			() => {
				state.sources.splice(state.sources.indexOf(entry), 1);
				parts.refresh();
			},
			{ id: `import-remove-${index}`, 'aria-label': `${label} ${entry.source.name}` }
		);
	}

	/**
	 * A table that scrolls inside its group, reachable by keyboard.
	 * @param {string} name - Its accessible name.
	 * @param {string[]} columns - The headers.
	 * @param {Array<HTMLElement>} rows - The rows.
	 * @returns {HTMLElement} The table in its scrolling box.
	 */
	function table(name, columns, rows) {
		const head = el(
			'tr',
			{},
			columns.map((text) => el('th', { scope: 'col', text }))
		);
		return el(
			'div',
			{ className: 'import-table-wrap', tabindex: '0', role: 'group', 'aria-label': name },
			[el('table', { className: 'import-table' }, [el('thead', {}, [head]), el('tbody', {}, rows)])]
		);
	}

	/** A text the user reads and copies: a report, a TOML fragment. */
	function report(name, text) {
		return el('pre', { className: 'import-report', tabindex: '0', 'aria-label': name }, [text]);
	}

	Object.assign(parts, { groupSection, removeButton, table, report });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
