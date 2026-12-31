// tools/test/mutation/tools/modules/menu-source-route.test.js

/**
 * ==============================================================================
 * MODULE: Source Routes Of The Hotstrings Reader Tests
 * DESCRIPTION:
 * How menu-hotstring-language-binding.cjs ({tools.lib}/menu) follows a list of
 * statements in the text of a function: in order, each once, none of them after
 * a return on the same path, in Lua and in AutoHotkey.
 *
 * ROOT CAUSE ENCODED:
 * A statement after an early return is still in the file. A return inside another
 * branch, or whose value goes on over several lines, ends nothing before it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { internals } from '../lib/driver-owners.js';

const { bindings, owner, personalDefaultChoiceFlow, retainedChild, route } = internals(
	'menu-hotstring-language-binding.cjs',
	['bindings', 'owner', 'personalDefaultChoiceFlow', 'retainedChild', 'route']
);

test('one whole function is found, or the reason why not is said', () => {
	const NAME = 'local function f()';
	assert.equal(owner(`${NAME}\n\ta()\nend\n`, NAME, '.lua').trim(), 'a()');
	assert.equal(
		owner(`${NAME}\n\tif a then b() end\nend\n`, NAME, '.lua').trim(),
		'if a then b() end'
	);
	assert.equal(owner('F() {\n\tif A {\n\t\tB()\n\t}\n}\n', 'F() {', '.ahk').trim().at(-1), '}');
	for (const [source, name, extension, message] of [
		[undefined, NAME, '.lua', 'Missing physical Hotstrings source'],
		['', NAME, '.lua', 'One physical Hotstrings owner required'],
		[`${NAME} end\n${NAME} end`, NAME, '.lua', 'One physical Hotstrings owner required'],
		[`a() ${NAME} end`, NAME, '.lua', 'One physical Hotstrings owner required'],
		[`if a then\n${NAME} end end`, NAME, '.lua', 'One physical Hotstrings owner required'],
		[`${NAME}\n\ta()\n`, NAME, '.lua', 'Incomplete physical Hotstrings owner'],
		['F() {\n\tB()\n', 'F() {', '.ahk', 'Incomplete physical Hotstrings owner']
	])
		assert.throws(() => owner(source, name, extension), { message }, source);
});

const reaches = (source, extension = '.lua', depth = 0) =>
	route(source, extension, [['mark()', depth]]);

test('a Lua statement is reached unless a return on its own path comes first', () => {
	for (const source of [
		'mark()',
		'while a do return end\nmark()',
		'for i = 1, 2 do return end\nmark()',
		'if a then\nreturn\nend\nmark()',
		'if a then return elseif b then return else return end\nmark()',
		'local f = function() return end\nmark()',
		'local a = b.end\nmark()',
		'a::repeat until b\nmark()'
	])
		assert.equal(reaches(source), true, source);
	for (const source of [
		'',
		'mark()\nmark()',
		'return; mark()',
		'do return end\nmark()',
		'repeat return until a\nmark()',
		'if true then return end\nmark()',
		'return a(\n1,\n2)\nmark()',
		'return { a = 1,\nb = 2 }\nmark()',
		'return function()\na()\nend\nmark()',
		'return a and function() return 1 end\nmark()'
	])
		assert.equal(reaches(source), false, source);
	assert.equal(reaches('if a then return else mark() end', '.lua', 1), true, 'the other branch');
	assert.equal(reaches('if a then return end if b then mark() end', '.lua', 1), true);
	assert.equal(reaches('if a then return 1\nmark() end', '.lua', 1), false);
	assert.equal(reaches('return\nmark()'), true, 'Lua returns the call of the next line');
	assert.equal(reaches('return a)\nmark()'), false, 'a bracket too many ends the value');
	assert.equal(reaches('return {\na = mark(),\n}'), true, 'the returned value is computed');
});

test('a Windows statement is reached unless a return on its own path comes first', () => {
	const ahk = (source, depth) => reaches(source, '.ahk', depth);
	assert.equal(ahk('if A {\nreturn\n}\nmark()'), true);
	assert.equal(ahk('if true {\nreturn\n}\nmark()'), false);
	assert.equal(ahk('return\nmark()'), false);
	assert.equal(ahk('return Map("a", 1,\n"b", 2)\nmark()'), false);
	assert.equal(ahk('return Map("a", 1,\n"b", mark())'), true);
	assert.equal(ahk('return A\nif B {\nmark()\n}', 1), false);
});

test('the statements of a route come in their order', () => {
	const both = (source) => route(source, '.lua', [['first()'], ['second()']]);
	assert.equal(both('first() second()'), true);
	assert.equal(both('second() first()'), false);
	assert.equal(both('first() first() second()'), false);
	assert.equal(both('first() a.second()'), false, 'a field is another name');
	assert.equal(route('a("x")', '.lua', [['a("x")']]), true);
	assert.equal(route("a('x')", '.lua', [['a("x")']]), false, 'the quotes are part of the text');
});

test('each place that gives a name a value is counted', () => {
	const count = (source, extension = '.lua') => bindings(source, extension, 'a').length;
	for (const [source, places] of [
		['a = 1', 1],
		['local a', 1],
		['local b, a', 1],
		['local b, a = 1', 1],
		['b, a = 1, 2', 1],
		['f(b, a)', 0],
		['x.a = 1', 0],
		['x[a] = 1', 0],
		['b = a', 0]
	])
		assert.equal(count(source), places, source);
	assert.equal(count('a := 1\nb := a\nx.a := 2', '.ahk'), 1);
});

test('a child kept for its parent is not replaced on the way', () => {
	const kept = (between) =>
		retainedChild(
			`local a = make()\n${between}\nuse(a)`,
			'.lua',
			'a',
			'local a = make()',
			'use(a)',
			0
		);
	assert.equal(kept('b = 1'), true);
	for (const between of ['a = nil', 'local a', 'local a = make()', 'use(a)'])
		assert.equal(kept(between), false, between);
	const early = 'use(a)\nlocal a = make()';
	assert.equal(retainedChild(early, '.lua', 'a', 'local a = make()', 'use(a)', 0), false);
});

test('a Windows refusal of a choice is one return under its own condition', () => {
	const proof = { refusal: 'if !A\n\treturn []', depth: 0, frameDepth: 0 };
	const FRAME = 'if !(DefaultFrame is Array)\n\t\t\treturn []';
	const flow = personalDefaultChoiceFlow(`${proof.refusal}\n${FRAME}`, proof);
	const returns = flow.tokens.flatMap((t, at) => (t.value === 'return' ? [flow.contexts[at]] : []));
	assert.deepEqual(
		returns.map((contexts) => contexts.length),
		[1, 1],
		'each return belongs to its condition'
	);
	const ONE = 'One actual conditional default-choice refusal';
	for (const [source, own, message] of [
		[FRAME, proof, ONE],
		[proof.refusal, proof, ONE],
		[
			`if !A\n\tB()\n${FRAME}`,
			{ ...proof, refusal: 'if !A\n\tB()' },
			'One actual guarded refusal body'
		]
	])
		assert.throws(() => personalDefaultChoiceFlow(source, own), { message }, source);
});
