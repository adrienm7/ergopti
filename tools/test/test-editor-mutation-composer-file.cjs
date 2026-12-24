// tools/test/test-editor-mutation-composer-file.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer File Writing Tests
 * DESCRIPTION:
 * Holds composer_model.js to {editor}/docs/layout-composer.md: the build
 * refusals and the .keylayout file written from a composed layout.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written sources and key tables, so an expected layout can be
 *    checked against the documented rules by eye.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const products = require('../lib/products.cjs');
const { Composer, tableOf, declare, out } = require('./lib/editor-mutation-composer-build.cjs');

// =================================
// ======= 1/ Build refusals =======
// =================================

{
	const TWO_RESULTS = `<keyboard name="Twice"><layouts><layout first="0" last="0" mapSet="s" modifiers="m"/></layouts>
<modifierMap id="m" defaultIndex="0"/>
<keyMapSet id="s"><keyMap index="0"><key code="0" action="d"/><key code="1" action="e1"/><key code="2" action="d"/><key code="3" output="n"/></keyMap></keyMapSet>
<actions><action id="d"><when state="none" next="acute"/></action>
<action id="e1"><when state="none" output="e"/><when state="acute" output="é"/></action>
<action id="e2"><when state="none" output="e"/><when state="acute" output="è"/></action></actions></keyboard>`;
	const table = tableOf(['KeyA', 'KeyB', 'KeyC', 'KeyD']);
	const sources = { one: Composer.parseSource('one', TWO_RESULTS, 'iso', table) };
	assert.deepEqual(Composer.build(declare(), sources, table), {
		ok: false,
		problems: [{ code: 'ambiguous_composition', path: 'sources.one', detail: 'acute e' }],
		layout: null
	});
	// The doubt is no problem while no key types the character.
	const built = Composer.build(declare({ overrides: { base: { KeyB: 'n' } } }), sources, table);
	assert.equal(built.ok, true);
	assert.deepEqual(built.problems, []);
	assert.deepEqual(built.layout.keys.KeyB.base, out('n'));
	assert.deepEqual(Composer.build(declare({ name: '' }), sources, table), {
		ok: false,
		problems: [{ code: 'name_invalid', path: 'name', detail: '' }],
		layout: null
	});
	const silent = { KeyA: null, KeyB: null, KeyC: null, KeyD: null };
	assert.deepEqual(
		Composer.build(declare({ overrides: { base: silent, shift: { KeyA: 'a' } } }), sources, table),
		{
			ok: false,
			problems: [{ code: 'base_empty', path: 'layers.base', detail: '' }],
			layout: null
		}
	);
	// One base key is enough.
	delete silent.KeyD;
	assert.equal(Composer.build(declare({ overrides: { base: silent } }), sources, table).ok, true);
}

// ===========================
// ======= 2/ The file =======
// ===========================

assert.equal(Composer.escapeAttribute("a é'\u{1F600}~"), "a é'\u{1F600}~");
assert.equal(Composer.escapeAttribute('&<>"'), '&#x0026;&#x003C;&#x003E;&#x0022;');
assert.equal(Composer.escapeAttribute('\u0001\u001f \u007f'), '&#x0001;&#x001F; &#x007F;');

// FNV-1a test vectors (Fowler, Noll, Vo): "" 811c9dc5, "a" e40c292c, "foobar" bf9cf968.
assert.equal(Composer.keyboardId(''), -(2700000 + (0x811c9dc5 % 100000)));
assert.equal(Composer.keyboardId('a'), -(2700000 + (0xe40c292c % 100000)));
assert.equal(Composer.keyboardId('foobar'), -(2700000 + (0xbf9cf968 % 100000)));

// The keys that type no character of the layout, by Apple's virtual key code
// (Carbon HIToolbox/Events.h): what each sends in Apple's own layouts.
const UNUSED = '&#x0010;';
const OTHER = new Map([
	[36, '&#x000D;'], // Return
	[48, '&#x0009;'], // Tab
	[51, '&#x0008;'], // Delete
	[52, '&#x0003;'], // Enter of the older portables
	[53, '&#x001B;'], // Escape
	[65, '.'],
	[66, '&#x001D;'],
	[67, '*'],
	[69, '+'],
	[70, '&#x001C;'],
	[71, '&#x001B;'], // Clear
	[72, '&#x001F;'],
	[75, '/'],
	[76, '&#x0003;'], // Keypad Enter
	[77, '&#x001E;'],
	[78, '-'],
	[81, '='],
	[82, '0'],
	[83, '1'],
	[84, '2'],
	[85, '3'],
	[86, '4'],
	[87, '5'],
	[88, '6'],
	[89, '7'],
	[91, '8'],
	[92, '9'],
	[114, '&#x0005;'], // Help
	[115, '&#x0001;'], // Home
	[116, '&#x000B;'], // Page Up
	[117, '&#x007F;'], // Forward Delete
	[119, '&#x0004;'], // End
	[121, '&#x000C;'], // Page Down
	[123, '&#x001C;'], // Left
	[124, '&#x001D;'], // Right
	[125, '&#x001F;'], // Down
	[126, '&#x001E;'] // Up
]);
for (const code of [64, 79, 80, 118, 120, 122]) OTHER.set(code, UNUSED);
for (let code = 96; code <= 113; code++) OTHER.set(code, UNUSED);

