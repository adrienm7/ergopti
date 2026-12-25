// tools/test/analyzer-formats/analysis_panel.source.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Panel Edited Layout Test
 * DESCRIPTION:
 * The layout the panel analyses for an editor document: an ordinary source
 * through its ISO .keylayout, a source with levels of its own through its
 * layers, an imported .keylayout as it is, each with the repeat, magic and
 * tap-hold keys no .keylayout holds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shared, REPO_ROOT } = require('../../lib/paths.cjs');
const { rel } = require('../../lib/repo-paths.cjs');
const { studio } = require('./analysis_panel.page.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));

module.exports = async () => {
	const page = studio();
	const IO = page.get('LayoutSourceIO');
	const PANEL = page.module();
	const source = (name) => {
		const parsed = IO.parse(
			fs.readFileSync(shared('tests', 'corpus', 'layouts', 'source', name), 'utf8')
		);
		assert.ok(parsed.ok, name);
		return parsed.doc;
	};

	// An ordinary source: its .keylayout, named by the layout's name.
	const ordinary = PANEL.layoutFromEditorDoc(page.documentOf('qwerty', 'mine', 'My layout'));
	assert.equal(ordinary.name, 'My layout');
	assert.equal(ordinary.origin, 'user');
	assert.equal(ordinary.rows.KeyQ[0], 'q');
	assert.ok(!ordinary.levels, 'four levels');

	// Repeat and magic keys: the emulation takes them before the .keylayout.
	const keys = plain(PANEL.layoutFromEditorDoc(source('context_source.toml')));
	assert.equal(keys.origin, 'user');
	assert.ok(keys.context.IntlBackslash[0].repeat, 'the repeat key');
	assert.equal(keys.context.Quote[0].magic, 'sfb');
	assert.equal(keys.magic.sfb.rules[0].types, 'd');
	for (const [code, actions] of Object.entries(keys.context))
		actions.forEach((action, level) => {
			if (action) assert.ok(!(keys.rows[code] || [])[level], `${code} level ${level}`);
		});
	assert.equal(keys.rows.KeyA[0], 'a');

	// A key's own character under such a key is not typed; its other levels are.
	const both = source('context_source.toml');
	const layer = (id) => both.layers.find((each) => each.id === id);
	layer('base').keys.Quote = { magic: 'sfb', text: 'x' };
	if (!layer('shift'))
		both.layers.push({ id: 'shift', required: ['shift'], optional: [], keys: {} });
	layer('shift').keys.Quote = { text: 'Q' };
	const read2 = plain(PANEL.layoutFromEditorDoc(both));
	assert.equal(read2.context.Quote[0].magic, 'sfb');
	assert.ok(!read2.rows.Quote[0], 'the emulation takes the key first');
	assert.equal(read2.rows.Quote[1], 'Q');

	// Levels of its own, on held modifiers no .keylayout holds: every one kept.
	const neo = plain(PANEL.layoutFromEditorDoc(source('neo2_source.toml')));
	assert.equal(neo.origin, 'user');
	assert.ok(neo.levels.length > 4, `levels: ${neo.levels.length}`);
	assert.ok(neo.modifiers.mod3 && neo.modifiers.mod4);

	// A tap-hold on an ordinary source is analysed as a hold.
	const held = page.documentOf('qwerty');
	held.tap_holds = [{ key: 'Space', hold_layer: 'shift', tap: { text: ' ' }, threshold_ms: 180 }];
	const withHold = plain(PANEL.layoutFromEditorDoc(held));
	assert.ok(withHold.modifiers.hold_shift.tap_keys.includes('Space'));

	// An imported .keylayout is analysed as it types.
	const xml = fs.readFileSync(
		path.join(REPO_ROOT, rel('layouts.registry', 'bepo', 'bepo.keylayout')),
		'utf8'
	);
	const imported = IO.importKeylayout(xml, 'imported', 'iso');
	const read = PANEL.layoutFromEditorDoc(imported);
	assert.equal(read.name, imported.layout.name);
	assert.equal(read.origin, 'user');
	assert.equal(read.rows.KeyQ[0], 'b');
	assert.ok(!read.context);

	// What the panel publishes for the other pages.
	assert.equal(PANEL.DELTA_EPSILON, 0.005);
	assert.deepEqual(plain(PANEL.PANEL_METRICS), plain(page.get('LAYOUT_ANALYSIS_RANKING').METRICS));
};
