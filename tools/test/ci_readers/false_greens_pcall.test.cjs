// tools/test/ci_readers/false_greens_pcall.test.cjs

/**
 * ==============================================================================
 * MODULE: Lua Protected Call Detection Tests
 * DESCRIPTION:
 * An assertion on the status of a pcall says that the call returned, and an assertion in a
 * pcall whose status is dropped cannot fail: both are named, with the honest uses beside.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const test = require('node:test');
const { Finder, ROOT, over } = require('./support/false_greens.cjs');

const status = over(Finder.findPcallOnly, '.lua');
const dropped = over(Finder.findPcallSwallowedAssertions, '.lua');
/** The same lines in a registered case, which begins on line 1. */
const tried = (...lines) =>
	status('it("a", function()', ...lines.map((line) => `  ${line}`), 'end)');

test('an assertion on a status alone is named', () => {
	assert.deepEqual(
		Finder.findPcallOnly(path.join(ROOT, 'a/b.lua'), 'local ok = pcall(f)\nassert_true(ok)'),
		[
			{
				file: 'a/b.lua',
				line: 2,
				text: 'assert_true(ok)',
				detail: '"ok" is a pcall status, not a result'
			}
		]
	);
	assert.deepEqual(Finder.findPcallOnly(path.join(ROOT, 'a/b.lua'), '\n assert(pcall(f))'), [
		{
			file: 'a/b.lua',
			line: 2,
			text: 'assert(pcall(f))',
			detail: 'asserts only that the call returned'
		}
	]);
	for (const [assign, check] of [
		['local ok = pcall(f)', 'assert( ok , "a")'],
		['local ok, err = pcall(f)', 'h.assert_true(ok)'],
		['local  ok,err=pcall (f)', 'h.assert_eq(ok, true)'],
		['ok = pcall(f)', 'h.assert_true(ok)'],
		['  ok = pcall(f)', 'h.assert_true(ok)'],
		['if x then local ok = pcall(f) end', 'h.assert_true(ok)'],
		['local ok = pcall(f)', 'h.assert_eq(ok, false or true)'],
		['local ok = pcall(f)', 'h.assert_true(ok, false)']
	])
		assert.deepEqual(status(assign, check), [`2: ${check}`], assign);
});

test('a status said to be false is a refusal, and proves it', () => {
	for (const check of [
		'h.assert_false(ok)',
		'h.assert_eq(ok, false)',
		'h.assert_equal(ok,false, "a")'
	])
		assert.deepEqual(status('local ok = pcall(f)', check), [], check);
	for (const check of [
		'h.assert_false(pcall(f))',
		'h.assert_eq(pcall(f), false)',
		"h.assert_equal(pcall(f, ')', \"\\\")\"), false, 'a')",
		'h.assert_eq(pcall(f, g(1)), false)'
	])
		assert.deepEqual(status(check), [], check);
	for (const check of [
		'h.assert_eq(pcall(f), true)',
		'h.assert_eq(pcall(f, false), true)',
		'h.assert_true(pcall(f), false)',
		'h.assert_eq(pcall(f',
		'h.assert_false(x) h.assert_true(pcall(f))',
		'h.assert_true(pcall(f)) h.assert_true(pcall(g))'
	])
		assert.deepEqual(status(check), [`1: ${check}`], check);
});

test('a result asserted beside the status is what the test is about', () => {
	const read = (...checks) => status('local ok, a, b = pcall(f)', 'h.assert_true(ok)', ...checks);
	assert.deepEqual(read('h.assert_eq(a, 1)'), []);
	assert.deepEqual(read('h.assert_eq(1, b)'), []);
	assert.deepEqual(read('h.assert_eq(ab, 1)'), ['2: h.assert_true(ok)']);
	assert.deepEqual(read('-- h.assert_eq(a, 1)'), ['2: h.assert_true(ok)']);
	assert.deepEqual(
		read(...Array(9).fill('x()'), 'h.assert_eq(a, 1)'),
		[],
		'the eleventh line after'
	);
	assert.deepEqual(
		read(...Array(10).fill('x()'), 'h.assert_eq(a, 1)'),
		['2: h.assert_true(ok)'],
		'the twelfth'
	);
	assert.deepEqual(
		status('ok, a = pcall(f)', 'h.assert_true(ok)'),
		[],
		'its result lives on elsewhere'
	);
});

