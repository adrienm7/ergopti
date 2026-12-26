// tools/test/test-mutation-import-adapters-b-autohotkey-send.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Send Syntax Import Test
 * DESCRIPTION:
 * States what an imported AutoHotkey replacement types: each backtick escape,
 * {Key} name, literal brace and modifier chord, and that a construct with no
 * in-app twin lists the hotstring instead of typing something else.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { read, skips, run } = require('./support/mutation-import-adapters-b.cjs');

const ahk = (script) => read('autohotkey', { 'send.ahk': script });
const typed = (body, option = '') => {
	const result = ahk(`:${option}:k::${body}`);
	assert.deepEqual(skips(result), [], body);
	return [result.items[0].output, result.items[0].template];
};

const ESCAPES = [
	['a`nb', 'a\nb'],
	['a`tb', 'a\tb'],
	['a`rb', 'ab'],
	['a``b', 'a`b'],
	['a `;b', 'a ;b'],
	['100`%', '100%'],
	['a`:`:b', 'a::b'],
	['`"q`"', '"q"'],
	["`'q`'", "'q'"],
	['a`qb', 'a`qb']
];

const KEYS = {
	Enter: 'Enter',
	Return: 'Enter',
	Tab: 'Tab',
	Esc: 'Escape',
	Escape: 'Escape',
	BS: 'Backspace',
	Backspace: 'Backspace',
	Del: 'Delete',
	Delete: 'Delete',
	Ins: 'Insert',
	Insert: 'Insert',
	Space: 'Space',
	Up: 'Up',
	Down: 'Down',
	Left: 'Left',
	Right: 'Right',
	Home: 'Home',
	End: 'End',
	PgUp: 'Page_Up',
	PgDn: 'Page_Down'
};

run('AutoHotkey Send syntax', [
	[
		'each backtick escape types its character',
		() => {
			for (const [body, output] of ESCAPES) assert.equal(typed(body, 'R')[0], output, body);
		}
	],
	['escaped braces are braces', () => assert.equal(typed('`{x`}', 'R')[0], '{{}x{}}')],
	[
		'each {Key} name presses its key',
		() => {
			for (const [name, key] of Object.entries(KEYS))
				assert.deepEqual(typed(`a{${name}}`), [`a{${key}}`, false], name);
		}
	],
	['a count repeats the key', () => assert.equal(typed('{Left 3}')[0], '{Left 3}')],
	[
		'the literal braces type their symbol',
		() => {
			assert.equal(typed('{!}{^}{+}{#}')[0], '!^+#');
			assert.equal(typed('{{}x{}}')[0], '{{}x{}}');
		}
	],
	['{U+...} types its character', () => assert.equal(typed('{U+20AC}{U+00e9}')[0], '€é')],
	[
		'a modifier with a key is a chord',
		() => {
			assert.deepEqual(typed('^c'), ['{key:ctrl+c}', true]);
			assert.equal(typed('!{F4}')[0], '{key:alt+f4}');
			assert.equal(typed('^+A')[0], '{key:ctrl+shift+a}');
			assert.equal(typed('#e')[0], '{key:super+e}');
			assert.equal(typed('^{Enter}')[0], '{key:ctrl+enter}');
			assert.equal(typed('x^1y')[0], 'x{key:ctrl+1}y');
		}
	],
	[
		'an unknown key or chord lists the hotstring with that part',
		() => {
			for (const part of ['{Foo}', '{F4}', '{Click}', '{U+1}', '^{Foo}', '^é', '^{F123}']) {
				const result = ahk(`::k::a${part}`);
				assert.deepEqual(result.items, [], part);
				assert.deepEqual(skips(result), [['unsupported_variable', 'k', part]], part);
			}
		}
	]
]);
