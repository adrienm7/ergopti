// packages/features/touch-keyboard/tests/common/unit/emoji_vectors.test.js

/**
 * ==============================================================================
 * MODULE: Shared Emoji Search Vectors
 * DESCRIPTION:
 * Replays emoji_search_vectors.json, which every copy of the emoji search
 * answers, through the search of this package and through the catalogue the
 * emoji picker of the computers loads: they are one script, run both ways.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const vm = require('node:vm');
const { searchEmoji } = require('../../../src/node/index.js');
const vectors = require('./emoji_search_vectors.json');

const PACKAGE = path.join(__dirname, '..', '..', '..');
const read = (...file) => fs.readFileSync(path.join(PACKAGE, ...file), 'utf8');
const shared = JSON.parse(read('catalog', 'common', 'emoji.json'));
const Catalogue = vm.runInThisContext(
	`(function () {${read('src', 'common', 'emoji_catalogue.js')}\nreturn EMOJI_CATALOGUE; })`
)();
/** A catalogue of the shared data, as a page builds it. */
const build = () =>
	Catalogue.create({
		list: read('catalog', 'common', 'emoji', 'list.txt'),
		words: read('catalog', 'common', 'emoji', 'words.txt'),
		usual: shared.usual
	});
const catalogue = build();
const unused = () => 0;
const texts = (found, most) => found.slice(0, most).map(({ text }) => text);

test('the words of a text are cut as on the phones', () => {
	assert.ok(vectors.split.length > 0);
	for (const { text, words } of vectors.split) assert.deepEqual(Catalogue.split(text), words, text);
});

test('both ways in answer each shared search', () => {
	assert.equal(vectors.usual, shared.usual);
	assert.ok(vectors.search.length >= 20);
	for (const { text, most, found } of vectors.search) {
		assert.deepEqual(texts(catalogue.find(text, unused), most), found, text);
		assert.deepEqual(
			searchEmoji(text, most).map(({ emoji }) => emoji),
			found,
			text
		);
	}
});

test('what is used the most comes first among whole words', () => {
	const day = 24 * 60 * 60 * 1000;
	const counts = new Map();
	const score = (emoji, at) => {
		const count = counts.get(emoji);
		return count ? count.score * 2 ** ((count.at - at) / day / vectors.halfLifeDays) : 0;
	};
	let searches = 0;
	for (const step of vectors.uses.steps)
		if (step.use) counts.set(step.use, { score: score(step.use, step.at) + 1, at: step.at });
		else if (step.search) {
			searches++;
			const found = catalogue.find(step.search, (emoji) => score(emoji, step.at));
			assert.deepEqual(texts(found, step.most), step.found, step.search);
		}
	assert.ok(searches > 0, 'the vectors search after some uses');
});

test('an emoji the font cannot draw is left out', () => {
	const first = vectors.search[0].found[0];
	const found = catalogue.find(vectors.search[0].text, unused, ({ text }) => text !== first);
	assert.deepEqual(texts(found, 1), [vectors.search[0].found[1]]);
});

test('the skin tones and the names with a tone are those of the phones', () => {
	for (const { emoji, tones } of vectors.tones) {
		const one = catalogue.get(emoji);
		assert.deepEqual(one.tones.length ? [one.text, ...one.tones] : [], tones);
	}
	for (const { emoji, written, name } of vectors.names) {
		assert.equal(catalogue.get(written).text, emoji);
		assert.equal(Catalogue.nameOf(catalogue.get(emoji), written, shared.tones), name);
	}
});

test('one tone chosen for all applies to every emoji that has tones', () => {
	const people = catalogue.all.filter(({ tones }) => tones.length);
	assert.ok(people.length > 100);
	for (const emoji of people) {
		const written = [1, 2, 3, 4, 5].map((tone) => Catalogue.toned(emoji, tone));
		assert.equal(new Set([emoji.text, ...written]).size, 6, emoji.text);
		assert.equal(Catalogue.toned(emoji, 0), emoji.text);
	}
	assert.equal(Catalogue.toned(catalogue.get('🐶'), 3), '🐶');
});

test('each language of the application names every emoji and finds it by that name', () => {
	const folder = path.join(PACKAGE, 'catalog', 'common', 'emoji', 'names');
	const locales = fs.readdirSync(folder).map((file) => path.basename(file, '.txt'));
	const cat = { ru: 'кошка', ja: '猫', da: 'kat', fr: 'chat', en: 'cat' };
	for (const locale of locales) {
		const named = build();
		named.addNames(fs.readFileSync(path.join(folder, `${locale}.txt`), 'utf8'));
		assert.ok(
			named.all.every(({ title }) => title && !title.includes('|')),
			`${locale}: a name is missing`
		);
		for (const at of [0, 700, 1500, named.all.length - 1]) {
			const { text, title } = named.all[at];
			const found = texts(named.find(title, unused));
			assert.ok(found.includes(text), `${locale}: « ${title} » finds ${text}`);
		}
		if (cat[locale]) assert.ok(texts(named.find(cat[locale], unused)).includes('🐈'), locale);
	}
	assert.ok(Object.keys(cat).every((locale) => locales.includes(locale)));
});

test('a name file holds nothing the search words already have', () => {
	const folder = path.join(PACKAGE, 'catalog', 'common', 'emoji', 'names');
	const lines = (text) => text.replace(/\n$/, '').split('\n');
	const search = lines(read('catalog', 'common', 'emoji', 'words.txt')).map((line) =>
		line.split('|')
	);
	const places = [];
	for (const file of fs.readdirSync(folder)) {
		const text = fs.readFileSync(path.join(folder, file), 'utf8');
		const place = /^# (\d+)\n/.exec(text)?.[1];
		if (place) places.push(Number(place));
		lines(text.replace(/^# .*\n/, '')).forEach((line, at) => {
			const [names, keywords] = search[at];
			if (place) {
				const plain = names.split(';');
				assert.ok(plain.length === 7 ? line !== plain[place] : line !== '', `${file}: « ${line} »`);
				return;
			}
			const known = new Set([...names.split(/[; ]/), ...keywords.split(' ')]);
			const own = line.slice(line.indexOf('|') + 1).split(' ');
			assert.deepEqual(
				own.filter((word) => word && known.has(word)),
				[],
				file
			);
		});
	}
	assert.deepEqual(
		places.sort((a, b) => a - b),
		[0, 1, 2, 3, 4, 5, 6]
	);
});

test('a file that lost a line is refused', () => {
	assert.throws(() => build().addNames('one\ntwo\n'), /2 lines of names/);
});
