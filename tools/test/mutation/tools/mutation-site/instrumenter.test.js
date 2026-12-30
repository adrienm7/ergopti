// tools/test/mutation/tools/mutation-site/instrumenter.test.js

/**
 * ==============================================================================
 * MODULE: Components Stryker Can Read
 * DESCRIPTION:
 * The template code Stryker takes for something else is written in another form of
 * the same value, and the real instrumenter then takes the components of the site.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

import {
	prepareInstrumenter,
	wrapObjects
} from '../../../../mutation/modules/svelte-site/instrumenter.mjs';

test('every object that is a whole tag is written as a value', () => {
	const cases = {
		'<A b={{ c: 1 }} d={{ e: {} }} />{#if f}<G h={{}} />{/if}':
			'<A b={(0, { c: 1 })} d={(0, { e: {} })} />{#if f}<G h={(0, {})} />{/if}',
		'<A b={[{}]} c={d} {...{ e: 1 }} />f': '<A b={[{}]} c={d} {...{ e: 1 }} />f',
		'<script>\n\tconst a = { b: 1 };\n</script>\n{a.b}':
			'<script>\n\tconst a = { b: 1 };\n</script>\n{a.b}'
	};
	for (const [source, written] of Object.entries(cases)) assert.equal(wrapObjects(source), written);
});

test('names taken out of a value are declared one by one, each value under its own name', () => {
	assert.equal(
		wrapObjects(
			'{#each a as b}{@const { c, d } = b.e}{@const { f } = g({ h: 1 })}{c}{d}{f}{/each}'
		),
		'{#each a as b}{@const __pattern0 = b.e}{@const c = __pattern0.c}{@const d = __pattern0.d}' +
			'{@const __pattern1 = g({ h: 1 })}{@const f = __pattern1.f}{c}{d}{f}{/each}'
	);
});

test('any other declaration of a template is left as it is', () => {
	for (const declared of ['b = a', '[b] = a', '{ b = 1 } = a', '{ c: b } = a', '{ c, ...b } = a']) {
		const source = `{#if a}{@const ${declared}}{b}{/if}`;
		assert.equal(wrapObjects(source), source);
	}
});

test('the instrumenter of Stryker is given the components so, and no other file', async () => {
	const own = createRequire(
		createRequire(import.meta.url).resolve('@stryker-mutator/core/package.json')
	);
	const { Instrumenter } = await import(own.resolve('@stryker-mutator/instrumenter'));
	const { prototype } = Instrumenter;
	const real = prototype.instrument;
	const asked = [];
	prototype.instrument = function (...given) {
		asked.push([this, ...given]);
		return 'done';
	};
	try {
		await prepareInstrumenter();
		const [self, options] = [{}, { a: 1 }];
		const files = [
			{ name: 'a/B.svelte', content: '<A b={{}} />', mutate: true },
			{ name: 'b.js', content: '<A b={{}} />' }
		];
		assert.equal(prototype.instrument.call(self, files, options), 'done');
		assert.equal(asked[0][0], self);
		assert.equal(asked[0][2], options);
		assert.deepEqual(asked[0][1], [
			{ name: 'a/B.svelte', content: '<A b={(0, {})} />', mutate: true },
			files[1]
		]);
	} finally {
		prototype.instrument = real;
	}
});
