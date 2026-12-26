// tools/test/tools-codegen/a-g/analysis-data-cells.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Data Codegen, Cell and Table Details
 * DESCRIPTION:
 * Which characters an alphabetic block ends up with, what a dead cell carries
 * into the data, what the library and the corpus checks refuse or accept, and
 * the order of a corpus's count tables.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const layouts = require('../helpers/analysis-data-layouts-fixture.cjs');
const corpora = require('../helpers/analysis-data-corpora-fixture.cjs');

const SCRIPT = 'layouts/codegen-layout-analysis-data-js.cjs';
const checks = () => load(SCRIPT, { expose: ['checkChangePenalty', 'checkIdealLoad'] }).internals;

test('a backslash or a backquote moved to a letter keeps its US Shift partner', () => {
	const api = layouts.codegen();
	const rows = layouts.plain(
		api.fromAlphaBlock(layouts.block({ KeyQ: '\\', KeyW: '`' }), layouts.QWERTY).rows
	);
	assert.deepEqual(rows.KeyQ, ['\\', '|', null, null]);
	assert.deepEqual(rows.KeyW, ['`', '~', null, null]);
});

test('only the base and Shift characters of QWERTY are moved to free cells', () => {
	const qwerty = { ...layouts.QWERTY, Digit1: ['1', '!', '¹', null] };
	const api = layouts.codegen();
	const rows = layouts.plain(api.fromAlphaBlock(layouts.block({ KeyQ: '-' }), qwerty).rows);
	// The block took « - » off the number row, so a cell there is free.
	assert.notEqual(rows.Minus[0], '-');
	assert.equal(Object.values(rows).flat().includes('¹'), false);
});

test('a dead cell carries its state only, in the rows and in the rules', () => {
	const entry = layouts.whole(
		{ KeyA: [{ dead: 'x', note: 'source' }, null, null, null] },
		{ dead_rules: { x: { a: { dead: 'y', note: 'source' } }, y: { a: 'b' } } }
	);
	const layout = layouts.plain(layouts.fromRows(entry));
	assert.deepEqual(layout.rows.KeyA[0], { dead: 'x' });
	assert.deepEqual(layout.dead.x.a, { dead: 'y' });
});

test('dead rules that only enter one another are reached by no key', () => {
	const entry = layouts.whole(
		{ KeyA: ['a', null, null, null] },
		{ dead_rules: { p: { a: { dead: 'q' } }, q: { a: { dead: 'p' } } } }
	);
	assert.throws(() => layouts.fromRows(entry), /is on no key and no rule enters it/);
});

test('the built library refuses a left-out file duplicating an unknown layout', () => {
	const library = layouts.library();
	library.not_imported = [{ source: 'col', source_path: 'p', reason: 'r', same_as: 'nope' }];
	assert.throws(() => layouts.build(library), /p names nope, not in the library/);
});

test('a refused corpus file may be registered without a license', () => {
	const entries = { [corpora.TEXT]: { status: 'refused' }, [corpora.SNIPPET]: { status: 'hold' } };
	assert.doesNotThrow(() => corpora.register(entries, [corpora.TEXT, corpora.SNIPPET]));
});

test('count tables list the most frequent first, equal counts by name', () => {
	const api = corpora.codegen({ files: corpora.FILES, roots: [] });
	const { tables } = api.countCorpus(corpora.fakeEngine(false), corpora.fakeScores(), {
		...corpora.corpus(),
		file: '{corpus.languages}/fr/c.txt'
	});
	assert.deepEqual(Object.keys(tables.chars), ['c', 'a', 'b']);
});

test('only a tab-separated corpus states which column holds its text', () => {
	const built = corpora.catalogue([corpora.entry('c', { tsv_text_column: 2 })], {
		c: corpora.tableOf()
	});
	assert.equal(Object.hasOwn(built.catalogue[0].text, 'tsv_text_column'), false);
});

test('a largest change penalty of 1 is a positive number', () => {
	assert.doesNotThrow(() =>
		checks().checkChangePenalty({
			max_weight: 1,
			presets: { free: 0, firm: 1 },
			default_preset: 'free',
			default_limit: 0
		})
	);
});

test('the second finger of a hand may not carry less than the first', () => {
	const shares = { lp: 9, lr: 8, lm: 16, li: 17, rp: 8, rr: 9, rm: 16, ri: 17 };
	assert.throws(() => checks().checkIdealLoad(shares), /lr is below lp/);
});
