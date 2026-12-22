// _shared/ui/hotstring_import/wizard/found.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Where the Tools Keep Their Data
 * DESCRIPTION:
 * The tools the driver found on this computer, each with the folder to choose,
 * and the default data folders of every tool on this system. Nothing in them
 * is read before the user chooses it.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, HOTSTRING_IMPORT, HotstringEditorPort */
(function (parts) {
	'use strict';

	const { el, t } = parts;

	// A path reads left to right inside a right-to-left sentence (Unicode isolates).
	const isolated = (path) => `\u2066${path}\u2069`;

	/** The tools the driver found here, each with the folder or file to choose. */
	function drawDetected() {
		const found = HotstringEditorPort.importDetected()
			.map((entry) => ({ path: entry.path, tool: HOTSTRING_IMPORT.catalogueEntry(entry.id) }))
			.filter((entry) => entry.tool);
		const section = document.getElementById('import-detected');
		section.hidden = !found.length;
		if (!found.length) return section.replaceChildren();
		section.replaceChildren(
			el('h3', { id: 'import-detected-title', text: t('import.detected.title') }),
			el('p', { text: t('import.detected.hint') }),
			el(
				'ul',
				{},
				found.map(({ tool, path }) =>
					el('li', {}, [
						el('strong', { text: tool.name }),
						' ',
						el('code', { dir: 'ltr', text: path }),
						' ',
						parts.button(
							t('import.detected.copy_path'),
							() => parts.copy(path, t('import.detected.path_copied')),
							{
								'aria-label': `${t('import.detected.copy_path')} ${tool.name}`
							}
						)
					])
				)
			)
		);
	}

	/** The default data folders of the tools on this OS, from the catalogue. */
	function whereToFind() {
		const platform = HotstringEditorPort.platform();
		const items = HOTSTRING_IMPORT.formats.map((format) => {
			const row = HOTSTRING_IMPORT.catalogueEntry(format.id);
			const locations = (row.locations || {})[platform] || [];
			const shown = locations.map((location) =>
				[location.base === 'HOME' ? '~' : `%${location.base}%`.replace(/^%(XDG_\w+)%$/, '$$$1')]
					.concat(location.segments)
					.join('/')
			);
			return el('li', {
				text: shown.length
					? t('import.where_folder', { tool: row.name, path: shown.map(isolated).join(', ') })
					: t('import.where_export', { tool: row.name })
			});
		});
		return el('details', { className: 'import-where' }, [
			el('summary', { text: t('import.where_title') }),
			el('ul', {}, items)
		]);
	}

	Object.assign(parts, { drawDetected, whereToFind });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
