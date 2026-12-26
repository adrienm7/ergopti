// tools/test/svelte-site/components/component-page-developers.test.mjs

/**
 * ==============================================================================
 * MODULE: Developer Page Tests
 * DESCRIPTION:
 * The packages, one package's reference and history, the releases and the
 * accessibility statement.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	given,
	only,
	renderPage,
	texts
} from '../support/component-page.mjs';

const STUBS = ['LiveBoard', 'PageTitle', 'Section'];

/** A page with the head every one of them carries. */
async function open(path, data, language = 'en') {
	const page = await renderPage(path, {
		language,
		data: { head: '<meta data-page content="x">', ...data },
		stubbed: STUBS
	});
	assert.equal(elements(page.head, 'meta')[0].attributes['data-page'], '');
	return page;
}

const entry = (name, items) => ({
	name,
	package_name: `@e/${name}`,
	description: `About ${name}`,
	items
});

const INDEX = {
	count: 3,
	groups: ['layout', 'analysis', 'features'].map((id, i) => ({
		id,
		packages: [entry(`p${i}`, i)]
	}))
};

/** Each group of packages, with a sample of code and the repository. */
async function index() {
	const { out, t, navigation } = await open('developers', INDEX, 'fr');
	assert.deepEqual(given(out, 'PageTitle'), [
		{
			kicker: t('nav.developers'),
			title: t('developers.heading'),
			lead: t('developers.lead', { count: 3 })
		}
	]);
	const group = (id, tone) => ({
		tone,
		kicker: t(`developers.groups.${id}.kicker`),
		title: t(`developers.groups.${id}.title`)
	});
	assert.deepEqual(given(out, 'Section'), [
		{
			tone: 'alt',
			kicker: t('developers.start.kicker'),
			title: t('developers.start.title'),
			lead: t('developers.start.lead')
		},
		group('layout', ''),
		group('analysis', 'alt'),
		group('features', '')
	]);
	assert.equal(only(out, 'figcaption').text, t('developers.code_title'));
	assert.ok(only(out, 'code').text.length > 0);
	const links = elements(out, 'a').map((a) => [a.attributes.href, a.text]);
	assert.deepEqual(links, [
		[navigation.REPOSITORY, t('community.github.source')],
		...['p0', 'p1', 'p2'].map((name) => [`/fr/developers/${name}`, `@e/${name}`])
	]);
	const counts = elements(out, 'p').filter((p) => classes(p).includes('count'));
	assert.deepEqual(
		counts.map((count) => count.text),
		[t('developers.no_api'), t('developers.api', { count: 1 }), t('developers.api', { count: 2 })]
	);
	assert.ok(texts(out, 'p').includes('About p1'));
}

/** Every part of an item of the reference. */
const FULL = {
	name: 'run',
	signature: 'run(a, b)',
	description: 'Runs.',
	params: [
		{ name: 'a', type: 'string', optional: false, description: 'First' },
		{ name: 'b', type: null, optional: true, description: null }
	],
	returns: { type: 'number', description: 'Count' },
	throws: ['When broken'],
	source: 'https://src.test/run'
};

const PACKAGE = {
	name: '@e/tool',
	description: 'A tool.',
	source: 'https://src.test',
	board: { svg: '<svg/>', words: null },
	sections: [{ heading: 'Usage', html: '<p data-usage>U</p>' }],
	items: [FULL, { name: 'Bare', source: 'https://src.test/bare', params: [], throws: [] }],
	changes: [{ version: '2.0', lines: ['<b data-change>Fix</b>'] }]
};

/** One package: how to get it, its live board, its pages, reference and history. */
async function packagePage(language) {
	const page = await open('developers/[package]', PACKAGE, language);
	const { out, t } = page;
	const article = only(out, 'article');
	assert.equal(article.attributes['data-pagefind-filter'], 'section:docs');
	const [back, source] = elements(out, 'a');
	const prefix = language === 'en' ? '' : `/${language}`;
	assert.deepEqual(
		[back.attributes.href, back.text],
		[`${prefix}/developers`, t('nav.developers')]
	);
	assert.deepEqual(
		[source.attributes.href, source.text],
		['https://src.test', t('developers.package.source')]
	);
	assert.equal(only(out, 'h1').text, '@e/tool');
	assert.equal(byAttribute(out, 'p', 'class', 'lead').text, 'A tool.');
	assert.ok(texts(out, 'p').some((p) => p.startsWith(t('developers.package.install'))));
	assert.deepEqual(given(out, 'LiveBoard'), [PACKAGE.board]);
	assert.deepEqual(texts(out, 'h2'), [
		'Usage',
		t('developers.package.reference'),
		t('developers.package.changelog')
	]);
	byAttribute(out, 'p', 'data-usage', '');
	const notes = [t('developers.package.from_code'), t('developers.package.from_commits')];
	for (const note of notes) assert.equal(texts(out, 'p').includes(note), language !== 'en', note);
	reference(out, t);
	history(out);
}

