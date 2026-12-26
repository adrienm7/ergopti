// tools/test/svelte-site/lib/site-lib-i18n.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Translator Behaviour
 * DESCRIPTION:
 * What a page reads from a catalogue: its texts, plurals, numbers, product
 * names and French spaces, and the refusals that stop a build.
 * ==============================================================================
 */

import repoPaths from '../../../lib/repo-paths.cjs';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const NB = '\u00a0';

/** Product names and the spaces of French. */
async function checkText(core) {
	const manifest = {
		text_placeholders: { _comment: 'a note.about', app: 'soft.display' },
		products: { soft: { current: { display: 'Tool', empty: '', count: 3 } } }
	};
	assert.deepEqual(core.productNames(manifest), { app: 'Tool' });
	for (const ref of ['soft.missing', 'none.display', 'soft.empty', 'soft.count'])
		assert.throws(
			() => core.productNames({ ...manifest, text_placeholders: { app: ref } }),
			new Error(`i18n: text placeholder app names no current ${ref}`)
		);

	assert.throws(
		() => core.productNames({ text_placeholders: { app: 'bare.display' }, products: { bare: {} } }),
		new Error('i18n: text placeholder app names no current bare.display')
	);

	const names = { app: 'Tool', b_2: 'Other' };
	assert.equal(core.fillProducts('{@app} and {@b_2} {@app}', names), 'Tool and Other Tool');
	assert.throws(
		() => core.fillProducts('{@nope}', names),
		new Error('i18n: unknown product placeholder {@nope}')
	);

	// Each French double sign, sign and unit of a number is tied to what precedes it.
	const spaced = [
		['Quoi : ici ; là ! où ?', `Quoi${NB}: ici${NB}; là${NB}! où${NB}?`],
		['« mot »', `«${NB}mot${NB}»`],
		['5 % de', `5${NB}% de`],
		['1 000 000', `1${NB}000${NB}000`],
		['3 $ 4 € 5 £', `3${NB}$ 4${NB}€ 5${NB}£`],
		['5 ms, 5 mm, 5 h, 5 pixels, {n} ms', `5${NB}ms, 5${NB}mm, 5${NB}h, 5${NB}pixels, {n}${NB}ms`],
		['5 heures, a ms, 1 0000, 12 3', '5 heures, a ms, 1 0000, 12 3']
	];
	for (const [text, expected] of spaced) assert.equal(core.withFrenchSpaces(text), expected);
	assert.deepEqual(core.withFrenchSpaces({ a: ['x :', { b: 'y ?' }] }), {
		a: [`x${NB}:`, { b: `y${NB}?` }]
	});
}

/** The lookup, the slots, the counts and the lists of a catalogue. */
function checkCatalogue(core) {
	const names = { app: 'Tool', b_2: 'Other' };
	const catalogue = {
		_note: 'ignored',
		site: { numbers: ['zero', 'one', 'élan', 4] },
		nav: { home: 'Home of {@app}', hello: 'Hi {name}, {total} left', deep: { x: 'y' } },
		n: { files: { one: '{count} file', other: '{count} files' }, only: { other: 'many' } },
		words: '{words} and {Words}',
		list: ['{@app}', 'b'],
		mixed: ['a', 2],
		text: 'plain'
	};
	assert.deepEqual(core.catalogueKeys(catalogue), [
		'site.numbers',
		'nav.home',
		'nav.hello',
		'nav.deep.x',
		'n.files',
		'n.only',
		'words',
		'list',
		'mixed',
		'text'
	]);
	assert.deepEqual(core.catalogueKeys({ a: null, b: 1, c: { d: 'e' } }, 'p'), [
		'p.a',
		'p.b',
		'p.c.d'
	]);

	const { locale, t, list, number } = core.createTranslator('en-GB', catalogue, names);
	assert.equal(locale, 'en-GB');
	assert.equal(t('nav.home'), 'Home of Tool');
	assert.equal(t('nav.hello', { name: 'Ada', total: 1234 }), 'Hi Ada, 1,234 left');
	assert.equal(t('n.files', { count: 1 }), '1 file');
	assert.equal(t('n.files', { count: 2000 }), '2,000 files');
	assert.equal(t('n.only', { count: 1 }), 'many');
	assert.equal(t('words', { count: 2 }), 'élan and Élan');
	assert.equal(t('words', { words: 'a', Words: 'b' }), 'a and b');
	assert.throws(() => t('words', { count: 3 }), new Error('i18n: en-GB has no word for 3'));
	assert.throws(() => t('words', { count: 9 }), new Error('i18n: en-GB has no word for 9'));
	assert.throws(() => t('words'), new Error('i18n: words needs a value for {words}'));
	assert.throws(() => t('nav.hello'), new Error('i18n: nav.hello needs a value for {name}'));
	assert.throws(() => t('n.files'), new Error('i18n: n.files needs a numeric count'));
	assert.throws(
		() => t('n.files', { count: '2' }),
		new Error('i18n: n.files needs a numeric count')
	);
	for (const key of ['nav.none', 'nav.deep', 'none.at.all', 'text.length', 'list', 'nav.toString'])
		assert.throws(() => t(key), new Error(`i18n: en-GB has no text at ${key}`));
	const holed = core.createTranslator('en-GB', { a: null, b: 'x' }, names);
	assert.throws(() => holed.t('a.b'), new Error('i18n: en-GB has no text at a.b'));
	assert.throws(() => holed.t('a'), new Error('i18n: en-GB has no text at a'));
	assert.throws(
		() => holed.t('b.0'),
		new Error('i18n: en-GB has no text at b.0'),
		'a text has no sub-keys'
	);

	const wordless = core.createTranslator('en-GB', { words: '{words}' }, names);
	assert.throws(
		() => wordless.t('words', { count: 2 }),
		new Error('i18n: en-GB has no word for 2')
	);

	assert.deepEqual(list('list'), ['Tool', 'b']);
	for (const key of ['mixed', 'text', 'none'])
		assert.throws(() => list(key), new Error(`i18n: en-GB has no list of texts at ${key}`));

	assert.equal(number(1234.5), '1,234.5');
	assert.equal(number(0.5, { style: 'percent' }), '50%');
	assert.equal(number(1234.5), '1,234.5', 'the formatter of other options is not reused');
}

