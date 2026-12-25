// tools/test/editor-package/sourceio-import-shared-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Import Shared Names Tests
 * DESCRIPTION:
 * A dead key added beside an imported file may use a state or action name the
 * file's own dead key has, under another id. Converting the import keeps both
 * dead keys, and the result still compiles.
 *
 * ROOT CAUSE ENCODED: once a conversion carried the added dead keys, only their
 * ids were compared with the file's, so a shared state name made a conversion
 * that used to succeed refuse the whole document.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { IO } = loadEditorPackage();

// One key entering the dead state "circ", whose terminator is "^".
const XML = [
	'<?xml version="1.1" encoding="UTF-8"?>',
	'<keyboard group="126" id="-5" name="Plain">',
	'<layouts><layout first="0" last="0" mapSet="m" modifiers="mods"/></layouts>',
	'<modifierMap id="mods" defaultIndex="0">',
	'<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>',
	'</modifierMap>',
	'<keyMapSet id="m"><keyMap index="0"><key code="0" action="d"/><key code="1" output="s"/>',
	'</keyMap></keyMapSet>',
	'<actions><action id="d"><when state="none" next="circ"/></action></actions>',
	'<terminators><when state="circ" output="^"/></terminators>',
	'</keyboard>',
	''
].join('\n');

const added = (names) => {
	const doc = JSON.parse(JSON.stringify(IO.importKeylayout(XML, 'demo', 'iso')));
	doc.dead_keys = [{ id: 'mine', terminator: '~', rules: [{ input: 's', text: 'ŝ' }], ...names }];
	return doc;
};

// ================================
// ======= 1/ Shared names ========
// ================================

for (const [label, names] of [
	['the state of the file', { state: 'circ' }],
	['the action of the file', { action_id: 'd' }],
	['both', { state: 'circ', action_id: 'd' }]
]) {
	const doc = added(names);
	assert.equal(IO.check(doc).ok, true, `${label}: the preserved document is valid`);
	for (const convert of [IO.convertImport, IO.approximateImport]) {
		const { doc: result, lost } = convert(doc);
		// The two converters name the file's dead key differently; the added one keeps its id.
		assert.equal(result.dead_keys.length, 2, `${label}: both dead keys are kept`);
		assert.equal(result.dead_keys[1].id, 'mine', `${label}: the added one follows the file's`);
		assert.ok(!lost.includes('keylayout_added_records'), `${label}: nothing is reported lost`);
		const xml = IO.keylayoutFile(result, 'iso').text;
		assert.ok(xml.includes('output="^"') && xml.includes('output="~"'), `${label}: it compiles`);
	}
}

console.log('editor-package sourceio-import-shared-names: OK');
