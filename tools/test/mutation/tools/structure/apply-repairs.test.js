// tools/test/mutation/tools/structure/apply-repairs.test.js

/**
 * ==============================================================================
 * MODULE: What Follows A Rewritten Path
 * DESCRIPTION:
 * Some code is only right together with the path beside it: the length of a
 * prefix, the folders a fixture creates, the lines a guard quotes, a scan that
 * would read one folder twice. The applier repairs them with the path.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	followGuardNeedles,
	pathBatches,
	repairCoupled,
	rewriteText
} from '../../../../audit/structure/apply-step.cjs';

test('the length beside a prefix follows it when it was its length', () => {
	const check = (n, text) => `if p:sub(1, ${n}) == "${text}" then`;
	assert.equal(repairCoupled(check(3, 'ab/'), check(3, 'abcd/')), check(5, 'abcd/'));
	assert.equal(repairCoupled(check(2, 'ab/'), check(2, 'abcd/')), check(2, 'abcd/'), 'never was');
	const other = "string.sub(path.x , 1 , 3 ) ~= 'ab/'";
	assert.equal(
		repairCoupled(other, other.replace('ab/', 'a/')),
		"string.sub(path.x , 1 , 2 ) ~= 'a/'"
	);
	const both = (a, b) => `${check(a.length, a)} ${check(b.length, b)}`;
	assert.equal(
		repairCoupled(both('a/', 'b/'), `${check(2, 'aa/')} ${check(2, 'bbb/')}`),
		both('aa/', 'bbb/')
	);
	const two = (a, b) => `${check(3, a)} ${check(9, b)}`;
	assert.equal(
		repairCoupled(two('ab/', 'cd/'), two('abc/', 'cde/')),
		`${check(4, 'abc/')} ${check(9, 'cde/')}`
	);
});

/** A fixture that creates some folders one by one. */
const ladder = (entries) => `for _, dir in ipairs({ ${entries} }) do mkdir(dir) end`;
/** What the ladder becomes after its entries were respelled, with the code around it. */
const climbed = (entries, around = '', before = '') =>
	repairCoupled(before, ladder(entries) + around).slice(0, -around.length || undefined);

test('a fixture creates each folder once, its parents first', () => {
	assert.equal(
		climbed('base, base .. "/a/b/c"'),
		ladder('base, base .. "/a", base .. "/a/b", base .. "/a/b/c"')
	);
	assert.equal(climbed("base, base .. '/a', base .. '/a'"), ladder("base, base .. '/a'"));
	assert.equal(climbed('"a/b", "a"'), ladder('"a", "a/b"'));
	assert.equal(climbed('base .. "/a/b"'), ladder('base .. "/a/b"'), 'its root is made elsewhere');
	assert.equal(climbed('base, base .. "/a",'), ladder('base, base .. "/a",'), 'already complete');
	assert.equal(
		climbed('base, f(x, y), base .. "/a/b"'),
		ladder('base, f(x, y), base .. "/a", base .. "/a/b"')
	);
	assert.equal(
		climbed('self.root, self.root .. "/a/b"'),
		ladder('self.root, self.root .. "/a", self.root .. "/a/b"')
	);
	assert.equal(
		climbed('base, other, other .. "/a/b"'),
		ladder('base, other, other .. "/a", other .. "/a/b"')
	);
});

test('a file the step respelled gives its folder to the ladder of its base', () => {
	const file = '\nwrite(base .. "/a/b/x.lua")';
	const full = ladder('base, base .. "/a", base .. "/a/b"');
	assert.equal(climbed('base', file), full);
	assert.equal(climbed('base', file, file), ladder('base'), 'the step did not write it');
	assert.equal(climbed('other', file), ladder('other'));
	assert.equal(climbed('other, base .. "/z"', file), ladder('other, base .. "/z"'), 'no root here');
	assert.equal(climbed('base', '\nwrite(base .. "/../a/x.lua")'), ladder('base'));
	assert.equal(climbed('base', '\nwrite(base .. "/a..b/x.lua")'), ladder('base, base .. "/a..b"'));
});

test('a list of folders keeps the layout it was written with', () => {
	const text = (list) => `for _, d in ipairs({\n\t${list}\n}) do\n\tos.mkdir(d)\nend`;
	assert.equal(repairCoupled('', text('r, r .. "/a/b",')), text('r, r .. "/a", r .. "/a/b"'));
	const loop = 'for _, d in ipairs({ r, r .. "/a/b" }) do print(d) end';
	assert.equal(repairCoupled('', loop), loop, 'a loop that creates nothing');
});

/** A Windows fixture: the folders it creates, then the files it writes. */
const fixture = (created, written) =>
	[
		...created.map((folder) => `\tDirCreate(Base . "\\${folder}")`),
		...written.map((file) => `\tFileAppend("x", Base . "\\${file}")`),
		''
	].join('\n');

