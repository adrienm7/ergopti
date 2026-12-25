// tools/test/editor-package/sourceio-import-state-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Import Free State Tests
 * DESCRIPTION:
 * An added dead key gives way on a name only where the file really uses it: it
 * keeps an action name of its own, and takes the first free state.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { IO } = loadEditorPackage();

/** A file with two dead keys, whose second state is the one first tried for "extra". */
const XML = [
	'<?xml version="1.1" encoding="UTF-8"?>',
	'<keyboard group="126" id="-5" name="Plain">',
	'<layouts><layout first="0" last="0" mapSet="m" modifiers="mods"/></layouts>',
	'<modifierMap id="mods" defaultIndex="0">',
	'<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>',
	'</modifierMap>',
	'<keyMapSet id="m"><keyMap index="0"><key code="0" action="d"/><key code="1" action="e"/>',
	'</keyMap></keyMapSet>',
	'<actions><action id="d"><when state="none" next="circ"/></action>',
	'<action id="e"><when state="none" next="extra_2"/></action></actions>',
	'<terminators><when state="circ" output="^"/><when state="extra_2" output="~"/></terminators>',
	'</keyboard>',
	''
].join('\n');

const doc = JSON.parse(JSON.stringify(IO.importKeylayout(XML, 'demo', 'iso')));
doc.dead_keys = [{ id: 'extra', state: 'circ', action_id: 'own', terminator: '*', rules: [] }];
assert.equal(IO.check(doc).ok, true);
const added = IO.convertImport(doc).doc.dead_keys.find((dead) => dead.id === 'extra');
assert.equal(added.state, 'extra_3', 'the first state no dead key of the file has');
assert.equal(added.action_id, 'own', 'a name the file does not use is kept');

doc.dead_keys[0].action_id = 'e';
const renamed = IO.convertImport(doc).doc.dead_keys.find((dead) => dead.id === 'extra');
assert.equal(renamed.action_id, undefined, 'the name of the second dead key of the file');

console.log('editor-package sourceio-import-state-names: OK');
