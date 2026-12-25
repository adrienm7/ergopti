// tools/test/svelte-site/server/site-server-layout-extras.test.mjs

/**
 * ==============================================================================
 * MODULE: Extended Layout Behaviour
 * DESCRIPTION:
 * Runs lib/server/layout-extras.server.js over the hotstring files the drivers
 * load, and over changed copies of them for what stops a build.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const real = await loadServerModule('hotstring-catalogue.server.js');

const load = ({ change = (file, sections) => sections, keys, drawn = [] } = {}) =>
	loadServerModule('layout-extras.server.js', {
		'./hotstring-catalogue.server.js': {
			loadCatalogueSections: (file, language, folder) =>
				change(file, real.loadCatalogueSections(file, language, folder))
		},
		'./board-use.server.js': {
			rollBoard: (board, layer) => {
				drawn.push({ ...board, layer });
				return `<svg ${board.id}>`;
			}
		},
		...(keys && { './data.server.js': { keyTexts: () => keys } })
	});

/** The files with more entries in one section. */
const adding = (id, ...entries) => ({
	change: (file, sections) =>
		sections.map((section) =>
			section.id === id ? { ...section, entries: [...section.entries, ...entries] } : section
		)
});

const IDS = ['rolls', 'comma', 'qu', 'suffixes', 'circumflex', 'vowels', 'code'];
const DRAWN = ['sx', ',e', 'qi', 'às', 'êo', 'éà', '$='];

test('every group, in order, each example written by a replacement of the files', async () => {
	for (const [language, counts] of [
		['en', [5, 6, 4, 5, 5, 4, 6]],
		['fr', [5, 6, 4, 5, 5, 4, 6]]
	]) {
		const drawn = [];
		const { plusGroups } = await load({ drawn });
		const groups = plusGroups(language);
		assert.deepEqual(
			groups.map(({ id }) => id),
			IDS
		);
		assert.deepEqual(
			groups.map(({ examples }) => examples.length),
			counts
		);
		assert.deepEqual(
			groups.map(({ lang }) => lang),
			[undefined, undefined, undefined, undefined, 'fr', 'fr', undefined]
		);
		for (const [index, { id, drawn: picture, examples, entries }] of groups.entries()) {
			assert.equal(picture.typed, DRAWN[index]);
			assert.equal(picture.written, new Map(entries).get(picture.typed));
			assert.ok(picture.written, id);
			assert.equal(picture.svg, `<svg plus-${id}>`);
			const written = new Map(entries);
			assert.equal(written.size, entries.length, id);
			for (const { before, typed, after, word } of examples) {
				assert.equal(before + written.get(typed) + after, word);
				assert.ok(written.get(typed) && word, `${id} ${typed}`);
			}
		}
		assert.deepEqual(
			drawn.map(({ id }) => id),
			IDS.map((id) => `plus-${id}`)
		);
		assert.deepEqual(
			drawn.map(({ layer }) => layer),
			['base', 'base', 'base', 'base', 'base', 'base', 'option']
		);
		for (const board of drawn) assert.equal(board.codes.length, 2, board.id);
	}
});

test('the drawn keys are those that type each character', async () => {
	const drawn = [];
	const { plusGroups } = await load({ drawn });
	const groups = plusGroups('en');
	const { keyTexts } = await loadServerModule('data.server.js');
	for (const [index, { codes, layer }] of drawn.entries())
		assert.equal(
			codes.map((code) => keyTexts()[code][layer]).join(''),
			groups[index].drawn.typed
		);
});

test('a key the layout lacks stops the build', async () => {
	const { plusGroups } = await load({ keys: { KeyS: { base: 's' } } });
	assert.throws(() => plusGroups('en'), new Error('extended layout: no key types x on base'));
});

test('an entry that changes nothing is left out, and each is listed once', async () => {
	const { plusGroups } = await load(adding('hc', ['same', 'same'], ['dup', 'one'], ['dup', 'two']));
	const [rolls] = plusGroups('en');
	const written = new Map(rolls.entries);
	assert.equal(written.has('same'), false);
	assert.equal(written.get('dup'), 'two');
	assert.equal(rolls.entries.filter(([typed]) => typed === 'dup').length, 1);
});

test('a symbol loses the spaces the app sets around it, a word keeps them', async () => {
	const code = (await load(adding('not_equal', [' q z ', ' a\tb '], ['x y', 'xy']))).plusGroups('en');
	const symbols = new Map(code.at(-1).entries);
	assert.equal(symbols.get('qz'), 'ab');
	assert.equal(symbols.has('xy'), false);
	const [rolls] = (await load(adding('hc', [' q ', ' a b ']))).plusGroups('en');
	assert.equal(new Map(rolls.entries).get(' q '), ' a b ');
});

test('a section the page or the files do not know stops the build', async () => {
	const extra = await load({
		change: (file, sections) =>
			file === 'rolls.toml' ? [...sections, { id: 'new_one', entries: [] }] : sections
	});
	assert.throws(
		() => extra.plusGroups('en'),
		new Error('extended layout: sections the page and the files disagree on: new_one')
	);
	const gone = await load({
		change: (file, sections) => sections.filter(({ id }) => id !== 'qu')
	});
	assert.throws(
		() => gone.plusGroups('en'),
		new Error('extended layout: sections the page and the files disagree on: qu')
	);
});

test('a replacement that changes or goes stops the build', async () => {
	const changed = await load(adding('sx', ['sx', 'zz']));
	assert.throws(
		() => changed.plusGroups('en'),
		new Error('extended layout: sx no longer writes a part of task')
	);
	const gone = await load({
		change: (file, sections) =>
			sections.map((section) => ({
				...section,
				entries: section.entries.filter(([typed]) => typed !== 'cx')
			}))
	});
	assert.throws(
		() => gone.plusGroups('en'),
		new Error('extended layout: cx no longer writes a part of back')
	);
});
