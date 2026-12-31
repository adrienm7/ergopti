// tools/test/mutation/tools/mutation-ahk/once.test.js

/**
 * ==============================================================================
 * MODULE: What A Static Value Enters, Value By Value
 * DESCRIPTION:
 * A static value is computed once a process: what it enters counts for every test of
 * its function. Each shape of such a value, and what is kept of it between runs.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	addAll,
	driverSources,
	OnceCredit,
	onceValues,
	ownersBeyond
} from '../../../../mutation/ahk-once.cjs';
import { listFunctions } from '../../../../mutation/ahk-syntax.cjs';

/** The values noted in a function holding some lines. */
const values = (...lines) => {
	const source = `F() {\n${lines.map((line) => `\t${line}`).join('\n')}\n}\n`;
	return onceValues(source, listFunctions(source)).map(({ start, end }) =>
		source.slice(start, end)
	);
};

test('each static value that calls something is noted, whatever stands beside it', () => {
	assert.deepEqual(values('static A, B := G(1)'), ['G(1)']);
	assert.deepEqual(values('static A := G(1), B, C := H(2)', 'return A'), ['G(1)', 'H(2)']);
	assert.deepEqual(values('static A := 1', '(B).C(2)'), [], 'the next line is no part of it');
	assert.deepEqual(values('static', 'A := G(1)'), []);
	assert.deepEqual(values('static Inner() => G(1)'), [], 'a static function is no value');
});

test('a value opening with a text laid out below its line is left alone', () => {
	assert.deepEqual(values('static A :=', '(', 'text', ') . G(1)'), []);
});

test('a source whose static value runs code of a module is measured with it', () => {
	const others = new Map(
		Object.entries({
			'calls.ahk': 'A() {\n\tstatic Held := Build()\n}\n',
			'makes.ahk': 'A() {\n\tstatic Held := SHOP(1)\n}\n',
			'reads.ahk': 'A() {\n\tstatic Held := Pick(Shop)\n}\n',
			'member.ahk': 'A() {\n\tstatic Held := Other.Build()\n}\n',
			'later.ahk': 'A() {\n\treturn Build()\n}\n',
			'apart.ahk': 'A() {\n\tstatic Held := Else()\n}\n'
		})
	);
	const module = ['Build() => 1\n', 'class Shop {\n}\n'];
	assert.deepEqual(ownersBeyond(others, module), ['calls.ahk', 'makes.ahk', 'reads.ahk']);
	assert.deepEqual(ownersBeyond(others, []), []);
	const own = others.get('calls.ahk');
	assert.deepEqual(ownersBeyond(others, [...module, own]), ['makes.ahk', 'reads.ahk'], 'a copy');
});

test('a source of the driver is no test, no other kind of file and nothing others wrote', () => {
	const files = ['w/a.ahk', 'w/a.json', 'w/tests/b.ahk', 'w/vendor/c.ahk', 'w/vendors.ahk'];
	assert.deepEqual(driverSources(files), ['w/a.ahk', 'w/vendors.ahk']);
});

/** Sources numbered as a lane numbers them, by file name. */
function sourcesOf(texts) {
	let next = 1;
	return Object.entries(texts).map(([file, source]) => {
		const functions = listFunctions(source);
		return { file, source, functions, hash: 'h', ids: functions.map(() => next++) };
	});
}

const OWNER = 'Owner() {\n\tstatic A := Build()\n}\nPlain() => 1\n';

test('what several runs noted of one function is added up', () => {
	const known = new Map([[1, new Set([4])]]);
	addAll(
		known,
		new Map([
			[1, new Set([5])],
			[2, new Set([6])]
		])
	);
	assert.deepEqual(
		[...known].map(([id, entered]) => [id, [...entered]]),
		[
			[1, [4, 5]],
			[2, [6]]
		]
	);
});

