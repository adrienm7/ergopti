// tools/test/test-mutation-import-adapters-b-autohotkey.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Hotstring Import Test
 * DESCRIPTION:
 * States what the import makes of an AutoHotkey script: its hotstring options,
 * backtick escapes, Send syntax, continuation blocks and #Hotstring defaults,
 * and which constructs it lists instead of importing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	read,
	scoreOf,
	pairs,
	skips,
	warnings,
	run
} = require('./support/mutation-import-adapters-b.cjs');

const ahk = (script, file = 'hot.ahk') => read('autohotkey', { [file]: script });
const only = (script) => {
	const result = ahk(script);
	assert.deepEqual(skips(result), []);
	assert.equal(result.items.length, 1);
	return result.items[0];
};

// ===================================
// ======= 1/ Which files count ======
// ===================================

const detection = [
	[
		'ahk, ah2 and txt scripts are recognized and read',
		() => {
			for (const file of ['a.ahk', 'a.ah2', 'a.txt']) {
				assert.equal(scoreOf('autohotkey', { [file]: '::btw::by the way' }), 0.9, file);
				assert.deepEqual(pairs(ahk('::btw::by the way', file)), [['btw', 'by the way']], file);
			}
		}
	],
	[
		'another file of the folder is neither recognized nor read',
		() => {
			assert.equal(scoreOf('autohotkey', { 'a.md': '::btw::by the way' }), 0);
			const result = read('autohotkey', { 'a.ahk': '::a::b', 'notes.md': '::c::d' });
			assert.deepEqual(pairs(result), [['a', 'b']]);
		}
	],
	[
		'the first line and the line number are read',
		() => {
			assert.equal(only('::a::b').where, 'hot.ahk:1');
			assert.equal(only('\n\n::a::b').where, 'hot.ahk:3');
		}
	]
];

// ==============================
// ======= 2/ Options ===========
// ==============================

const options = [
	[
		'no option gives a word trigger that waits for an end character',
		() => {
			const item = only('::a::b');
			assert.deepEqual(item.flags, {
				is_word: true,
				auto_expand: false,
				is_case_sensitive: false,
				final_result: false
			});
			assert.deepEqual(item.lookalikes, []);
		}
	],
	[
		'* ? C switch on, and 0 switches them off',
		() => {
			const on = only(':*?C:a::b').flags;
			assert.deepEqual([on.auto_expand, on.is_word, on.is_case_sensitive], [true, false, true]);
			const off = only('#Hotstring * ? C\n:*0 ?0 C0:a::b').flags;
			assert.deepEqual([off.auto_expand, off.is_word, off.is_case_sensitive], [false, true, false]);
			assert.equal(only(':C1:a::b').flags.is_case_sensitive, false);
		}
	],
	[
		'R and T type the text as written',
		() => {
			for (const option of ['R', 'T', 'r', 't'])
				assert.equal(only(`:${option}:a::x{Enter}`).output, 'x{{}Enter{}}', option);
			assert.equal(only('::a::x{Enter}').output, 'x{Enter}');
		}
	],
	[
		'{Raw} and {Text} type the rest as written and are not typed',
		() => {
			for (const mark of ['{Raw}', '{Text}', '{raw}'])
				assert.equal(only(`::a::${mark}x{Enter}`).output, 'x{{}Enter{}}', mark);
		}
	],
	[
		'O, K, P, Z and B0 are flagged as ignored',
		() => {
			for (const option of ['O', 'K10', 'P5', 'Z', 'B0'])
				assert.deepEqual(only(`:${option}:a::b`).lookalikes, ['option_ignored'], option);
		}
	],
	[
		'B and the send modes change nothing and are not flagged',
		() => {
			for (const option of ['B', '*', 'SI', 'SP', 'SE', 'S0', 'si', 'sp'])
				assert.deepEqual(only(`:${option}:a::b`).lookalikes, [], option);
		}
	],
	[
		'X runs a script: listed, never imported',
		() => {
			const result = ahk(':X:run::MsgBox 1');
			assert.deepEqual(result.items, []);
			assert.deepEqual(skips(result), [['script', 'run', null]]);
		}
	]
];

// =============================================
// ======= 3/ Directives, calls, blocks ========
// =============================================

const blocks = [
	[
		'#Hotstring sets the defaults of the lines below',
		() => {
			const result = ahk('::a::b\n#Hotstring *\n::c::d\n#hotstring ?\n::e::f');
			assert.deepEqual(
				result.items.map((item) => [item.flags.auto_expand, item.flags.is_word]),
				[
					[false, true],
					[true, true],
					[true, false]
				]
			);
		}
	],
	[
		'#Hotstring EndChars and NoMouse set no option',
		() => {
			for (const directive of ['#Hotstring EndChars *?-()', '#Hotstring NoMouse']) {
				const item = only(`${directive}\n::a::b`);
				assert.deepEqual([item.flags.auto_expand, item.flags.is_word], [false, true], directive);
				assert.deepEqual(item.lookalikes, [], directive);
			}
		}
	],
	[
		'a Hotstring() call keeps its text as written, semicolons included',
		() => {
			const item = only('Hotstring(":*:sm", "wink ;)")');
			assert.deepEqual([item.trigger, item.output], ['sm', 'wink ;)']);
			assert.equal(item.flags.auto_expand, true);
			assert.equal(only('Hotstring("::q", "say `"hi`"")').output, 'say "hi"');
		}
	],
	[
		'a trailing comment is dropped, a glued semicolon is typed',
		() => {
			assert.equal(only('::a::b ; a note').output, 'b');
			assert.equal(only('::a::x;y').output, 'x;y');
		}
	],
	[
		'code after the hotstring is listed as a script',
		() => {
			for (const script of [
				'::fn::\nMsgBox 1\nreturn',
				'::fn::\n{\nSend "x"\n}',
				'::fn::{\n}',
				'::fn::'
			])
				assert.deepEqual(skips(ahk(script)), [['script', 'fn', null]], script);
		}
	],
	[
		'a ( block is the text, line breaks included',
		() => {
			const result = ahk('::sig::\n(\nHi,\nAda\n)\n::a::b');
			assert.deepEqual(pairs(result), [
				['sig', 'Hi,\nAda'],
				['a', 'b']
			]);
		}
	],
	[
		'an unclosed ( block is reported, not imported',
		() => {
			const result = ahk('::sig::\n(\nHi');
			assert.deepEqual(result.items, []);
			assert.deepEqual(warnings(result), [['unreadable_line', 'hot.ahk:1']]);
		}
	],
	[
		'a hotstring inside a block comment is not read',
		() => assert.deepEqual(pairs(ahk('/*\n::no::no\n*/\n::a::b')), [['a', 'b']])
	]
];

run('AutoHotkey hotstrings', [...detection, ...options, ...blocks]);
