// tools/test/mutation/tools/mutation-site/values.test.js

/**
 * ==============================================================================
 * MODULE: Values Sent To A Page
 * DESCRIPTION:
 * A page rebuilds what a test hands it from source text: each value has to come out
 * as it went in, and one that cannot has to be refused.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	componentStub,
	kindOf,
	recorder,
	snippet,
	svelteStub,
	toSource
} from '../../../../mutation/modules/svelte-site/values.mjs';

/** What a page makes of a value. */
const rebuilt = (value) => {
	const __site = {
		snippet: (html) => ({ snippet: html }),
		recorder: (name, result) => ({ recorder: name, result })
	};
	return new Function('__site', `return ${toSource(value)};`)(__site);
};

test('plain data comes out as it went in', () => {
	const values = [
		null,
		undefined,
		true,
		'a "b"\n\u2028',
		'5',
		5,
		-0,
		NaN,
		-Infinity,
		7n,
		[],
		[1, undefined, [null, -0]],
		{},
		{ a: 1, 'b c': [2], ['__proto__']: 3 }
	];
	for (const value of values) assert.deepEqual(rebuilt(value), value, toSource(value));
	assert.ok(Object.is(rebuilt(-0), -0));
	assert.ok(Object.is(rebuilt(0), 0));
	assert.ok(Object.hasOwn(rebuilt({ ['__proto__']: 3 }), '__proto__'));
});

test('an address, a date, a map and a set keep their class', () => {
	const when = new Date(86400123);
	const values = [
		new URL('https://a.test/b?c=1#d'),
		when,
		new Map([
			['a', new Set([1, when])],
			[{ b: 2 }, 'c']
		]),
		new Set(['x', ['y']])
	];
	for (const value of values) {
		assert.deepEqual(rebuilt(value), value);
		assert.equal(rebuilt(value).constructor, value.constructor);
	}
});

test('a function is sent as its source, whatever its form', async () => {
	const forms = {
		short(a) {
			return a + 1;
		},
		async later(a) {
			return a + 2;
		},
		arrow: (a) => a + 3,
		named: function named(a) {
			return a + 4;
		}
	};
	const sent = rebuilt(forms);
	assert.deepEqual(
		await Promise.all(Object.values(sent).map((send) => send(10))),
		[11, 12, 13, 14]
	);
	assert.throws(() => toSource(Math.max), {
		name: 'TypeError',
		message: `This function cannot be sent to a page: ${Math.max}`
	});
	assert.throws(() => toSource([Symbol('a')]), {
		name: 'TypeError',
		message: 'A symbol cannot be sent to a page'
	});
});

test('a snippet and a recorder are made by the page', () => {
	assert.deepEqual(rebuilt({ children: snippet('<b>"</b>') }), {
		children: { snippet: '<b>"</b>' }
	});
	assert.deepEqual(rebuilt([recorder('pick', { a: -0 }), recorder('none')]), [
		{ recorder: 'pick', result: { a: -0 } },
		{ recorder: 'none', result: undefined }
	]);
	assert.deepEqual(rebuilt(svelteStub('<p />')), { source: '<p />' });
});

test('each value of the harness says what it is, no other does', () => {
	const kinds = [snippet(''), recorder(''), svelteStub(''), componentStub('')].map(kindOf);
	assert.deepEqual(kinds, ['snippet', 'recorder', 'svelte', 'svelte']);
	for (const value of [null, undefined, 'snippet', 5, {}, [], () => {}])
		assert.equal(kindOf(value), undefined);
	// A test file and the harness may each have loaded this module: the mark is one of the process.
	const [mark] = Object.getOwnPropertySymbols(snippet(''));
	assert.equal(Symbol.keyFor(mark), 'svelte-site-mutation.kind');
});
