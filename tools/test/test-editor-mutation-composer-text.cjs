// tools/test/test-editor-mutation-composer-text.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Text And Tag Reading Tests
 * DESCRIPTION:
 * Holds composer_model.js to the .keylayout format (Apple TN2056): character
 * references, comments, tags and what a minimal keyboard reads as.
 *
 * FEATURES & RATIONALE:
 * 1. Small hand-written layouts, one rule each, so an expected value can be
 *    checked against the format by eye.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Composer,
	refuses,
	keylayout,
	oneMap,
	keysOf
} = require('./lib/editor-mutation-composer.cjs');

// =================================
// ======= 1/ Character text =======
// =================================

for (const [written, read] of [
	['&#x41;', 'A'],
	['&#x1F600;', '\u{1F600}'],
	['&#xe9;', 'é'],
	['&#65;', 'A'],
	['&#233;', 'é'],
	['&#9;', '\t'],
	['&lt;&gt;&amp;&quot;&apos;', '<>&"\''],
	['&amp;lt;', '&lt;'],
	['&#xZZ;', '&#xZZ;'],
	['&copy;', '&copy;'],
	['', '']
])
	assert.deepEqual(
		keysOf(keylayout({ sets: oneMap(`<key code="0" output="${written}"/>`) })),
		[[0, 'output', read]],
		`reference ${written}`
	);

for (const text of [' ', '~', '\u00a0', 'é', 'ab', '\u{1F600}'])
	assert.equal(Composer.isPrintable(text), true, JSON.stringify(text));
for (const text of ['', '\u0000', '\u0010', '\u001f', '\u007f', '\u0080', '\u009f', 'a\u0008'])
	assert.equal(Composer.isPrintable(text), false, JSON.stringify(text));
for (const value of [undefined, null, 5, ['a']]) assert.equal(Composer.isPrintable(value), false);

// ===========================
// ======= 2/ Comments =======
// ===========================

const withComment = (comment) =>
	keylayout({ sets: oneMap(`<key code="0" output="x${comment}y"/>`) });
assert.deepEqual(keysOf(withComment('<!-- one -->')), [[0, 'output', 'xy']]);
assert.deepEqual(keysOf(withComment('<!-- one --><!-- two -->z<!---->')), [[0, 'output', 'xzy']]);
// "<!-->" does not close itself: the comment runs to the next "-->".
assert.deepEqual(keysOf(withComment('<!--> hidden -->')), [[0, 'output', 'xy']]);
// Two fragments around a comment do not become a new comment.
assert.deepEqual(
	keysOf(keylayout({ sets: oneMap('<!<!-- x -->-- <key code="0" output="a"/> <!-- y -->') })),
	[[0, 'output', 'a']]
);
assert.deepEqual(
	keysOf(
		keylayout({ sets: oneMap('<!-- <key code="0" output="no"/> --><key code="1" output="b"/>') })
	),
	[[1, 'output', 'b']]
);
refuses(
	() => Composer.parseModel('<keyboard name="a">\n\n<!-- never\nclosed'),
	'keylayout_malformed_tag',
	'keylayout_malformed_tag: line 3',
	'unclosed comment'
);

// =======================
// ======= 3/ Tags =======
// =======================

// XML allows any white space around names, "=" and the tag end, in either quote.
assert.deepEqual(
	Composer.parseModel(
		keylayout({
			layouts:
				'<layout  first = "0"\n\tlast  =  \'17\'   mapSet="s"  modifiers="m" xml:lang="fr" _a.b-c9:Z="\'" B="" e=\'"\'  />' +
				'<layout first="18" last="20" mapSet="other" modifiers="m"  ></layout  >'
		})
	).layouts,
	[
		{
			first: '0',
			last: '17',
			mapSet: 's',
			modifiers: 'm',
			'xml:lang': 'fr',
			'_a.b-c9:Z': "'",
			B: '',
			e: '"'
		},
		{ first: '18', last: '20', mapSet: 'other', modifiers: 'm' }
	]
);

// A tag of a known element the grammar cannot read is refused, with its line.
for (const name of [
	'keyboard',
	'layouts',
	'layout',
	'modifierMap',
	'keyMapSelect',
	'modifier',
	'keyMapSet',
	'keyMap',
	'key',
	'actions',
	'action',
	'when',
	'terminators'
])
	for (const bad of [`<${name} a=1>`, `<${name}\ta>`, `</${name} a>`, `<${name}/a>`, `<${name} <>`])
		refuses(
			() => Composer.parseModel(`${keylayout()}\n\n${bad}`),
			'keylayout_malformed_tag',
			'keylayout_malformed_tag: line 3',
			bad
		);
refuses(
	() => Composer.parseModel(`\n<key a>\n\n${keylayout()}\n`),
	'keylayout_malformed_tag',
	'keylayout_malformed_tag: line 2',
	'the lines after a malformed tag do not count'
);
// Anything else the readers do not walk is skipped, readable or not.
for (const other of [
	'<keyboards a=1>',
	'<foo a=1>',
	'<keyx=>',
	'<when',
	'<!DOCTYPE keyboard "x">',
	'<?xml a?>',
	'< key a>'
])
	assert.equal(Composer.parseModel(keylayout() + other).name, 'Mini', other);

{
	const model = Composer.parseModel(keylayout());
	assert.equal(model.name, 'Mini');
	assert.equal(model.keyboardId, '-7');
	assert.equal(model.mapSet, 's');
	assert.equal(model.defaultIndex, 0);
	assert.equal(model.layoutCount, 1);
	assert.deepEqual(model.selects, [
		{
			index: 1,
			modifiers: [{ required: new Set(['shift']), optional: new Set() }],
			keys: ['anyShift']
		}
	]);
	assert.equal(model.bases.size, 0);
	assert.equal(model.actions.size, 0);
	assert.equal(model.terminators.size, 0);
}
for (const open of ['<keyboard>', '']) {
	const model = Composer.parseModel(keylayout({ open }));
	assert.equal(model.name, '');
	assert.equal(model.keyboardId, '');
}

console.log('test-editor-mutation-composer-text: OK');