test('a Windows fixture creates the folder a respelled file lands in', () => {
	const repaired = (created, from, to) =>
		repairCoupled(fixture(created, from), fixture(created, to));
	assert.equal(
		repaired(['before'], ['before\\x.ahk'], ['after\\fs\\x.ahk']),
		fixture(['before', 'after\\fs'], ['after\\fs\\x.ahk'])
	);
	assert.equal(
		repaired(['before'], ['before\\deep\\x.ahk'], ['after\\x.ahk']),
		fixture(['before', 'after'], ['after\\x.ahk']),
		'the nearest folder above the old one'
	);
	assert.equal(
		repaired(['before'], ['before\\x.ahk', 'before\\y.ahk'], ['after\\x.ahk', 'after\\y.ahk']),
		fixture(['before', 'after'], ['after\\x.ahk', 'after\\y.ahk']),
		'once'
	);
	assert.equal(
		repaired(['a', 'b'], ['a\\x.ahk', 'b\\y.ahk'], ['c\\x.ahk', 'd\\y.ahk']),
		fixture(['a', 'c', 'b', 'd'], ['c\\x.ahk', 'd\\y.ahk'])
	);
});

test('the new folder is created beside the nearest one, wherever that stands', () => {
	const line = (folder) => `DirCreate(Base . "\\${folder}")`;
	const write = (file) => `Run(Base . "\\${file}")`;
	const fixed = (lines, from, to) => {
		const text = (files) => [...lines.map(line), ...files.map(write), ''].join('\n');
		return repairCoupled(text(from), text(to))
			.split('\n')
			.slice(0, -1 - to.length);
	};
	assert.deepEqual(fixed(['old'], ['old\\x.ahk'], ['new\\x.ahk']), ['old', 'new'].map(line));
	assert.deepEqual(
		fixed(['old', 'old\\deep', 'z'], ['old\\deep\\x.ahk'], ['new\\x.ahk']),
		['old', 'old\\deep', 'new', 'z'].map(line)
	);
	// Written in the other order than created.
	assert.deepEqual(
		fixed(['a', 'b'], ['b\\x.ahk', 'a\\y.ahk'], ['d\\x.ahk', 'c\\y.ahk']),
		['a', 'c', 'b', 'd'].map(line)
	);
});

test('a Windows fixture that needs no folder, or shows none, stays as written', () => {
	const kept = (was, is) => assert.equal(repairCoupled(was, is), is);
	kept(
		fixture(['before', 'after'], ['before\\x.ahk']),
		fixture(['before', 'after'], ['after\\x.ahk'])
	);
	kept(fixture(['other'], ['before\\x.ahk']), fixture(['other'], ['after\\x.ahk']));
	kept(fixture(['a'], ['a\\x.ahk']), fixture(['a'], ['a\\y.ahk']));
	kept(fixture(['a'], ['a\\x.ahk']), fixture(['a'], ['c\\x.ahk', 'd\\y.ahk']));
	const other = (base, folder) => `DirCreate(Base . "\\a")\nRun(${base} . "\\${folder}\\x.ahk")\n`;
	kept(other('Base', 'a'), other('Root', 'c'));
});

const READER = 'app/reader.lua';
/** A guard that quotes some needles from its reader. */
const guard = (...needles) =>
	`{ reader: '${READER}', needles: [${needles.map((n) => `'${n}'`).join(', ')}] }`;
const follow = (text, before, after) =>
	followGuardNeedles(text, (reader) => (reader === READER ? { before, after } : null));

test('a quoted needle becomes what its line holds after the step', () => {
	assert.equal(follow(guard('b/x'), 'a\n(b/x)\nz', 'a\n(c/d/x)\nz'), guard('c/d/x'));
	assert.equal(follow(guard('kept', 'b'), 'kept\n<b>', 'kept\n<c>'), guard('kept', 'c'));
	assert.equal(follow(guard('unknown'), 'a', 'b'), guard('unknown'), 'never was in the reader');
	assert.equal(
		followGuardNeedles(guard('b'), () => null),
		guard('b')
	);
	const quoted = String.raw`it\'s \\ here`;
	assert.equal(
		follow(guard(quoted), "<it's \\ here>", "<it's \\ there>"),
		guard(String.raw`it\'s \\ there`)
	);
	assert.equal(follow(guard('a]b'), '<a]b>', '<c]d>'), guard('c]d'));
});

test('lines that were added or removed are told apart by what surrounds the needle', () => {
	assert.equal(follow(guard('b'), 'x\n<b>', 'new\nx\n<c>'), guard('c'));
	const lost =
		/refusing --apply: the needle b quoted from app\/reader\.lua has no single rewritten line/;
	assert.throws(() => follow(guard('b'), 'x\n<b>', 'new\n<c>\n<d>'), lost);
	assert.throws(() => follow(guard('b'), '<b>', '(c)'), lost);
	assert.throws(() => follow(guard('b'), '<b>', '<c)'), lost);
	// « aba » around nothing: the ends of the line may not overlap.
	assert.throws(() => follow(guard('b'), 'aabaa', 'aaa'), lost);
	assert.equal(follow(guard('b'), 'aabaa', 'aaaa'), guard(''));
});

