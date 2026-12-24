// tools/test/test-mutation-site-lib-i18n.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Translator And Languages
 * DESCRIPTION:
 * The translator core with its own small catalogues, the catalogues the site
 * ships, the addresses of each language and what a page writes with.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

import { LIB, ROOT, load, run, test } from './support/site-lib-loader.mjs';

// A zone behind UTC, so that a date written in local time would show the day before.
process.env.TZ = 'America/New_York';

const core = await load('i18n/core.js');
const NBSP = '\u00a0';

test('product names come from the current names of the manifest', () => {
	const products = {
		text_placeholders: { _comment: 'skip me', app: 'app.display', layout_2: 'layout.display' },
		products: {
			app: { current: { display: 'App' } },
			layout: { current: { display: 'Lay' } }
		}
	};
	assert.deepEqual(core.productNames(products), { app: 'App', layout_2: 'Lay' });
	for (const ref of ['app.none', 'none.display', 'app.empty', 'app.number']) {
		const bad = {
			text_placeholders: { x: ref },
			products: { app: { current: { empty: '', number: 1 } } }
		};
		assert.throws(() => core.productNames(bad), {
			message: `i18n: text placeholder x names no current ${ref}`
		});
	}
	const noCurrent = { text_placeholders: { x: 'a.b' }, products: { a: {} } };
	assert.throws(() => core.productNames(noCurrent), /names no current a\.b/);
});

test('product placeholders are filled, an unknown one refused', () => {
	const names = { a: 'A', ab_2: 'B' };
	assert.equal(core.fillProducts('{@a} {@ab_2} {@a} {a} {@A}', names), 'A B A {a} {@A}');
	assert.throws(() => core.fillProducts('x {@nope}', names), {
		message: 'i18n: unknown product placeholder {@nope}'
	});
	assert.throws(() => core.fillProducts('{@constructor}', names), /unknown product placeholder/);
});

test('French keeps its signs, numbers and units with a space that does not break', () => {
	const broken = [
		['a : b ; c ! d ?', ['a', ': b', '; c', '! d', '?']],
		['« a »', ['«', 'a', '»']],
		['x %', ['x', '%']],
		['5 € 6 $ 7 £', ['5', '€ 6', '$ 7', '£']],
		['1 000 000', ['1', '000', '000']],
		['5 ms', ['5', 'ms']],
		['5 mm.', ['5', 'mm.']],
		['3 h', ['3', 'h']],
		['8 pixels', ['8', 'pixels']],
		['{n} ms', ['{n}', 'ms']]
	];
	for (const [text, parts] of broken)
		assert.equal(core.withFrenchSpaces(text), parts.join(NBSP), text);
	for (const text of [
		'a b',
		'a €',
		'a 000',
		'1 00',
		'1 0000',
		'a ms',
		'5 msx',
		'5 heures',
		'5 hé',
		'5 a',
		'a» b'
	])
		assert.equal(core.withFrenchSpaces(text), text, text);
});

test('a whole French catalogue keeps its shape', () => {
	assert.deepEqual(core.withFrenchSpaces({ a: ['x ?', { b: 'y !' }] }), {
		a: [`x${NBSP}?`, { b: `y${NBSP}!` }]
	});
});

test('leaf keys, a plural counting as one, notes left out', () => {
	const catalogue = {
		_note: 'x',
		a: { b: 't', _c: 'x', d: { e: 1 } },
		list: ['x'],
		plural: { one: '1', other: 'n' },
		nothing: null
	};
	assert.deepEqual(core.catalogueKeys(catalogue), ['a.b', 'a.d.e', 'list', 'plural', 'nothing']);
	assert.deepEqual(core.catalogueKeys({ a: 'x' }, 'p'), ['p.a']);
});

const catalogue = {
	site: { numbers: ['zero', 'one', 'two', 'three'] },
	plain: { text: 'Hi {name}, {value} with {@app}.' },
	word: 'abc',
	nothing: null,
	number: 3,
	items: { one: 'one item', other: '{count} items' },
	bare: { other: 'many' },
	said: '{Words} then {words} of {count}',
	words: '{words}',
	slots: '{a_1} {B} {1a} {}',
	list: ['{@app}', 'b'],
	mixed: ['a', 1]
};
const names = { app: 'App' };
const en = core.createTranslator('en-GB', catalogue, names);
const missing = (key, locale = 'en-GB') => ({ message: `i18n: ${locale} has no text at ${key}` });

