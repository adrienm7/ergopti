// tools/test/editor-package/composer-source-names.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Source Name Tests
 * DESCRIPTION:
 * Two sources whose ids differ by a trailing underscore keep their dead keys
 * apart, and a malformed tag is reported at its line after two comments.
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
const source = (id, alone) =>
	Composer.parseSource(
		id,
		keylayout({
			sets: oneMap('<key code="0" action="dead"/>'),
			actions: '<action id="dead"><when state="none" next="acute"/></action>',
			terminators: `<when state="acute" output="${alone}"/>`
		}),
		'iso',
		TABLE
	);
const sources = { a: source('a', '1'), a_: source('a_', '2') };
const declaration = Edits.emptyDeclaration('Mix', 'iso', 'a');
declaration.overrides = { base: { KeyB: { copy: { source: 'a_', key: 'KeyA', layer: 'base' } } } };
const { layout, problems } = Composer.build(declaration, sources, TABLE);
assert.deepEqual(problems, []);
const typed = ['KeyA', 'KeyB'].map((code) => {
	const { action } = layout.keys[code].base;
	return layout.terminators[layout.actions[action].none.next];
});
assert.deepEqual(typed, ['1', '2']);

assert.throws(
	() => Composer.parseModel('<!--\n-->\n<!--\n-->\n<keyboard name="x"><key code="0" </keyboard>'),
	(error) => error.code === 'keylayout_malformed_tag' && /line 5/.test(error.message)
);

// A comment after the bad tag adds no line to it, however far the file starts before one.
assert.throws(
	() =>
		Composer.parseModel(
			'<keyboard name="a name long enough to outrun">\n<!--\n-->\n<key code="0" </keyboard><!--\n\n\n-->'
		),
	(error) => error.code === 'keylayout_malformed_tag' && /line 4$/.test(error.message)
);

console.log('editor-package composer-source-names: OK');
