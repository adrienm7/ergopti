// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-dead-add.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — « Add » on an Existing Dead Key
 * DESCRIPTION:
 * « Add » with the name of a dead key that already exists changes its terminator
 * only when one is typed. It used to erase the dead key's name each time, and its
 * terminator when the field was left empty.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');

const deadKey = (page, id) => plain(page.doc().dead_keys.find((entry) => entry.id === id));

/** The page opened on the default layout with its circumflex dead key named. */
async function openNamed() {
	const first = await boot();
	const source = first.source().replace('id = "s1_circumflex"\n', '$&name = "Hat"\n');
	const page = await boot({ host: { initial: source } });
	await page.openTool('dead_keys');
	const before = deadKey(page, 's1_circumflex');
	assert.equal(before.name, 'Hat');
	return { page, before };
}

async function add(page, id, terminator) {
	page.type('#le-dead-id', id);
	if (terminator !== undefined) page.type('#le-dead-terminator', terminator);
	page.click('#le-dead-add');
	await page.settle();
}

test('adding a dead key that exists keeps its name, terminator and rules', async () => {
	const { page, before } = await openNamed();
	await add(page, before.id);
	assert.deepEqual(deadKey(page, before.id), before);
});

test('a typed terminator replaces the old one and nothing else', async () => {
	const { page, before } = await openNamed();
	await add(page, before.id, '#');
	assert.deepEqual(deadKey(page, before.id), { ...before, terminator: '#' });
});