test('a key is looked up part by part, anything but a text is missing', () => {
	assert.equal(en.locale, 'en-GB');
	assert.equal(en.t('word'), 'abc');
	for (const key of [
		'nope',
		'plain',
		'plain.nope',
		'word.0',
		'nothing',
		'nothing.x',
		'number',
		'toString',
		'list'
	])
		assert.throws(() => en.t(key), missing(key), key);
});

test('slots take texts as they are and numbers in the locale', () => {
	assert.equal(en.t('plain.text', { name: 'Bo', value: 1234.5 }), 'Hi Bo, 1,234.5 with App.');
	assert.equal(en.t('plain.text', { name: true, value: '1234' }), 'Hi true, 1234 with App.');
	assert.equal(en.t('slots', { a_1: 'x', B: 'y' }), 'x y {1a} {}');
	assert.throws(() => en.t('plain.text', { name: 'Bo' }), {
		message: 'i18n: plain.text needs a value for {value}'
	});
});

test('a count chooses the plural form, which falls back to other', () => {
	assert.equal(en.t('items', { count: 1 }), 'one item');
	assert.equal(en.t('items', { count: 2 }), '2 items');
	assert.equal(en.t('bare', { count: 1 }), 'many');
	for (const vars of [undefined, {}, { count: '1' }])
		assert.throws(() => en.t('items', vars), { message: 'i18n: items needs a numeric count' });
});

test('a count is written in words, capitalised in the locale', () => {
	assert.equal(en.t('said', { count: 3 }), 'Three then three of 3');
	assert.equal(en.t('words', { words: 'given' }), 'given');
	assert.throws(() => en.t('words'), { message: 'i18n: words needs a value for {words}' });
	assert.throws(() => en.t('words', { count: 9 }), {
		message: 'i18n: en-GB has no word for 9'
	});
	const bare = core.createTranslator('en-GB', { words: '{words}' }, {});
	assert.throws(() => bare.t('words', { count: 1 }), {
		message: 'i18n: en-GB has no word for 1'
	});
	const turkish = core.createTranslator(
		'tr',
		{ site: { numbers: ['sıfır', 'iki'] }, w: '{Words}' },
		{}
	);
	assert.equal(turkish.t('w', { count: 1 }), 'İki');
});

test('a list is all texts, with its product names', () => {
	assert.deepEqual(en.list('list'), ['App', 'b']);
	for (const key of ['mixed', 'word', 'nope'])
		assert.throws(() => en.list(key), {
			message: `i18n: en-GB has no list of texts at ${key}`
		});
});

test('numbers follow the locale and the options of each call', () => {
	const fr = core.createTranslator('de-DE', {}, {});
	assert.equal(fr.number(1234.5), '1.234,5');
	assert.equal(fr.number(0.5, { style: 'percent' }), `50${NBSP}%`);
	assert.equal(fr.number(1234.5), '1.234,5');
	assert.equal(fr.number(2, { minimumFractionDigits: 2 }), '2,00');
});

const site = await load('i18n/index.js');
const read = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const shipped = {
	en: read(path.join(LIB, 'i18n/locales/en.json')),
	fr: read(path.join(LIB, 'i18n/locales/fr.json'))
};
const productNames = core.productNames(read(path.join(ROOT, 'manifest/products.json')));

