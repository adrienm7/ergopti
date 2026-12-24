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
const { Composer, keylayout } = require('../lib/editor-mutation-composer.cjs');

// ================================
// ======= 1/ Repeated ids ========
// ================================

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

console.log('editor-package composer-reader-parity: OK');