/** The signature, parameters, result and failures of each item. */
function reference(out, t) {
	const [full, bare] = elements(out, 'details');
	assert.equal(full.attributes.name, 'run');
	assert.equal(only(full.inner, 'summary').text, 'run(a, b)');
	assert.equal(only(bare.inner, 'summary').text, 'Bare');
	assert.equal(elements(bare.inner, 'h3').length, 0);
	assert.equal(elements(bare.inner, 'p').length, 1);
	assert.deepEqual(texts(full.inner, 'h3'), [
		t('developers.package.params'),
		t('developers.package.returns'),
		t('developers.package.throws')
	]);
	assert.deepEqual(texts(full.inner, 'dt'), [
		'a string',
		`b (${t('developers.package.optional')})`
	]);
	assert.deepEqual(texts(full.inner, 'dd'), ['First', '']);
	const [description, returns] = elements(full.inner, 'p');
	assert.deepEqual([description.text, description.attributes.lang], ['Runs.', 'en']);
	assert.deepEqual([returns.text, returns.attributes.lang], ['number Count', 'en']);
	const failures = only(full.inner, 'ul');
	assert.equal(failures.attributes.lang, 'en');
	assert.deepEqual(texts(failures.inner, 'li'), ['When broken']);
	const link = elements(full.inner, 'a')[0];
	assert.deepEqual(
		[link.attributes.href, link.text],
		['https://src.test/run', t('developers.package.source')]
	);
	for (const dd of elements(full.inner, 'dd')) assert.equal(dd.attributes.lang, 'en');
}

/** Each version with its changes, in the commits' language. */
function history(out) {
	assert.ok(texts(out, 'h3').includes('2.0'));
	const changes = byAttribute(out, 'ul', 'class', 'changes');
	assert.equal(changes.attributes.lang, 'en');
	assert.equal(only(changes.inner, 'b').text, 'Fix');
}

/** A package with neither board, reference nor history shows none of their parts. */
async function barePackage() {
	const data = { ...PACKAGE, board: null, items: [], changes: [], sections: [] };
	const { out } = await open('developers/[package]', data);
	assert.equal(elements(out, 'h2').length, 0);
	assert.equal(given(out, 'LiveBoard').length, 0);
	const empty = { name: 'x', source: 's', returns: { type: null, description: null } };
	const one = await open('developers/[package]', { ...data, items: [empty] });
	const returns = elements(only(one.out, 'details').inner, 'p')[0];
	assert.equal(returns.text, '');
}

const RELEASES = {
	releases: [
		{
			version: '2.0.0',
			anchor: 'v2',
			day: '2026-03-04',
			href: 'https://r.test/2',
			prereleases: 3
		},
		{ version: '1.0.0', anchor: 'v1', day: '2026-01-02', href: 'https://r.test/1', prereleases: 0 }
	]
};

/** Every release with its day, its notes and how many prereleases led to it. */
async function changelog() {
	const { out, t, date } = await open('changelog', RELEASES, 'fr');
	assert.deepEqual(given(out, 'PageTitle'), [
		{ title: t('changelog.heading'), lead: t('changelog.lead') }
	]);
	const releases = elements(out, 'li');
	assert.deepEqual(
		releases.map((release) => release.attributes.id),
		['v2', 'v1']
	);
	const [second, first] = releases;
	assert.deepEqual(
		elements(second.inner, 'a').map((a) => [a.attributes.href, a.text]),
		[
			['#v2', t('changelog.release', { version: '2.0.0' })],
			['https://r.test/2', t('changelog.notes', { version: '2.0.0' })]
		]
	);
	assert.equal(only(second.inner, 'time').attributes.datetime, '2026-03-04');
	assert.equal(only(second.inner, 'time').text, date('2026-03-04'));
	assert.ok(only(second.inner, 'p').text.endsWith(t('changelog.prereleases', { count: 3 })));
	assert.equal(only(first.inner, 'p').text, t('changelog.notes', { version: '1.0.0' }));
}

/** The statement, section by section, and where to report a barrier. */
async function accessibility() {
	const { out, t, list, navigation } = await open('accessibility', {}, 'fr');
	assert.deepEqual(given(out, 'PageTitle'), [
		{ title: t('accessibility.heading'), lead: t('accessibility.lead') }
	]);
	const ids = ['status', 'site', 'checks', 'gaps'];
	const sections = elements(out, 'section');
	assert.equal(sections.length, ids.length + 1);
	ids.forEach((id, i) => {
		assert.equal(only(sections[i].inner, 'h2').text, t(`accessibility.${id}.title`));
		assert.equal(elements(sections[i].inner, 'p').length, list(`accessibility.${id}.text`).length);
		assert.deepEqual(
			texts(sections[i].inner, 'p'),
			list(`accessibility.${id}.text`).map((line) => line.replace(/[ \t\r\n]+/g, ' ').trim())
		);
	});
	const last = sections.at(-1);
	assert.equal(only(last.inner, 'h2').text, t('accessibility.report'));
	assert.equal(only(last.inner, 'p').text, t('accessibility.report_text'));
	const report = only(last.inner, 'a');
	assert.deepEqual(
		[report.attributes.href, report.text],
		[`${navigation.REPOSITORY}/issues/new/choose`, t('accessibility.report_link')]
	);
}

await run('developer pages', async () => {
	await index();
	await packagePage('en');
	await packagePage('fr');
	await barePackage();
	await changelog();
	await accessibility();
});
