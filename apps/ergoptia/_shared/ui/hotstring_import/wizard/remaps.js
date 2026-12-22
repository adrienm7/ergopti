// _shared/ui/hotstring_import/wizard/remaps.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard — Key Remaps
 * DESCRIPTION:
 * A remap file: what Ergoptia's tap-hold can reproduce, and why not the rest.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_WIZARD_PARTS, REMAP_IMPORT, REMAP_IMPORT_CATALOG */
(function (parts) {
	'use strict';

	const { el, state, t } = parts;

	// Each id has its import.remap.col.* key.
	const REMAP_COLUMNS = ['key', 'kind', 'result'];

	/** What becomes of one remap: the settings it maps to, or the reason it does not. */
	function resultText(item) {
		if (!item.maps) return t('import.remap_reason.' + item.reason);
		const setting = Object.entries(item.setting)
			.map(([field, value]) => `${field} = "${value}"`)
			.join(', ');
		return t('import.remap.maps', { setting });
	}

	function drawRemapGroup(entry) {
		const catalog = REMAP_IMPORT.catalogue(REMAP_IMPORT_CATALOG);
		const report = REMAP_IMPORT.parse(entry.source, catalog, entry.remap);
		const fragment = REMAP_IMPORT.fragment(report.items);
		const index = state.sources.indexOf(entry);
		const titleId = `import-title-${index}`;
		const rows = report.items.map((item) =>
			el('tr', { className: `import-row ${item.maps ? 'new' : 'duplicate'}` }, [
				el('th', { scope: 'row' }, [el('code', { text: item.key || item.where })]),
				el('td', { text: t('import.remap_kind.' + item.kind) }),
				el('td', { text: resultText(item) })
			])
		);
		const columns = REMAP_COLUMNS.map((column) => t('import.remap.col.' + column));
		const children = [
			el('header', { className: 'import-group-head' }, [
				el('h3', { id: titleId, text: `${entry.source.name} — ${t('import.remap.title')}` }),
				parts.removeButton(entry, index)
			]),
			el('p', { text: fragment ? t('import.remap.intro') : t('import.remap.none') }),
			parts.table(entry.source.name, columns, rows)
		];
		if (fragment)
			children.push(
				parts.report('tap_hold.toml', fragment),
				parts.button(t('import.remap.copy_fragment'), () =>
					parts.copy(fragment, t('import.remap.copied'))
				)
			);
		return parts.groupSection(titleId, children);
	}

	Object.assign(parts, { drawRemapGroup });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