// The eight levels, as the table of layout-composer.md lists them.
const SELECTORS = [
	['base', ''],
	['shift', 'anyShift caps?'],
	['caps', 'caps'],
	['altgr', 'anyOption caps?'],
	['shift_altgr', 'anyShift anyOption caps?'],
	['meta', 'command anyShift? caps?'],
	['ctrl', 'anyControl anyShift? caps?'],
	['alt', 'anyOption command anyShift? caps?']
];

// The composer still signs its files with the application's last former name.
const FORMER_APP = products.manifest.products.app.former
	.filter((entry) => !entry.folder_only)
	.at(-1).file_stem;

{
	const empty = Object.fromEntries(SELECTORS.map(([id]) => [id, null]));
	const layout = {
		name: 'a',
		convention: 'ansi',
		keys: {
			Backquote: { ...empty, base: { action: 's__"d"' }, ctrl: out('<') },
			KeyA: { ...empty, base: { action: 'c_0061' }, shift: out('AB'), alt: out('q') }
		},
		actions: {
			's__"d"': { none: { output: '', next: 's__>' } },
			c_0061: {
				none: { output: 'a', next: '' },
				's__>': { output: '&', next: 's__2' }
			}
		},
		terminators: { 's__>': '>', s__2: '' },
		problems: []
	};
	const table = {
		keys: [
			{ code: 'Backquote', mac: { iso: 10, ansi: 50 } },
			{ code: 'KeyA', mac: 0 }
		]
	};
	// What the two keys write, level by level.
	const written = {
		base: ['action="c_0061"', 'action="s__&#x0022;d&#x0022;"'],
		shift: ['output="AB"', null],
		ctrl: [null, 'output="&#x003C;"'],
		alt: ['output="q"', null]
	};
	const expected = [
		'<?xml version="1.1" encoding="UTF-8"?>',
		'<!DOCTYPE keyboard SYSTEM "file://localhost/System/Library/DTDs/KeyboardLayout.dtd">',
		`<!-- Written by the ${FORMER_APP} layout composer from a composition of registry layouts. -->`,
		'<keyboard group="126" id="-2702220" maxout="2" name="a">',
		'\t<layouts>',
		'\t\t<layout first="0" last="0" mapSet="composed" modifiers="composedModifiers"/>',
		'\t</layouts>',
		'\t<modifierMap id="composedModifiers" defaultIndex="0">'
	];
	SELECTORS.forEach(([, keys], index) =>
		expected.push(
			`\t\t<keyMapSelect mapIndex="${index}">`,
			`\t\t\t<modifier keys="${keys}"/>`,
			'\t\t</keyMapSelect>'
		)
	);
	expected.push('\t</modifierMap>', '\t<keyMapSet id="composed">');
	SELECTORS.forEach(([id], index) => {
		const [keyA, backquote] = written[id] || [null, null];
		const lines = new Map([...OTHER].map(([code, output]) => [code, `output="${output}"`]));
		lines.set(0, keyA || `output="${UNUSED}"`);
		lines.set(50, backquote || `output="${UNUSED}"`);
		expected.push(`\t\t<keyMap index="${index}">`);
		for (let code = 0; code < 128; code++)
			if (lines.has(code)) expected.push(`\t\t\t<key code="${code}" ${lines.get(code)}/>`);
		expected.push('\t\t</keyMap>');
	});
	expected.push(
		'\t</keyMapSet>',
		'\t<actions>',
		'\t\t<action id="s__&#x0022;d&#x0022;">',
		'\t\t\t<when state="none" next="s__&#x003E;"/>',
		'\t\t</action>',
		'\t\t<action id="c_0061">',
		'\t\t\t<when state="none" output="a"/>',
		'\t\t\t<when state="s__&#x003E;" output="&#x0026;" next="s__2"/>',
		'\t\t</action>',
		'\t</actions>',
		'\t<terminators>',
		'\t\t<when state="s__&#x003E;" output="&#x003E;"/>',
		'\t\t<when state="s__2" output=""/>',
		'\t</terminators>',
		'</keyboard>',
		''
	);
	assert.deepEqual(Composer.serialize(layout, table).split('\n'), expected);

	/** The maxout of a layout with these outputs. */
	const maxout = (outputs, whens) =>
		/ maxout="(\d+)"/.exec(
			Composer.serialize(
				{
					...layout,
					keys: { KeyA: { ...empty, base: outputs[0], shift: outputs[1] } },
					actions: { x: whens },
					terminators: {}
				},
				table
			)
		)[1];
	assert.equal(maxout([null, null], { none: { output: '', next: 's' } }), '1');
	assert.equal(maxout([out('abc'), out('d')], { none: { output: 'ab', next: '' } }), '3');
	assert.equal(maxout([out('a'), null], { none: { output: 'abcd', next: '' } }), '4');
	assert.equal(maxout([out('\u{1F600}\u{1F600}'), null], {}), '2', 'code points, not code units');

	const named = Composer.serialize({ ...layout, name: 'R&D' }, table);
	assert.equal(Composer.parseModel(named).name, 'R&D');
}

console.log('test-editor-mutation-composer-file: OK');
