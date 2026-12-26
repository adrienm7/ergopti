// tools/test/test-lib-ahk-include-merge.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Include Merge Test
 * DESCRIPTION:
 * Merges planted scripts and reads the one text back: the include order, a file
 * included once, the base a folder include sets, the path variables, the
 * optional includes and what a stripped merge leaves out.
 *
 * ROOT CAUSE ENCODED:
 * The start-up benchmark compares this text with the real script. An include
 * lost in the merge made the merged script look faster, with no error.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { mergeIncludes } = require('../lib/drivers/ahk-include-merge.cjs');

const BOM = '\uFEFF';
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-merge-'));

/** Writes the files, then merges main.ahk and returns its lines after the BOM. */
function merged(files, options, marked = false) {
	const folder = fs.mkdtempSync(path.join(root, 'case-'));
	for (const [name, text] of Object.entries(files)) {
		const file = path.join(folder, name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text);
	}
	const result = mergeIncludes(path.join(folder, 'main.ahk'), options);
	assert.ok(result.text.startsWith(BOM), 'the merged script keeps the encoding mark');
	const text = result.text.slice(BOM.length);
	assert.equal(text.includes(BOM), marked, 'the mark of an included file is dropped');
	return { lines: text.split('\n'), files: result.files };
}

const localAppData = process.env.LOCALAPPDATA;
try {
	assert.deepEqual(
		merged({
			'main.ahk': '#Include sub\\a.ahk',
			'sub/a.ahk': '#Include %a_linefile%\\..\\b.ahk\n#Include %A_LineFile%\\..\\c.ahk',
			'sub/b.ahk': 'b',
			'sub/c.ahk': 'c'
		}),
		{ lines: ['b', 'c'], files: 4 },
		'A_LineFile is the file the line is written in'
	);
	assert.deepEqual(
		merged({
			'main.ahk': '#Include sub\n#Include %A_LineFile%\\..\\near.ahk',
			'near.ahk': 'near',
			'sub/near.ahk': 'other'
		}).lines,
		['near'],
		'an include folder does not move A_LineFile'
	);

	assert.deepEqual(
		merged({
			'main.ahk': `${BOM}one := 1\r\n  #Include   lib\\a.ahk   ; why\r\n#include <lib\\A.ahk>\r\nx := "#Include y"`,
			'lib/a.ahk': `${BOM}a := 1\n#Include "b.ahk"\na := 2`,
			'lib/b.ahk': 'b := 1'
		}),
		{ lines: ['one := 1', 'a := 1', 'b := 1', 'a := 2', 'x := "#Include y"'], files: 3 },
		'an include is written in place, once, from the folder of its own file'
	);

	assert.deepEqual(
		merged({
			'main.ahk': '#Include sub\n#Include c.ahk\n#Include deep\\d.ahk\nend',
			'sub/c.ahk': 'c',
			'sub/deep/d.ahk': '#Include e.ahk',
			'sub/deep/e.ahk': 'e'
		}).lines,
		['c', 'e', 'end'],
		'a folder include moves the base of that file only'
	);

	const lines = (...call) => merged(...call).lines;
	assert.deepEqual(
		lines({
			'main.ahk': '#Include %A_ScriptDir%\\sub\\f.ahk',
			'sub/f.ahk': '#Include %a_scriptdir%\\top.ahk\n#Include %a_linefile%\\..\\near.ahk',
			'top.ahk': 'top',
			'sub/near.ahk': 'near'
		}),
		['top', 'near']
	);

	process.env.LOCALAPPDATA = path.join(root, 'local');
	fs.mkdirSync(process.env.LOCALAPPDATA);
	fs.writeFileSync(path.join(process.env.LOCALAPPDATA, 'g.ahk'), 'local');
	assert.deepEqual(lines({ 'main.ahk': '#Include %localappdata%\\g.ahk' }), ['local']);
	delete process.env.LOCALAPPDATA;
	assert.deepEqual(
		lines({ 'main.ahk': '#Include %LocalAppData%\\h.ahk', 'h.ahk': 'beside the script' }),
		['beside the script'],
		'a host without that folder looks beside the script'
	);

	assert.deepEqual(lines({ 'main.ahk': 'a\n#Include *i   absent.ahk ; why\nb' }), ['a', 'b']);
	assert.deepEqual(lines({ 'main.ahk': '#Include *i   there.ahk', 'there.ahk': 'there' }), [
		'there'
	]);
	assert.throws(() => lines({ 'main.ahk': '#Include absent.ahk' }), /missing: .*absent\.ahk/);
	for (const [written, read] of [
		['a<b.ahk', 'a<b.ahk'],
		['a">b.ahk', 'a">b.ahk'],
		['<ab.ahk>', 'ab.ahk'],
		['"ab.ahk"', 'ab.ahk']
	])
		assert.throws(
			() => lines({ 'main.ahk': `#Include ${written}` }),
			(error) => path.basename(error.message) === read,
			`only the quotes around ${written} are dropped`
		);
	assert.deepEqual(lines({ 'main.ahk': `x := "${BOM}"` }, {}, true), [`x := "${BOM}"`]);
	assert.throws(() => mergeIncludes(path.join(root, 'nowhere.ahk')), /missing: .*nowhere\.ahk/);
	assert.deepEqual(lines({ 'main.ahk': '; #Include absent.ahk\n#IncludeAgain x' }), [
		'; #Include absent.ahk',
		'#IncludeAgain x'
	]);

	const commented = [
		'/* one line */',
		'a',
		'/*',
		'hidden',
		'still */ hidden',
		'*/ ends at the start',
		'b ; kept whole',
		'  ; comment',
		'',
		'/* opens',
		'hidden */',
		'\tc := "; text"',
		'   ',
		'/**',
		' * #Include absent.ahk',
		' */',
		'd'
	].join('\n');
	assert.deepEqual(lines({ 'main.ahk': commented }, { strip: true }), [
		'a',
		'b ; kept whole',
		'\tc := "; text"',
		'd'
	]);
	assert.deepEqual(
		lines({ 'main.ahk': 'a\n\n; note\nb' }),
		['a', '', '; note', 'b'],
		'only a stripped merge leaves lines out'
	);
	assert.deepEqual(
		lines({ 'main.ahk': '#Include n.ahk', 'n.ahk': '; note\nn' }, { strip: true }),
		['n'],
		'the included files are stripped too'
	);
} finally {
	if (localAppData === undefined) delete process.env.LOCALAPPDATA;
	else process.env.LOCALAPPDATA = localAppData;
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('[OK] AutoHotkey include merge: every include is written once, in its place.');
