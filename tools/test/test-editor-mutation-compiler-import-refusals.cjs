// tools/test/test-editor-mutation-compiler-import-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (import refusals)
 * DESCRIPTION:
 * Refused .keylayout files and the hardware layouts of one, against the
 * refusals that {format}/schema/layout-source-format.md
 * defines (« Structured import »).
 *
 * FEATURES & RATIONALE:
 * 1. Package sources in this realm (lib/layout-editor-package.cjs), so a
 *    mutation run on the compiler reaches these assertions.
 * 2. Fixtures written here, one per rule: a registry file would exercise the
 *    refusals and the name collisions too rarely.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Compiler, TABLES, refuses } = require('./lib/editor-mutation-compiler.cjs');
const {
	act,
	action,
	key,
	map,
	selected,
	keylayout,
	read
} = require('./lib/editor-mutation-compiler-keylayout.cjs');

// ==================================
// ======= 1/ Import refusals =======
// ==================================

{
	const text = keylayout({});
	refuses(
		() => Compiler.importStructured(text, 'kb', 'jis', TABLES),
		'source_invalid',
		'convention'
	);
	refuses(
		() => Compiler.importStructured(`<!entity x "y">${text}`, 'kb', 'iso', TABLES),
		'source_xml_entity',
		'keylayout'
	);
	assert.equal(
		Compiler.importStructured(`<!ENTITYX>${text}`, 'kb', 'iso', TABLES).layout.id,
		'kb',
		'another declaration declares no entity'
	);
	refuses(() => read({ layouts: '' }), 'source_keylayout', 'keylayout_no_layout');
	refuses(
		() => read({ selects: [selected(0, 'hyper')] }),
		'source_keylayout',
		'keylayout_modifier_token'
	);
	// A reader error without a code of its own is named by its message.
	assert.throws(() => read({ maps: [map(0, [key(0, '&#x110000;')])] }), {
		code: 'source_keylayout',
		path: /1114112/
	});
	refuses(
		() => read({ defaultIndex: 1 }),
		'source_import_default_index',
		'modifier_map.default_index'
	);
	const refusedAction = (code, ...actions) => refuses(() => read({ actions }), code, 'x');
	refusedAction('source_import_action_without_neutral', action('x', 'state="s" output="y"'));
	refusedAction('source_import_dead_key_output', action('x', 'state="none" output="y" next="s"'));
	refusedAction(
		'source_import_dead_key_conflict',
		action('w', 'state="none" next="s"'),
		action('x', 'state="none" next="s"')
	);
	const refusedKey = (code, cell, mac, actions) =>
		refuses(
			() => read({ selects: [selected(2, '')], maps: [map(2, [cell])], actions }),
			code,
			`keyMap[2].key[${mac}]`
		);
	refusedKey('source_import_unnamed_key', key(57, '*'), 57);
	refusedKey('source_import_undefined_action', act(0, 'x'), 0);
	refusedKey('source_import_unnamed_key', act(66, 'x'), 66, [action('x', 'state="none" next="s"')]);
	refusedKey('source_import_unnamed_key', act(66, 'x'), 66, [
		action('x', 'state="none" output="&#x0003;"')
	]);
	refusedKey('source_import_unnamed_key', act(56, 'x'), 56, [
		action('x', 'state="none" output="y"')
	]);
}

// ===================================
// ======= 2/ Hardware layouts =======
// ===================================

const layout = (first, last, mapSet, modifiers = 'm') =>
	`<layout first="${first}" last="${last}" mapSet="${mapSet}" modifiers="${modifiers}"/>`;
const TWO = [layout(0, 0, 'ISO'), layout(1, 17, 'ANSI'), layout(18, 30, 'ANSI')];

{
	const hardware = {
		layouts: TWO.join(''),
		selects: [selected(0, ''), selected(1, 'anyShift')],
		maps: [
			map(0, [key(0, 'a'), key(10, '$'), key(36, '&#x000D;'), key(50, 'ê')]),
			map(1, [key(1, 'S')])
		],
		// The two swapped positions are what the ANSI rule derives; the rest differs.
		ansi: [map(0, [key(0, 'A'), key(10, 'ê'), key(50, '$'), key(127, '!')]), map(1, [key(1, 'S')])]
	};
	for (const layouts of [TWO, [TWO[1], TWO[0], TWO[2]]])
		assert.deepEqual(read({ ...hardware, layouts: layouts.join('') }).layers, [
			{
				id: 'base',
				required: [],
				optional: [],
				keys: { KeyA: { text: 'a' }, Backquote: { text: '$' }, IntlBackslash: { text: 'ê' } },
				ansi_keys: { KeyA: { text: 'A' }, MacCode127: { text: '!' } }
			},
			{ id: 'shift', required: ['shift'], optional: [], keys: { KeyS: { text: 'S' } } }
		]);
	// An ANSI key typing nothing where the rule types something has no record.
	refuses(
		() => read({ ...hardware, ansi: [hardware.ansi[0], map(1, [])] }),
		'source_import_hardware_layouts',
		'ANSI keyMap[1].key[1]'
	);
	refuses(
		() => read({ ...hardware, ansi: [map(0, [act(3, 'x')])] }),
		'source_import_hardware_layouts',
		'ANSI keyMap[0].key[0]'
	);
	refuses(
		() => read({ ...hardware, maps: [map(0, [])], ansi: [map(0, [act(3, 'x')])] }),
		'source_import_undefined_action',
		'ANSI keyMap[0].key[3]'
	);
	// Any other set of hardware layouts than Bépo's shape is refused.
	const refused = (layouts, convention) =>
		refuses(
			() => read({ ...hardware, layouts: layouts.join('') }, convention),
			'source_import_hardware_layouts',
			'layouts'
		);
	refused(TWO, 'ansi');
	refused([...TWO, layout(31, 31, 'JIS')]);
	refused([TWO[0], TWO[1], layout(18, 30, 'ANSI', 'other')]);
	refused([TWO[0], layout(1, 1, 'ISO'), layout(2, 30, 'ANSI')]);
	refused([layout(0, 1, 'ISO'), layout(2, 30, 'ANSI')]);
}

console.log('layout source compiler import refusals: ok');
