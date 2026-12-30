// tools/test/mutation/tools/test_runners/session_resources.test.js

/**
 * ==============================================================================
 * MODULE: Which AutoHotkey Tests Need The Session Alone
 * DESCRIPTION:
 * A test that uses the clipboard, the focus or the keyboard is found by its code
 * alone or by the fixture it names, never by a comment or a text that quotes it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { load, tool } from '../lib/load-source.js';

const { sessionUses, exclusiveReasons, exclusiveTests, maskSource, readFixtures, ...found } = load(
	tool('test', 'ahk-session-resources.cjs'),
	{ extra: '\nmodule.exports = { ...module.exports, maskSource };', fakes: { fs } }
).exports;

test('comments become spaces, line for line, and the rest is kept', () => {
	const masks = [
		['a/*b*/c', 'a/*b*/c'],
		['a /*b*/c', 'a      c'],
		['/*b\nc*/d', '   \n   d'],
		['/*/ a */b', '        b'],
		['/**/b', '    b'],
		['/* a', '    '],
		['a;b', 'a;b'],
		['a ;b\nc', 'a   \nc'],
		['a ;b', 'a   ']
	];
	for (const [source, masked] of masks) assert.equal(maskSource(source, false), masked);
});

test('a text is kept or blanked whole, up to its own quote', () => {
	const texts = ['"a b"', `'a"b'`, `"a'b"`, '"a`"b"', '"`""', '"``"', '"```""', '""'];
	for (const text of texts) {
		const source = `x ${text} y`;
		assert.equal(maskSource(source, false), source);
		assert.equal(maskSource(source, true), `x ${' '.repeat(text.length)} y`, text);
		assert.equal(maskSource(`x ${text}`, true), `x ${' '.repeat(text.length)}`, text);
	}
	assert.equal(maskSource('x "open\ny', true), 'x      \ny', 'a text ends with its line');
	assert.equal(maskSource('x "open`', true), 'x       ');
	assert.equal(maskSource('x "open', true), 'x      ');
	assert.equal(maskSource('x "a ;b" ;c', false), 'x "a ;b"   ', 'a text holds no comment');
});

test('a use is code, not a comment, a text or a method of the file', () => {
	const uses = [
		['Send("a")', ['Send']],
		['/* Send("a") */', []],
		['x := "Send("', []],
		['; Send("a")', []],
		['/**/ Send("a")', ['Send']],
		['/* a */Send("a")', ['Send']],
		['Send(a) {\n}\nSend("b")', []],
		['http.Send()', []],
		['Edit.Focus()', ['.Focus']],
		['CB_Read()', ['CB_Read']],
		['DllCall("user32\\OpenClipboard")', ['OpenClipboard']],
		['WinActivate("a"), A_Clipboard', ['A_Clipboard', 'WinActivate']],
		['PostMessage(0xF5)', ['BM_CLICK']]
	];
	for (const [source, tokens] of uses) assert.deepEqual(sessionUses(source), tokens, source);
});

/** A tests folder holding these files. */
function tests(t, files) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-session-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	for (const [name, source] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(folder, name)), { recursive: true });
		fs.writeFileSync(path.join(folder, name), source);
	}
	return folder;
}

test('a fixture inherits what the fixtures it names use, through any chain', (t) => {
	const folder = tests(t, {
		'fixtures/first.ahk': '; runs second\nSendText("a")',
		'fixtures/second.ahk': '; runs third',
		'fixtures/third.ahk': 'SendInput("é")',
		'fixtures/calm.ahk': 'x := 1 ; SendInput("a")',
		'fixtures/notes.txt': 'SendInput("a")'
	});
	const fixtures = readFixtures(folder);
	assert.deepEqual(Object.fromEntries([...fixtures].map(([name, { uses }]) => [name, uses])), {
		first: ['SendInput', 'SendText'],
		second: ['SendInput'],
		third: ['SendInput'],
		calm: []
	});
	assert.deepEqual(
		exclusiveReasons('; ahk-parallel: session-exclusive why\n"third" calm', fixtures),
		['fixture third', 'declared']
	);
	assert.deepEqual(readFixtures(path.join(folder, 'nowhere')), new Map());
});

test('one test file that needs the session makes its name exclusive', (t) => {
	const folder = tests(t, {
		'unit/calm.ahk': 'x := 1 ; SendInput("a")',
		'unit/keys.ahk': 'SendInput("é")',
		'unit/both.ahk': 'x := "relay"',
		'fixtures/relay.ahk': 'WinActivate("a")'
	});
	const rows = [
		{ name: 'a', file: 'unit/calm.ahk' },
		{ name: 'b', file: 'unit/keys.ahk' },
		{ name: 'c', file: 'unit/keys.ahk' },
		{ name: 'd', file: 'unit/both.ahk' }
	];
	assert.deepEqual([...exclusiveTests(rows, folder)], ['b', 'c', 'd']);
	assert.deepEqual(
		[...exclusiveTests([...rows, { name: 'a', file: 'unit/keys.ahk' }], folder)].sort(),
		['a', 'b', 'c', 'd']
	);
});

test('a fixture that uses the session and that no test names is told', (t) => {
	const folder = tests(t, {
		'unit/keys.ahk': 'x := "named"',
		'unit/notes.md': 'lonely',
		'fixtures/named.ahk': 'SendInput("a")',
		'fixtures/lonely.ahk': 'SendInput("a") ; lonely',
		'fixtures/alone.ahk': 'WinActivate("a")',
		'fixtures/manual.ahk': '; ahk-parallel: operator-only a person runs it\nSendInput("a")',
		'fixtures/calm.ahk': 'x := 1'
	});
	assert.deepEqual(found.unreachedSessionFixtures(folder), ['alone', 'lonely']);
});