test('a run keeps only what it noted, beside what is known', () => {
	const cache = new Map();
	const sources = sourcesOf({ 'owner.ahk': OWNER, 'built.ahk': 'Build() => 1\nOther() => 2\n' });
	const credit = new OnceCredit(cache, sources, sources);
	credit.keep(new Map([[2, new Set([3])]]));
	assert.equal(cache.size, 0, 'the second function owns no static value');
	credit.keep(new Map([[1, new Set([3])]]));
	credit.keep(new Map([[1, new Set([4])]]));
	assert.deepEqual(cache.get(credit.key(sources[0], sources[1])), { 0: [0, 1] });
	let written = 0;
	credit.cache = { get: (key) => cache.get(key), set: () => (written += 1) };
	credit.keep(new Map([[1, new Set([4])]]));
	assert.equal(written, 0, 'what is known is not written again');
});

test('beside the judged source, only one whose values name its classes is read', () => {
	const sources = sourcesOf({
		'owner.ahk': OWNER.replace('Build()', 'Box()'),
		'box.ahk': 'class Box {\n\t__New() {\n\t}\n}\n',
		'far.ahk': 'Far() {\n\tstatic A := Elsewhere()\n}\n'
	});
	const { relevant } = new OnceCredit(new Map(), sources, [sources[1]]);
	assert.deepEqual(
		relevant.map(({ from }) => from.file),
		['owner.ahk', 'box.ahk']
	);
});

/** The test files asked, when each enters the owners given and none told anything. */
function asked(entering) {
	const text =
		'One() {\n\tstatic A := Build()\n}\nTwo() {\n\tstatic B := Build()\n}\nBuild() => 1\n';
	const [source] = sourcesOf({ 'all.ahk': text });
	const kept = (file) => ({ told: false, reached: [[0, entering[file]]] });
	return new OnceCredit(new Map(), [source], [source]).telling(Object.keys(entering), kept);
}

test('one test file is asked for each value nobody told of, and none twice', () => {
	assert.deepEqual(asked({ 'a.ahk': [0] }), ['a.ahk'], 'the only one entering it');
	assert.deepEqual(asked({ 'a.ahk': [1], 'b.ahk': [0, 1] }), ['b.ahk'], 'one tells of both');
	assert.deepEqual(asked({ 'a.ahk': [0], 'b.ahk': [1] }), ['a.ahk', 'b.ahk']);
	assert.deepEqual(asked({ 'a.ahk': [2] }), []);
});

/** The tests counted for each function, by its name, once the values told what they enter. */
function credited(entered, tests) {
	const names = ['One', 'Two', 'Deep'];
	const [source] = sourcesOf({
		'all.ahk': 'One() {\n\tstatic A := Two()\n}\nTwo() {\n\tstatic B := Deep()\n}\nDeep() => 1\n'
	});
	const credit = new OnceCredit(new Map(), [source], [source]);
	const id = (name) => names.indexOf(name) + 1;
	credit.keep(
		new Map(Object.entries(entered).map(([owner, list]) => [id(owner), new Set(list.map(id))]))
	);
	const measured = new Map(Object.entries(tests).map(([name, list]) => [id(name), list]));
	credit.credit(measured);
	return Object.fromEntries(names.map((name) => [name, measured.get(id(name))]));
}

test('a test of a function counts for all its values lead to', () => {
	const entered = { One: ['Two'], Two: ['Deep'] };
	const tests = { One: ['first'], Two: ['second'], Deep: ['second'] };
	assert.deepEqual(credited(entered, tests), {
		One: ['first'],
		Two: ['second', 'first'],
		Deep: ['second', 'first']
	});
});

test('values that lead to each other are followed once', () => {
	const entered = { One: ['Two'], Two: ['One'] };
	assert.deepEqual(credited(entered, { One: ['first'], Two: ['second'] }), {
		One: ['first', 'second'],
		Two: ['second', 'first'],
		Deep: undefined
	});
});
