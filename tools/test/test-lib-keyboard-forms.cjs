// tools/test/test-lib-keyboard-forms.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Forms Test
 * DESCRIPTION:
 * Resolves planted keyboard forms from a planted registry, and refuses a form that
 * names what the registry does not draw.
 *
 * ROOT CAUSE ENCODED:
 * The generators draw every board through this reader. A key drawn at its base
 * place on a board that moves it shows a keyboard nobody owns.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const forms = require('../lib/layouts/keyboard-forms.cjs');

const at = (row, col) => ({ row, col });
const registry = {
	forms: ['ansi', 'iso'],
	keys: {
		KeyA: { geometry: { ansi: at(1, 1), iso: at(1, 2) } },
		Extra: { geometry: { iso: at(2, 2) } },
		Moved: { geometry: { ansi: at(3, 1), iso: at(3, 2) } },
		Gone: { geometry: { ansi: at(4, 1) } },
		Media: {}
	}
};
const spec = { base: 'ansi', absent: ['Gone'], keys: { Moved: at(9, 9), Extra: at(8, 8) } };
const document = (change = {}, version = 1) => ({
	schema_version: version,
	forms: { jis: { ...spec, ...change } }
});
const read = forms.readForms(registry, document());
assert.deepEqual(read, { jis: spec });
assert.deepEqual(forms.allForms(registry, read), ['ansi', 'iso', 'jis']);

for (const [code, form, expected] of [
	['KeyA', 'ansi', at(1, 1)],
	['KeyA', 'jis', at(1, 1)],
	['Moved', 'jis', at(9, 9)],
	['Moved', 'iso', at(3, 2)],
	['Extra', 'ansi', undefined],
	['Extra', 'jis', at(8, 8)],
	['Gone', 'ansi', at(4, 1)],
	['Gone', 'jis', undefined],
	['Media', 'jis', undefined],
	['Nothing', 'nowhere', undefined]
])
	assert.deepEqual(forms.geometryOn(registry, read, code, form), expected, `${code} on ${form}`);
assert.throws(() => forms.geometryOn(registry, read, 'KeyA', 'abnt'), /unknown keyboard form abnt/);

assert.deepEqual(Object.entries(forms.geometryOfKey(registry, read, 'KeyA')), [
	['ansi', at(1, 1)],
	['iso', at(1, 2)],
	['jis', at(1, 1)]
]);
assert.deepEqual(forms.geometryOfKey(registry, read, 'Gone'), { ansi: at(4, 1) });
assert.equal(forms.geometryOfKey(registry, read, 'Media'), undefined);

for (const [planted, said] of [
	[document({}, 2), /schema_version must be 1/],
	[document({ base: 'jis' }), /jis has no base form jis/],
	[document({ absent: ['Nothing'] }), /jis names Nothing, which no board draws/],
	[document({ absent: ['Gone', 'Media'] }), /jis names Media/],
	[document({ keys: { Media: at(1, 1) } }), /jis names Media/],
	[{ schema_version: 1, forms: { iso: spec } }, /iso is a registry form/]
])
	assert.throws(() => forms.readForms(registry, planted), said);
const { schema_version: version, forms: real } = JSON.parse(
	fs.readFileSync(forms.KEYBOARD_FORMS_PATH, 'utf8')
);
assert.equal(version, 1);
assert.throws(
	() => forms.readForms(registry),
	/which no board draws/,
	'the real file is the default'
);
assert.ok(Object.keys(real).length > 0);
console.log('[OK] keyboard forms: a derived board is its base, minus and plus its own keys.');
