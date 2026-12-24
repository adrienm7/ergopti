// tools/test/mutation/tools/bench-ahk/ahk-boot-profile.test.js

/**
 * ==============================================================================
 * MODULE: Windows Boot Function Profile Tests
 * DESCRIPTION:
 * The marks dev/lib/ahk-boot-profile.cjs writes into a private driver
 * copy, the AutoHotkey runtime it appends, and the figures it reads back.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import Profile from '../../../../dev/lib/ahk-boot-profile.cjs';

// A helper that loads a marked file without the marks' class calls nothing
const mark = (id) =>
	`__BootProfileMarkLocal := IsSet(__BootProfileMark) ? __BootProfileMark("${id}") : 0`;
const marked = (source, busy = []) => Profile.markSource(source, new Set(busy));

test('a top-level function and a class method are marked on their first line', () => {
	assert.equal(marked('Foo() {\n\treturn 1\n}'), `Foo() {\n${mark('Foo')}\n\treturn 1\n}`);
	assert.equal(
		marked('class Box {\n\tOpen(a, b) {\n\t}\n\tstatic Shut() { \n\t}\n}'),
		`class Box {\n\tOpen(a, b) {\n${mark('Box.Open')}\n\t}\n\tstatic Shut() { \n${mark('Box.Shut')}\n\t}\n}`
	);
});

test('statements, hooks and indented lines without a class are left alone', () => {
	for (const line of [
		'if(x) {',
		'While(x) {',
		'for(x) {',
		'switch(x) {',
		'catch(e) {',
		'Loop(3) {',
		'else(x) {'
	])
		assert.equal(marked(`${line}\n}`), `${line}\n}`, line);
	// A name that only starts or ends like a statement is a function.
	assert.equal(marked('iffy() {\n}'), `iffy() {\n${mark('iffy')}\n}`);
	assert.equal(marked('Elsewhile() {\n}'), `Elsewhile() {\n${mark('Elsewhile')}\n}`);
	assert.equal(marked('__New() {\n}'), '__New() {\n}');
	assert.equal(marked('New__() {\n}'), `New__() {\n${mark('New__')}\n}`);
	assert.equal(marked('\tOrphan() {\n\t}'), '\tOrphan() {\n\t}');
	assert.equal(marked('x := Foo() {\n}'), 'x := Foo() {\n}');
	assert.equal(marked('Foo() { x\n}'), 'Foo() { x\n}');
	assert.equal(marked('  Foo() {\n  }'), '  Foo() {\n  }');
});

test('the class owns its methods only until its closing brace', () => {
	assert.equal(marked('class A {\n}\n\tLate() {\n\t}'), 'class A {\n}\n\tLate() {\n\t}');
	// A line holding « class » further on is no header, and a brace inside does not close.
	assert.equal(marked('; class A\n\tM() {\n\t}'), '; class A\n\tM() {\n\t}');
	assert.equal(
		marked('class A {\n\tx := {}\n\tM() {\n\t}'),
		`class A {\n\tx := {}\n\tM() {\n${mark('A.M')}\n\t}`
	);
});

test('a busy function and one assuming every variable global keep no mark', () => {
	assert.equal(marked('Foo() {\n}', ['Foo']), 'Foo() {\n}');
	assert.equal(marked('class A {\n\tM() {\n\t}\n}', ['A.M']), 'class A {\n\tM() {\n\t}\n}');
	for (const line of ['global', '\tglobal  ', '  Global ; why', 'global;x'])
		assert.equal(marked(`Foo() {\n${line}\n}`), `Foo() {\n${line}\n}`, line);
	assert.equal(marked('Foo() {\n\tglobal x\n}'), `Foo() {\n${mark('Foo')}\n\tglobal x\n}`);
	assert.equal(
		marked('Foo() {\n\tx := 1 global\n}'),
		`Foo() {\n${mark('Foo')}\n\tx := 1 global\n}`
	);
});

test('only the body of the function is searched for the assumption', () => {
	assert.equal(
		marked('A() {\n}\nB() {\n\tglobal\n}'),
		`A() {\n${mark('A')}\n}\nB() {\n\tglobal\n}`
	);
	assert.equal(
		marked('class C {\n\tA() {\n\t}\n\tB() {\n\t\tglobal\n\t}\n}'),
		`class C {\n\tA() {\n${mark('C.A')}\n\t}\n\tB() {\n\t\tglobal\n\t}\n}`
	);
	// The method's closing brace is the indented one, not an inner unindented text.
	assert.equal(
		marked('class C {\n\tA() {\n}\n\t\tglobal\n\t}\n}'),
		'class C {\n\tA() {\n}\n\t\tglobal\n\t}\n}'
	);
});

test('the profile marks every source outside vendor and tests, from the originals', (t) => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'boot-profile-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const files = [
		'a.ahk',
		'core/b.ahk',
		'vendor/c.ahk',
		'tests/d.ahk',
		'e.txt',
		'core/vendor/f.ahk',
		'core/.wrapper.ahk'
	];
	for (const file of files) {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), 'Été() {\n}\nF() {\n}');
	}
	const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
	const profile = Profile.createProfile(root);
	assert.equal(read('a.ahk'), 'Été() {\n}\nF() {\n}', 'nothing is written before mark()');
	profile.mark(new Set());
	for (const file of ['a.ahk', 'core/b.ahk', 'core/vendor/f.ahk'])
		assert.equal(read(file), `Été() {\n}\nF() {\n${mark('F')}\n}`, file);
	// A benchmark's own wrapper holds the marks: marked, they would call themselves
	for (const file of ['vendor/c.ahk', 'tests/d.ahk', 'e.txt', 'core/.wrapper.ahk'])
		assert.equal(read(file), 'Été() {\n}\nF() {\n}', file);
	profile.mark(new Set(['F']));
	assert.equal(read('a.ahk'), 'Été() {\n}\nF() {\n}', 'a second mark starts from the sources');
});

test('the AutoHotkey runtime is written exactly, with its report path', () => {
	assert.equal(Profile.MARK, '__BootProfileMark');
	assert.equal(
		Profile.profileRuntime('C:/r.tsv'),
		[
			'',
			'class __BootProfileMark {',
			'\tstatic Open := [], Figures := Map(), Report := "C:/r.tsv"',
			'\tstatic Clock() {',
			'\t\tDllCall("QueryPerformanceCounter", "Int64*", &Ticks := 0)',
			'\t\treturn Ticks',
			'\t}',
			'\t__New(Name) {',
			'\t\tthis.Name := Name',
			'\t\t__BootProfileMark.Open.Push(0)',
			'\t\tthis.Start := __BootProfileMark.Clock()',
			'\t}',
			'\t__Delete() {',
			'\t\tSpent := __BootProfileMark.Clock() - this.Start',
			'\t\tNested := __BootProfileMark.Open.Pop()',
			'\t\tif __BootProfileMark.Open.Length',
			'\t\t\t__BootProfileMark.Open[-1] += Spent',
			'\t\tFigure := __BootProfileMark.Figures.Get(this.Name, [0, 0, 0])',
			'\t\t__BootProfileMark.Figures[this.Name] := [Figure[1] + Spent, Figure[2] + Spent - Nested, Figure[3] + 1]',
			'\t}',
			'\tstatic Write() {',
			'\t\tDllCall("QueryPerformanceFrequency", "Int64*", &PerSecond := 0)',
			'\t\tText := ""',
			'\t\tfor Name, Figure in __BootProfileMark.Figures',
			'\t\t\tText .= Name . "`t" . Figure[1] * 1000 / PerSecond . "`t" . Figure[2] * 1000 / PerSecond . "`t" . Figure[3] . "`n"',
			'\t\ttry FileDelete(__BootProfileMark.Report)',
			'\t\tFileAppend(Text, __BootProfileMark.Report)',
			'\t}',
			'}',
			''
		].join('\n')
	);
});

test('a report is read by name, figures as numbers, blank lines skipped', () => {
	const read = Profile.readProfile('A\t2.5\t1.5\t3\nB.C\t10\t4\t251\r\n\r\nC\t1\t1\t1');
	assert.deepEqual(
		[...read],
		[
			['A', { total: 2.5, own: 1.5, calls: 3 }],
			['B.C', { total: 10, own: 4, calls: 251 }],
			['C', { total: 1, own: 1, calls: 1 }]
		]
	);
});

test('busy means more than 250 calls', () => {
	const profile = new Map([
		['at', { calls: 250 }],
		['over', { calls: 251 }],
		['under', { calls: 1 }]
	]);
	assert.deepEqual([...Profile.busyFunctions(profile)], ['over']);
});

test('the costliest functions are the medians of the boots that saw them', () => {
	const row = (total, own, calls) => ({ total, own, calls });
	const boots = [
		new Map([
			['a', row(30, 1, 7)],
			['b', row(5, 50, 2)]
		]),
		new Map([['a', row(10, 3, 8)]]),
		new Map([
			['a', row(20, 2, 9)],
			['b', row(7, 40, 3)],
			['c', row(1, 0, 123456)]
		])
	];
	assert.deepEqual(Profile.costliest(boots, 'total', 2), [
		'    20.0 ms      9 call(s)  a',
		'     7.0 ms      3 call(s)  b'
	]);
	assert.deepEqual(Profile.costliest(boots, 'own', 5), [
		'    50.0 ms      2 call(s)  b',
		'     2.0 ms      9 call(s)  a',
		'     0.0 ms 123456 call(s)  c'
	]);
});

test('the driver stages are read from its log, menu rows left out', () => {
	const log = [
		"Boot stage 'load' step 'read': wall=12.5 ms",
		"Pre-logger phase 'early' resources: wall=3 ms cpu=1",
		"Boot stage 'menu row' step 'x': wall=1 ms",
		"Boot stage 'the menu row' resources: wall=40.25 ms",
		"Other stage 'z' resources: wall=9 ms"
	].join('\n');
	assert.deepEqual(Profile.readStages(log), [
		['load, read', 12.5],
		['early', 3],
		['the menu row', 40.25]
	]);
});
