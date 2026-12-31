// tools/test/editor-package/composer-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Name Handling Tests
 * DESCRIPTION:
 * Holds composer_model.js to compositions and renamed dead keys that do not
 * depend on how a layout spells its texts, states, actions or its own id.
 *
 * FEATURES & RATIONALE:
 * 1. Names a plain object inherits and ids holding the rename separator are
 *    legal in a .keylayout and a registry: each must behave as any other name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Composer, Edits, keylayout, oneMap } = require('../lib/editor-mutation-composer.cjs');

const TABLE = {
	keys: [
		{ code: 'KeyA', mac: 0 },
		{ code: 'KeyB', mac: 1 }
	]
};
const parse = (id, parts) => Composer.parseSource(id, keylayout(parts), 'iso', TABLE);

/** Builds a declaration of base overrides over these sources. */
function built(sources, overrides) {
	const byId = Object.fromEntries(sources.map((source) => [source.id, source]));
	const declaration = Edits.emptyDeclaration('Mix', 'iso', sources[0].id);
	declaration.overrides = { base: overrides };
	const { layout, problems } = Composer.build(declaration, byId, TABLE);
	assert.deepEqual(problems, []);
	return layout;
}

// ====================================
// ======= 1/ Inherited names ========
// ====================================

for (const text of ['valueOf', 'toString', 'constructor']) {
	const source = parse('one', {
		sets: oneMap('<key code="0" action="dead"/><key code="1" action="word"/>'),
		actions:
			'<action id="dead"><when state="none" next="acute"/></action>' +
			`<action id="word"><when state="none" output="${text}"/><when state="acute" output="W"/></action>`
	});
	assert.deepEqual(Object.keys(source.compositions.acute), [text]);
	assert.deepEqual(source.compositions.acute[text], { output: 'W', next: '' });
	assert.equal(source.ambiguous.size, 0, `${text} has one composition`);
	const layout = built([source], {});
	assert.equal(layout.actions[layout.keys.KeyB.base.action].one__acute.output, 'W');
}
{
	// A state without compositions composes nothing, whatever its name.
	const source = parse('one', {
		sets: oneMap('<key code="0" action="dead"/><key code="1" output="name"/>'),
		actions: '<action id="dead"><when state="none" next="toString"/></action>'
	});
	assert.deepEqual(built([source], {}).keys.KeyB.base, { output: 'name' });
}

// ===================================
// ======= 2/ Renamed dead keys =======
// ===================================

/** A source whose A key is one dead key whose terminator is `alone`. */
const deadSource = (id, action, state, alone) =>
	parse(id, {
		sets: oneMap(`<key code="0" action="${action}"/>`),
		actions: `<action id="${action}"><when state="none" next="${state}"/></action>`,
		terminators: `<when state="${state}" output="${alone}"/>`
	});
/** The terminator of the state KeyA enters, then KeyB's. */
const terminatorsOf = (layout) =>
	['KeyA', 'KeyB'].map((code) => {
		const { next } = layout.actions[layout.keys[code].base.action].none;
		return layout.terminators[next];
	});

// Ids are [a-z][a-z0-9_]*, so one may hold the separator or end in half of it.
for (const [first, second] of [
	[
		['a', 'b__c'],
		['a__b', 'c']
	],
	[
		['a', '_c'],
		['a_', 'c']
	],
	[
		['a_', '_c'],
		['a__', 'c']
	]
]) {
	const sources = [deadSource(first[0], first[1], first[1], '1')].concat(
		deadSource(second[0], second[1], second[1], '2')
	);
	const copied = { copy: { source: second[0], key: 'KeyA', layer: 'base' } };
	const layout = built(sources, { KeyB: copied });
	const label = `${first} against ${second}`;
	assert.notEqual(layout.keys.KeyA.base.action, layout.keys.KeyB.base.action, label);
	assert.equal(Object.keys(layout.terminators).length, 2, label);
	assert.deepEqual(terminatorsOf(layout), ['1', '2'], label);
}
// An id without the separator is written as it is.
assert.deepEqual(built([deadSource('my_layout', 'd', 'd', '1')], {}).keys.KeyA.base, {
	action: 'my_layout__d'
});

console.log('editor-package composer-names: OK');
