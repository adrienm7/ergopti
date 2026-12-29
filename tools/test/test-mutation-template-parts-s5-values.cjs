// tools/test/test-mutation-template-parts-s5-values.cjs

/**
 * ==============================================================================
 * MODULE: Template Numbers And Transformations, Remaining Boundaries
 * DESCRIPTION:
 * A first group of three digits is a group, a negative number keeps its sign
 * when its digits pair off, and a filter with nothing to fill in puts the caret
 * at the end even when its text holds the word « null ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const { loadScript, loadPickerModel } = require('./lib/mutation-template-parts-load.cjs');

const NUMBERS = loadScript('hotstring_template_numbers.js', 'HOTSTRING_TEMPLATE_NUMBERS');
const TRANSFORM = loadScript('hotstring_template_transform.js', 'HOTSTRING_TEMPLATE_TRANSFORM');
const { engine, model, registry } = loadPickerModel();

const { number } = NUMBERS.create(registry).filters;
const write = (value) => number({}, value, { lang: 'en', mark: null });

assert.strictEqual(write('123 456'), '123,456');
assert.strictEqual(write('123 456 789'), '123,456,789');

for (const [input, expected] of [
	['-1.1', '-1.1'],
	['-2,2', '-2.2'],
	['-12.12', '-12.12']
])
	assert.strictEqual(write(input), expected, `the sign of ${input}`);

const added = TRANSFORM.create(engine, model).add(
	'{clipboard}',
	3,
	{ insert: '|default:null', select: null },
	'linux'
);
assert.strictEqual(added.text, '{clipboard|default:null}');
assert.deepStrictEqual(added.select, [added.text.length, added.text.length]);

console.log('template numbers and transformations: groups, signs and caret OK');
