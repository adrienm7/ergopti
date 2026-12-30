// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-dead-rules.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Dead Key Rules Typed by a Dead Key
 * DESCRIPTION:
 * A dead key rule may be answered by another dead key (input_dead_key) instead
 * of a text. The default layout has such rules: the tool must list them, and
 * « Remove » must take away that rule alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

const rulesOf = (page, id) => page.doc().dead_keys.find((entry) => entry.id === id).rules;

/** The « Dead keys » tool of the default layout with one dead key chosen. */
async function onDeadKey(id) {
	const page = await boot();
	await page.openTool('dead_keys');
	page.click(`#le-dead-keys [data-dead="${id}"]`);
	return page;
}

const removeButton = (page, index) => page.$$('#le-rules tr')[index].children[2].children[0];

for (const id of ['s1_circumflex', 's3_diaeresis']) {
	test(`${id} lists a rule typed by a dead key under that dead key's name`, async () => {
		const page = await onDeadKey(id);
		const rules = rulesOf(page, id);
		const index = rules.findIndex((rule) => rule.input_dead_key);
		assert.notEqual(index, -1);
		assert.ok(page.$('#le-board'), 'the board stays drawn');
		const rows = page.$$('#le-rules tr');
		assert.equal(rows.length, rules.length);
		const other = rules[index].input_dead_key;
		const name = page.doc().dead_keys.find((entry) => entry.id === other).name || other;
		assert.equal(
			rows[index].children[0].textContent,
			page.t('layout_editor.board.dead_key', { name })
		);
	});

	test(`« Remove » on such a rule of ${id} takes that rule alone`, async () => {
		const page = await onDeadKey(id);
		const before = rulesOf(page, id);
		const index = before.findIndex((rule) => rule.input_dead_key);
		page.click(removeButton(page, index));
		assert.deepEqual(
			rulesOf(page, id),
			before.filter((rule, at) => at !== index)
		);
	});

	test(`« Remove » on a text rule of ${id} keeps the rules typed by a dead key`, async () => {
		const page = await onDeadKey(id);
		const before = rulesOf(page, id);
		const index = before.findIndex((rule) => rule.input !== undefined);
		page.click(removeButton(page, index));
		assert.deepEqual(
			rulesOf(page, id),
			before.filter((rule, at) => at !== index)
		);
	});
}
