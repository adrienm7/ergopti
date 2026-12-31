// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-system-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — A Key Each System Names Its Own Way
 * DESCRIPTION:
 * Where the page knows no system (the website), the Win or Cmd key is named as
 * each system names it, never by its code; where it knows one, by that one. The
 * modifier panel suggests a key the drivers see.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { shared } = require('../../lib/paths.cjs');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

const spoken = (page, code) =>
	page
		.get(`#le-board [data-code="${code}"] .keyviz-button`)
		.getAttribute('aria-label')
		.split(':')[0];

test('the website names both keys by every system', async () => {
	const page = await boot();
	assert.equal(spoken(page, 'MetaLeft'), 'Win / ⌘ / Super');
	assert.equal(spoken(page, 'MetaRight'), 'Win / ⌘ / Super');
});

test('a system chosen names them alone', async () => {
	const page = await boot();
	page.choose('#le-scope', 'windows');
	assert.equal(spoken(page, 'MetaLeft'), 'Win');
	page.choose('#le-scope', 'macos');
	assert.equal(spoken(page, 'MetaLeft'), '⌘');
});

test('the modifier suggested is a key of the shared registry', async () => {
	const page = await boot();
	await page.openTool('modifiers');
	const { keys } = require(shared('layouts', 'data', 'keycodes', 'physical_keys.json'));
	const suggested = page.get('#le-mod-keys').getAttribute('placeholder');
	assert.ok(Object.keys(keys).includes(suggested), `${suggested} is seen by no driver`);
});
