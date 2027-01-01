// tools/test/mutation/tools/lib-units/names-and-texts.test.js

/**
 * ==============================================================================
 * MODULE: Names And Texts The Tools Read
 * DESCRIPTION:
 * A product name is found whole in a text, whatever shorter name it starts with; the
 * name of an element is a tag only behind its « < »; two seeds give two sequences.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import products from '../../../../lib/product/products.cjs';
import random from '../../../../lib/seeded-random.cjs';
import strip from '../../../../lib/text/html-strip.cjs';

const { brandSource, manifest } = products;
const { stripHtmlBlocks } = strip;

test('each name of the product is found whole', () => {
	const { app, layout } = manifest.products;
	const names = [app.current, ...app.former]
		.flatMap(({ display, file_stem }) => [display, file_stem])
		.concat(layout.current.display)
		.filter(Boolean);
	const brand = new RegExp(brandSource());
	for (const name of names) assert.equal(brand.exec(`the ${name}, here`)[0], name);
	// A sign of a name is that sign, not a rule of the pattern.
	for (const name of names.filter((one) => one.endsWith('+')))
		assert.equal(brand.exec(`${name}+`)[0], name);
});

test('the name of an element without its opening sign is text', () => {
	const text = 'xscript>y</script>z';
	for (const before of ['', '<b>', '<b></b>'])
		assert.equal(stripHtmlBlocks(before + text, ['script']), before + text);
	assert.equal(stripHtmlBlocks(`<!-- -->${text}`, ['script']), text);
});

test('two seeds that follow each other give two sequences', () => {
	const first = (seed) => random.seeded(seed)();
	assert.equal(new Set([0, 1, 2, 3].map(first)).size, 4);
	assert.equal(first(2), first(2));
});