test('a status is followed for the seven lines after its call', () => {
	const late = (count) => status('local ok = pcall(f)', ...Array(count).fill('x()'), 'assert(ok)');
	assert.deepEqual(late(6), ['8: assert(ok)']);
	assert.deepEqual(late(7), []);
	assert.deepEqual(status('local ok = pcall(f)', '-- assert(ok)'), []);
	assert.deepEqual(status('-- local ok = pcall(f)', 'assert(ok)'), []);
	assert.deepEqual(status('-- assert(pcall(f))'), []);
	assert.deepEqual(
		status('local ok = pcall(f)', 'assert(ok)', 'assert(ok)'),
		['2: assert(ok)'],
		'named once'
	);
	assert.deepEqual(status('local ok = pcall(f)', 'assert(okay)', 'x.ok = pcall(f)'), []);
});

test('a later assertion of the same case makes the status a mere precondition', () => {
	for (const later of ['h.assert_eq(seen, 1)', 'assert_true( seen )', 'h.assert_eq(count(ok), 1)'])
		for (const first of [['local ok = pcall(f)', 'h.assert_true(ok)'], ['h.assert_true(pcall(f))']])
			assert.deepEqual(tried(...first, 'x()', later), [], later);
});

test('what asserts nothing more does not', () => {
	for (const later of [
		'-- h.assert_eq(seen, 1)',
		'h.assert_true(ok)',
		'h.assert_true(true)',
		'h.assert_eq(false, x)',
		'h.assert_eq(nil, x)',
		'h.assert_true(pcall(g))',
		'x()'
	])
		assert.ok(
			tried('local ok = pcall(f)', 'h.assert_true(ok)', later).includes(
				'3:   h.assert_true(ok)'.replace('  ', '')
			),
			later
		);
	assert.deepEqual(
		tried(
			'local first = pcall(f)',
			'other = pcall(g)',
			'h.assert_true(pcall(h))',
			'h.assert_true(first)',
			'h.assert_true(other)'
		).includes('4: h.assert_true(pcall(h))'),
		true,
		'the statuses of the case, wherever they are set'
	);
	assert.deepEqual(
		tried('h.assert_eq(seen, 1)', 'h.assert_true(pcall(f))'),
		['3: h.assert_true(pcall(f))'],
		'before it'
	);
	assert.deepEqual(
		tried('-- local seen = pcall(g)', 'h.assert_true(pcall(f))', 'h.assert_eq(seen, 1)'),
		[],
		'a status only a comment sets is a value'
	);
});

test('the assertions of the next case are its own', () => {
	const next = ['', '  h.it("b", function()', '    h.assert_eq(seen, 1)', '  end)'];
	for (const name of ['it', 'h.it', 'helpers.it'])
		assert.deepEqual(
			status(
				`  ${name} ("a", function()`,
				'    if x then',
				'    end)',
				'    assert(pcall(f))',
				'  end )',
				...next
			),
			['4: assert(pcall(f))'],
			name
		);
	assert.deepEqual(
		status('assert(pcall(f))', ...next),
		['1: assert(pcall(f))'],
		'outside any case'
	);
	assert.deepEqual(
		status('\tit("a", function()', '\t\tassert(pcall(f))', '\t\th.assert_eq(seen, 1)'),
		[],
		'a case never closed'
	);
	assert.deepEqual(status('emit("a", function()', 'assert(pcall(f))', 'h.assert_eq(seen, 1)'), [
		'2: assert(pcall(f))'
	]);
});