/** The site's own two catalogues. */
async function checkSite(core) {
	const site = openSite();
	// The site's own translator: both catalogues, their number rules and French spaces.
	const { translator } = await site.import('lib/i18n/index.js');
	const fr = translator('fr');
	assert.equal(fr.locale, 'fr-FR');
	assert.equal(translator().locale, 'en-GB');
	assert.equal(translator('en').number(1234.5), '1,234.5');
	assert.equal(fr.number(1234.5), '1\u202f234,5');
	const source = (
		await import(pathToFileURL(repoPaths.abs('site.lib', 'i18n', 'locales', 'fr.json')).href, {
			with: { type: 'json' }
		})
	).default;
	const signed = core.catalogueKeys(source).find((key) => {
		const value = key.split('.').reduce((node, part) => node[part], source);
		return typeof value === 'string' && / [:?]/.test(value) && !value.includes('{');
	});
	assert.ok(signed, 'the French catalogue has a text with a double sign');
	assert.doesNotMatch(fr.t(signed), / [:?]/);
	assert.match(fr.t(signed), new RegExp(`${NB}[:?]`));
	assert.throws(() => translator('de'), new Error('i18n: no catalogue for locale de'));
	assert.throws(() => translator('toString'), new Error('i18n: no catalogue for locale toString'));
}

/** The languages and the addresses of a page in each. */
async function checkLanguages() {
	const site = openSite();
	const languages = await site.import('lib/i18n/languages.js');
	assert.equal(languages.DEFAULT_LANGUAGE, 'en');
	assert.deepEqual([...languages.TRANSLATIONS], ['fr']);
	assert.deepEqual([...languages.LANGUAGES], ['en', 'fr']);

	for (const route of ['/', '/lab', '/docsearch', '/4040', '/lab#/docs', '/lab?from=/docs'])
		assert.equal(languages.isTranslated(route), true, route);
	for (const route of ['/docs', '/docs/a', '/404', '/docs#top', '/docs?q=1'])
		assert.equal(languages.isTranslated(route), false, route);

	const at = (language, route) => languages.inLanguage(language, route);
	assert.deepEqual(at('fr', '/lab'), { path: '/fr/lab', language: 'fr' });
	assert.deepEqual(at('fr', '/'), { path: '/fr', language: 'fr' });
	assert.deepEqual(at('fr', '/#top'), { path: '/fr#top', language: 'fr' });
	assert.deepEqual(at('fr', '/?q=a/'), { path: '/fr?q=a/', language: 'fr' });
	assert.deepEqual(at('en', '/lab'), { path: '/lab', language: 'en' });
	assert.deepEqual(at('fr', '/docs'), { path: '/docs', language: 'en' });
}

/** What a component of a page writes with. */
async function checkPageLanguage() {
	const on = async (page, base) => {
		const site = openSite({ page, base });
		return site.import('lib/i18n/page.js');
	};
	const id = '/(site)/[[lang=language]]/learn/[slug]';

	const french = await on({ params: { lang: 'fr', slug: 'a' }, route: { id } });
	assert.deepEqual(french.pageLanguages(), [
		{ language: 'en', href: '/learn/a', current: false },
		{ language: 'fr', href: '/fr/learn/a', current: true }
	]);
	const words = french.pageTranslator();
	assert.equal(words.language, 'fr');
	assert.equal(words.locale, 'fr-FR');
	assert.deepEqual(words.link('/lab'), { href: '/fr/lab' });
	assert.deepEqual(words.link('/docs'), { href: '/docs', hreflang: 'en' });
	assert.equal(words.date('2026-03-01'), '1 mars 2026');

	const english = await on({ params: { slug: 'a' }, route: { id } });
	assert.deepEqual(english.pageLanguages(), [
		{ language: 'en', href: '/learn/a', current: true },
		{ language: 'fr', href: '/fr/learn/a', current: false }
	]);
	assert.equal(english.pageTranslator().language, 'en');
	assert.deepEqual(english.pageTranslator().link('/lab'), { href: '/lab' });

	// A page in English only offers the other language its home page.
	const docs = await on({ route: { id: '/(site)/docs' } });
	assert.deepEqual(docs.pageLanguages(), [
		{ language: 'en', href: '/docs', current: true },
		{ language: 'fr', href: '/fr', current: false }
	]);
}

// One run only: a later run of the harness would clear an earlier failure.
await run('site i18n', async () => {
	const core = await openSite().import('lib/i18n/core.js');
	await checkText(core);
	checkCatalogue(core);
	await checkSite(core);
	await checkLanguages();
	await checkPageLanguage();
});
