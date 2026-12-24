// packages/layout/generator/tests/common/unit/lib/model-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: Tables Model Fixtures
 * DESCRIPTION:
 * The smallest valid keyboard tables model, and a richer one with the matching
 * layout the independent reader would report, written by hand so that no test
 * takes an expected value from the code it checks.
 * ==============================================================================
 */

'use strict';

/** A minimal valid model; `over` replaces or adds top-level sections. */
function baseModel(over = {}) {
	return {
		format: 'ergopti-kbd-tables',
		version: 1,
		dll_name: 'ergopti',
		layout_text: 'Ergopti',
		locale_name: 'fr-FR',
		lcid: '040c',
		columns: [0, 1],
		keys: [],
		dead_keys: [],
		...over
	};
}

/** A minimal valid key of a two-column model. */
function baseKey(over = {}) {
	return { vk: 0x41, attributes: 0, cells: [{ char: 0x61 }, { char: 0x41 }], ...over };
}

module.exports = { baseModel, baseKey };