/** The first leaf of a catalogue whose text passes. */
function keyWhere(cataloguE, passes) {
	const key = core.catalogueKeys(cataloguE).find((candidate) => {
		const value = candidate.split('.').reduce((node, part) => node[part], cataloguE);
		return typeof value === 'string' && !/\{[^@]/.test(value) && passes(value);
	});
	assert.ok(key, 'the catalogue has such a text');
	return [key, key.split('.').reduce((node, part) => node[part], cataloguE)];
}

test("the site's translators use their catalogue, their rules and the product names", () => {
	const [key, text] = keyWhere(shipped.en, (value) => value.includes('{@'));
	assert.equal(site.translator().t(key), core.fillProducts(text, productNames));
	assert.equal(site.translator().locale, 'en-GB');
	assert.equal(site.translator('en').locale, 'en-GB');
	const fr = site.translator('fr');
	assert.equal(fr.locale, 'fr-FR');
	const [sign, french] = keyWhere(shipped.fr, (value) => / [:?!]/.test(value));
	assert.equal(fr.t(sign), core.fillProducts(core.withFrenchSpaces(french), productNames));
});

test('a locale without a catalogue is refused', () => {
	for (const locale of ['de', 'toString'])
		assert.throws(() => site.translator(locale), {
			message: `i18n: no catalogue for locale ${locale}`
		});
});

const languages = await load('i18n/languages.js');

test('English has no prefix, French is the translation', () => {
	assert.equal(languages.DEFAULT_LANGUAGE, 'en');
	assert.deepEqual(languages.TRANSLATIONS, ['fr']);
	assert.deepEqual(languages.LANGUAGES, ['en', 'fr']);
	assert.ok(Object.isFrozen(languages.TRANSLATIONS));
	assert.ok(Object.isFrozen(languages.LANGUAGES));
});

test('the tools and the unknown-address page are not translated', () => {
	for (const route of ['/404', '/404?x', '/lab', '/lab/essayer?a=1', '/lab#a', '/lab?x'])
		assert.equal(languages.isTranslated(route), false, route);
	for (const route of ['/', '/ergopti', '/laboratory', '/a?b=/lab', '/4040'])
		assert.equal(languages.isTranslated(route), true, route);
});

test('the address of a page in a language', () => {
	const at = languages.inLanguage;
	const fr = (path_) => ({ path: path_, language: 'fr' });
	assert.deepEqual(at('fr', '/'), fr('/fr'));
	assert.deepEqual(at('fr', '/#a'), fr('/fr#a'));
	assert.deepEqual(at('fr', '/?q=1'), fr('/fr?q=1'));
	assert.deepEqual(at('fr', '/ergopti'), fr('/fr/ergopti'));
	assert.deepEqual(at('fr', '/ergopti#a'), fr('/fr/ergopti#a'));
	assert.deepEqual(at('fr', '/a/'), fr('/fr/a'));
	assert.deepEqual(at('fr', '/lab/x'), fr('/lab/x'));
	assert.deepEqual(at('en', '/lab'), { path: '/lab', language: 'en' });
	assert.deepEqual(at('en', '/ergopti'), { path: '/ergopti', language: 'en' });
	assert.deepEqual(at('fr', '/404'), { path: '/404', language: 'en' });
});

const pages = await load('i18n/page.js');

/** Opens a page at a route of the site. */
function open(id, params = {}) {
	globalThis.__app = {
		resolve: (route) => `/base${route}`,
		page: { params, route: { id } }
	};
}

test('the other languages of a page, or their home when it has no translation', () => {
	open('/(site)/[[lang=language]]/ergopti');
	assert.deepEqual(pages.otherLanguages(), [{ language: 'fr', href: '/base/fr/ergopti' }]);
	open('/(site)/[[lang=language]]/learn/[slug]', { lang: 'fr', slug: 'a' });
	assert.deepEqual(pages.otherLanguages(), [{ language: 'en', href: '/base/learn/a' }]);
	open('/(site)/404', {});
	assert.deepEqual(pages.otherLanguages(), [{ language: 'fr', href: '/base/fr' }]);
});

test('an English page links without naming a language and writes English dates', () => {
	open('/(site)/[[lang=language]]/ergopti');
	const words = pages.pageTranslator();
	assert.equal(words.language, 'en');
	assert.equal(words.locale, 'en-GB');
	assert.equal(words.t('site.numbers.0'), site.translator('en').t('site.numbers.0'));
	assert.deepEqual(words.link('/ergopti'), { href: '/base/ergopti' });
	assert.equal(words.date('2026-03-05'), '5 March 2026');
});

test('a French page links in French, and says when a page is English only', () => {
	open('/(site)/[[lang=language]]/ergopti', { lang: 'fr' });
	const words = pages.pageTranslator();
	assert.equal(words.language, 'fr');
	assert.deepEqual(words.link('/ergopti'), { href: '/base/fr/ergopti' });
	assert.deepEqual(words.link('/404'), { href: '/base/404', hreflang: 'en' });
	assert.deepEqual(words.link('/lab'), { href: '/base/lab' });
	assert.equal(words.date('2026-03-05'), '5 mars 2026');
});

await run('test-mutation-site-lib-i18n');
