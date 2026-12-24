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
const { Composer, keylayout, oneMap } = require('../lib/editor-mutation-composer.cjs');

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
	const declaration = Composer.emptyDeclaration('Mix', 'iso', sources[0].id);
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

console.log('editor-package composer-names: OK');
