// tools/test/editor-package/compiler-import-action-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Compiler Imported Action Name Tests
 * DESCRIPTION:
 * An import leaves a dead key without action_id exactly when the compiler
 * derives the file's name, counting the names the dead keys before it took, a
 * dead key the file has no action for included.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadEditorPackage } = require('../lib/layout-editor-package.cjs');

const { IO } = loadEditorPackage();

/** A readable .keylayout of these keys (mac code, attributes), actions and terminators. */
function imported(keys, actions, terminators) {
	const xml = [
		'<?xml version="1.1" encoding="UTF-8"?>',
		'<keyboard group="126" id="-5" name="Names">',
		'<layouts><layout first="0" last="0" mapSet="m" modifiers="mods"/></layouts>',
		'<modifierMap id="mods" defaultIndex="0">',
		'<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>',
		'</modifierMap>',
		'<keyMapSet id="m"><keyMap index="0">',
		...keys.map(([code, attribute]) => `<key code="${code}" ${attribute}/>`),
		'</keyMap></keyMapSet><actions>',
		...Object.entries(actions).map(
			([id, whens]) =>
				`<action id="${id}">${whens
					.map(([state, result]) => `<when state="${state}" ${result}/>`)
					.join('')}</action>`
		),
		'</actions><terminators>',
		...Object.entries(terminators).map(
			([state, output]) => `<when state="${state}" output="${output}"/>`
		),
		'</terminators></keyboard>',
		''
	].join('\n');
	const doc = IO.convertImport(IO.importKeylayout(xml, 'demo', 'iso')).doc;
	return Object.fromEntries(doc.dead_keys.map((dead) => [dead.state || dead.id, dead.action_id]));
}

// Two dead keys ending in the same character: the second derives dead_<state>.
assert.deepEqual(
	imported(
		[
			[0, 'action="^"'],
			[1, 'action="dead_two"']
		],
		{ '^': [['none', 'next="one"']], dead_two: [['none', 'next="two"']] },
		{ one: '^', two: '^' }
	),
	{ one: undefined, two: undefined }
);

// A first dead key with a name of its own leaves its terminator to the second.
assert.deepEqual(
	imported(
		[
			[0, 'action="xx"'],
			[1, 'action="^"']
		],
		{ xx: [['none', 'next="one"']], '^': [['none', 'next="two"']] },
		{ one: '^', two: '^' }
	),
	{ one: 'xx', two: undefined }
);

// A state only another dead key enters takes its derived name too.
assert.deepEqual(
	imported(
		[
			[0, 'action="d"'],
			[1, 'action="dead_last"'],
			[2, 'action="q"']
		],
		{
			d: [['none', 'next="first"']],
			q: [
				['none', 'output="q"'],
				['first', 'next="chained"']
			],
			dead_last: [['none', 'next="last"']]
		},
		{ first: '^', chained: '~', last: '~' }
	),
	{ first: 'd', chained: undefined, last: undefined }
);

console.log('editor-package compiler-import-action-names: OK');