/** Applies one split of a scan scope and returns the list. */
function split(list, old, next) {
	const text = `roots = [\n${list.join('\n')}\n]\nend`;
	const rows = [{ kind: 'scope-split', file: 'x', old: old.join('\n'), new: next.join('\n') }];
	return rewriteText(text, rows, new Map(), 'x').split('\n').slice(1, -2);
}

test('a scan gains no folder it already reads', () => {
	assert.deepEqual(split(["'a',", "'z',"], ["'a',"], ["'a',", "'b',"]), ["'a',", "'b',", "'z',"]);
	assert.deepEqual(split(["'a',", "'b',"], ["'a',"], ["'b/c',"]), ["'b',"], 'below another');
	assert.deepEqual(split(["'a',", "'b',"], ["'a',"], ["'b',"]), ["'b',"], 'the same');
	assert.deepEqual(split(["'a',"], ["'a',"], ["'b',", "'b',"]), ["'b',"], 'twice at once');
	assert.deepEqual(split(["'a',", "'bc',"], ["'a',"], ["'b/c',"]), ["'b/c',", "'bc',"]);
	assert.deepEqual(split(["'a',", "R + 'b',"], ["'a',"], ["'b/c',"]), ["'b/c',", "R + 'b',"]);
	assert.deepEqual(split(["'a',", "'b', // y"], ["'a',"], ["'b/c',"]), ["'b/c',", "'b', // y"]);
	assert.deepEqual(split(['  "a/",', '  "b/",'], ['  "a/",'], ['  "b/c/",']), ['  "b/",']);
	assert.deepEqual(
		split(["'a',", "'b/c',"], ["'a',"], ["'b',"]),
		["'b',", "'b/c',"],
		'above another'
	);
});

/** Applies one row to a text and returns it. */
const applied = (text, kind, old, next) =>
	rewriteText(text, [{ kind, file: 'x', old, new: next }], new Map(), 'x');

test('only a line the split added is ever dropped', () => {
	// The list read a folder and one below it before the step: that is its business.
	const old = "'a',\n'a/x',";
	const list = (body) => `r = [\n${body}\n]`;
	assert.equal(applied(list(old), 'scope-split', old, `${old}\n'z',`), list(`${old}\n'z',`));
	assert.equal(
		applied(list("  'a',\n'b',"), 'scope-split', "'a',", "'a',\n'b/c',"),
		list("  'a',\n'b',")
	);
	const edit = applied(list("'a',\n'b',"), 'folder-edit', "'a',", "'b/c',");
	assert.equal(edit, list("'b/c',\n'b',"), 'an edit is applied as its author wrote it');
	const noted = applied(list("'a',\n'b',"), 'scope-split', "'a',", "// both\n'c',");
	assert.equal(noted, list("// both\n'c',\n'b',"));
});

test('a list is bounded by its own brackets, or by the ends of the text', () => {
	const row = ['scope-split', "'a',", "'b/c',"];
	const kept = (text) => assert.equal(applied(text, ...row), text.replace("'a',", "'b/c',"));
	kept("call(\n'b',\n)\nr = [\n'a',\n]\ncall(\n'b',\n)");
	kept("r = [\n[\n'b',\n],\n'a',\n[\n'b',\n],\n]");
	assert.equal(applied("'a',\n'b',", ...row), "'b',");
	assert.equal(applied("'b',\n'a',", ...row), "'b',");
	assert.equal(applied("'b',\n'y',\n'a',\n'z',", ...row), "'b',\n'y',\n'z',");
	assert.equal(applied("'a',\n'y',\n'b',", ...row), "'y',\n'b',");
});

test('another list of the same file does not count', () => {
	const text = "x = [\n'b',\n]\ny = [\n'a',\n]\nz = [\n'b',\n]";
	const rows = [{ kind: 'scope-split', file: 'x', old: "'a',", new: "'b/c'," }];
	assert.equal(rewriteText(text, rows, new Map(), 'x'), text.replace("'a',", "'b/c',"));
});

test('the paths given to Git go in batches a Windows command line can hold', () => {
	assert.deepEqual(pathBatches([]), []);
	assert.deepEqual(pathBatches(['aa', 'bb', 'cc'], 6), [['aa', 'bb'], ['cc']]);
	assert.deepEqual(pathBatches(['aa', 'bb', 'cc', 'dd'], 6), [
		['aa', 'bb'],
		['cc', 'dd']
	]);
	assert.deepEqual(pathBatches(['aa', 'bb', 'cc'], 5), [['aa'], ['bb'], ['cc']]);
	assert.deepEqual(pathBatches(['toolong', 'b'], 3), [['toolong'], ['b']]);
	const path = 'x'.repeat(99);
	assert.deepEqual(
		pathBatches(Array(161).fill(path)).map(({ length }) => length),
		[160, 1]
	);
	// One character past the limit starts another batch.
	const full = [...Array(159).fill(path), `${path}x`];
	assert.deepEqual(
		pathBatches(full).map(({ length }) => length),
		[159, 1]
	);
});
