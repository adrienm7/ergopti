// tools/test/editor-package/composer-reader-parity.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Reader Parity Tests
 * DESCRIPTION:
 * Holds parseModel of composer_model.js to what the Windows (parser.ahk) and
 * shared Lua (keylayout.lua) readers do with the same .keylayout: repeated
 * elements, refused numbers, and the place an unreadable tag is reported at.
 *
 * FEATURES & RATIONALE:
 * 1. Every case is one the three readers must agree on, so a layout cannot
 *    type one thing in the editor and another in a driver.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Composer, refuses, keylayout } = require('../lib/editor-mutation-composer.cjs');

// ===============================
// ======= 1/ Repeated ids =======
// ===============================

// A repeated action id keeps the first action whole: a state only the later one
// declares is not merged into it, and a first action without states stays empty.
{
	const { actions } = Composer.parseModel(
		keylayout({
			actions:
				'<action id="a"><when state="none" output="a"/></action>' +
				'<action id="a"><when state="none" output="b"/><when state="acute" output="á"/></action>' +
				'<action id="empty"/><action id="empty"><when state="none" output="late"/></action>' +
				'<action id="z"><when state="none" output="z"/></action>'
		})
	);
	assert.deepEqual(
		actions,
		new Map([
			['a', new Map([['none', { output: 'a', next: '' }]])],
			['empty', new Map()],
			['z', new Map([['none', { output: 'z', next: '' }]])]
		])
	);
}

// =================================
// ======= 2/ Reported lines =======
// =================================

// The line is the file's own, whatever comments come before or around the tag.
for (const [text, line] of [
	['<!-- one\ntwo\nthree -->\n<key a>', 4],
	['<!-- one\ntwo --><key a>', 2],
	['<!-- a\n --><!-- b\n -->\n<!-- c\n -->\n\n<key a>\n<!-- d\n -->', 7],
	['<k<!-- in\nside -->ey a>', 1],
	['\n<key a>\n<!-- later\n -->', 2],
	['<!-- one\ntwo -->\n<!-- never\nclosed', 3]
])
	refuses(
		() => Composer.parseModel(text),
		'keylayout_malformed_tag',
		`keylayout_malformed_tag: line ${line}`,
		text
	);

console.log('editor-package composer-reader-parity: OK');
