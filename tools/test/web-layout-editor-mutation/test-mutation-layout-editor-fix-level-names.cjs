// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-level-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Level Names in Spoken Keys
 * DESCRIPTION:
 * A usual level (base, Shift, AltGr, Shift + AltGr) is named as its tab names
 * it wherever a layer is said in words, such as a key's accessible name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

test('a key says each usual level by its level name', async () => {
	const page = await boot();
	const name = page.get('#le-board [data-code="KeyD"] .keyviz-button').getAttribute('aria-label');
	for (const level of ['base', 'shift']) {
		const said = page.t(`layout_editor.fill.level.${level}`);
		assert.ok(name.includes(`. ${said} `) || name.includes(`, ${said} `), name);
	}
});