test('an assertion in a pcall that drops its status is named', () => {
	assert.deepEqual(
		Finder.findPcallSwallowedAssertions(
			path.join(ROOT, 'a/b.lua'),
			'\n pcall(function() assert(x) end)'
		),
		[
			{
				file: 'a/b.lua',
				line: 2,
				text: 'pcall(function() assert(x) end)',
				detail: 'pcall status is dropped — a failed assertion inside it is swallowed'
			}
		]
	);
	for (const line of [
		'pcall (function() h.assert_eq(1, x) end)',
		'xpcall(function() h:expect(x) end, print)',
		'x() ; pcall(function() assert(x) end)',
		'if x then pcall(function() assert(x) end) end',
		'if x then y() else pcall(function() assert(x) end) end',
		'do pcall(function() assert(x) end) end',
		'if x then y() end pcall(function() assert(x) end)',
		'local _ = pcall(function() assert(x) end)',
		'local _, err = pcall(function() assert(x) end)\nprint(_)',
		'local ok = pcall(function() assert(x) end)',
		'ok = pcall(function() assert(x) end)',
		'local ok, err = pcall(function() assert(x) end)\nprint(err)',
		'local ok = pcall(function() assert(x) end)\nx.ok = 1\nlook = 2',
		'local ok = pcall(function() assert(x) end)\nok = pcall(f)\nprint(ok)',
		'local ok = pcall(function() assert(x) end)\nlocal ok, err = f()\nprint(ok)',
		'local ok = pcall(function() assert(x) end)\nlocal a, ok = f()\nprint(ok)'
	])
		assert.deepEqual(dropped(...line.split('\n')), [`1: ${line.split('\n')[0]}`], line);
});

test('a status that something reads is kept', () => {
	for (const line of [
		'local ok = pcall(function() assert(x) end)\nprint(ok)',
		'local ok = pcall(function() assert(x) end)\nif ok == false then error("a") end',
		'local ok = pcall(function() assert(x) end)\nok, err = ok == true, 1'.replace(
			'ok, err = ok == true, 1',
			'x = ok'
		),
		'local ok = pcall(function() assert(x) end)\nreturn ok',
		'return pcall(function() assert(x) end)',
		'h.assert_true(pcall(function() assert(x) end))',
		'x = 1 + pcall(function() assert(x) end)',
		'if not pcall(function() assert(x) end) then error() end',
		'h.pcall(function() assert(x) end)',
		'mypcall(function() assert(x) end)'
	])
		assert.deepEqual(dropped(...line.split('\n')), [], line);
});

test('a pcall that swallows no assertion is left alone', () => {
	for (const line of [
		'pcall(function() x() end)',
		'pcall(function() x("assert(1)") end) -- assert(x)',
		'pcall(function() x() end) assert(x)',
		'pcall(f, assert(x))',
		'pcall(f)',
		'pcall("a")',
		'-- pcall(function() assert(x) end)'
	])
		assert.deepEqual(dropped(line), [], line);
});

test('a function of the file handed to pcall is judged by its own body', () => {
	const call = (define, target = 'check') =>
		dropped(...define.split('\n'), `pcall(${target}, 1)`).length;
	for (const define of [
		'local function check() assert(x) end',
		'function M.check() assert(x) end',
		'function M:check()\n  if a then b() end\n  assert(x)\nend',
		'local check = function() assert(x) end',
		'local function check()\n  for i = 1, 2 do x() end\n  while a do b() end\n  repeat c() until d\n  do e() end\n  assert(x)\nend',
		'local function check()\n  if a then return end\n  h.expect_one(x)'
	])
		assert.equal(call(define), 1, define);
	for (const define of [
		'local function check() x() end\nassert(y)',
		'local function check()\n  for i = 1, 2 do x() end\nend\nassert(y)',
		'local function check()\n  while a do b() end\nend\nassert(y)',
		'local function check()\n  repeat c() until d\nend\nassert(y)',
		'local function check()\n  if a then b() end\nend\nassert(y)',
		'local function other() assert(x) end'
	])
		assert.equal(call(define), 0, define);
	assert.equal(call('function M.check() assert(x) end', 'M.check'), 1);
	assert.equal(call('function M.check() assert(x) end', 'M.checked'), 0);
});
