// tools/test/svelte-site/server/site-routes-documents.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Legal and README Rendering
 * DESCRIPTION:
 * The legal pages filled from their facts, and the README passages of the
 * developer pages, rendered by the real Markdown parser.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { resolve } from 'node:path';
import { test } from 'node:test';
import { loadSite, siteGlob } from '../support/site-routes-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

const NBSP = '\u00a0';
const REPO = 'https://github.com/adrienm7/ergopti';

/**
 * The sentences the module writes itself are compared whatever space precedes
 * their double signs: the French typography of those is not pinned here.
 */
const breakable = (text) => text.replaceAll(NBSP, ' ');

const page = (body, title = 'T', description = 'D') =>
	`---\ntitle: ${title}\ndescription: ${description}\n---\n${body}`;
const path = (language, name) => `${up(2)}content/legal/${language}/${name}.md`;

/** The legal module over virtual pages and editable facts. */
async function legal({ pages = {}, facts = {}, storage, connections, updated = {} } = {}) {
	const files = {
		[path('en', 'contact')]: '\n  Write at {repository}.  \n\n',
		[path('fr', 'contact')]: 'Écrire : {publisher}',
		[path('fr', 'connections-list')]: '\n{app} se connecte.\n\n',
		...pages
	};
	siteGlob(files);
	const sharedFacts = {
		publisher: 'Pub',
		host: { name: 'Host', address: '1 road' },
		private_report: 'private',
		email: null,
		...facts
	};
	const read = [];
	const mod = await loadSite('lib/server/legal.server.js', {
		'node:fs': {
			readFileSync: (file) => (
				read.push(file),
				connections ?? 'Menu words.\n\nTheApp has no account.\n\n'
			)
		},
		'$app/paths': { resolve: (href) => `/base${href}` },
		[`${up(2)}content/data/_history/site_history.json`]: { default: { last_updated: updated } },
		[`${up(2)}content/legal/facts.json`]: { default: sharedFacts },
		[`${up(2)}content/legal/storage.json`]: {
			default: storage ?? [
				{ key: 'k1', en: 'Theme', fr: 'Thème' },
				{ key: 'k2', en: 'Zoom', fr: 'Loupe' }
			]
		},
		'#manifest/products.json': {
			default: { products: { app: { current: { display: 'TheApp' } } } }
		},
		'#lib/i18n/index.js': {
			translator: (language) => ({
				t: (key, vars) => `${language} ${key} ${vars.count}:`
			})
		},
		'./driver-files.server.js': {
			repoPaths: {
				abs: (...parts) => resolve('/repo', ...parts),
				rel: (...parts) => parts.join('/')
			}
		}
	});
	return { ...mod, read, facts: sharedFacts };
}

/** The HTML of an English notice with this body. */
async function html(body, options = {}, language = 'en') {
	const mod = await legal({ ...options, pages: { [path(language, 'notice')]: page(body) } });
	return mod.legalPage(language, 'notice').html;
}

test('a page has its title, description, body and the day of its last change', async () => {
	const { legalPage, LEGAL_PAGES, read } = await legal({
		pages: {
			[path('en', 'notice')]: page('Body of {app}.', 'A title', 'A: description'),
			[path('en', 'privacy')]: page('x')
		},
		updated: { 'site/content/legal/en/notice.md': '2026-07-08' }
	});
	assert.deepEqual(LEGAL_PAGES, ['notice', 'privacy', 'connections', 'licences']);
	assert.ok(Object.isFrozen(LEGAL_PAGES));
	assert.deepEqual(legalPage('en', 'notice'), {
		title: 'A title',
		description: 'A: description',
		html: '<p>Body of TheApp.</p>\n',
		updated: '2026-07-08'
	});
	assert.equal(legalPage('en', 'privacy').updated, null);
	assert.equal(read[0], '/repo/docs/network-connections.md');
});

test('every placeholder is filled from the facts', async () => {
	assert.equal(
		await html('{publisher}|{host.name}|{host.address}|{private}|{discord}'),
		'<p>Pub|Host|1 road|private|<a href="https://discord.gg/ptxRzBqcQP" rel="external">https://discord.gg/ptxRzBqcQP</a></p>\n'
	);
	assert.equal(
		await html('[i](site:issues) and site:issues'),
		`<p><a href="${REPO}/issues/new/choose" rel="external">i</a> and site:issues</p>\n`
	);
	assert.equal(
		await html('{contact}'),
		`<p>Write at <a href="${REPO}" rel="external">${REPO}</a>.</p>\n`
	);
});

test('the contact passage is inserted without the blank space around it', async () => {
	assert.equal(
		await html('a{contact} b'),
		`<p>aWrite at <a href="${REPO}" rel="external">${REPO}</a>. b</p>\n`
	);
});

test('the kept choices are counted and listed', async () => {
	assert.equal(
		await html('{stored}'),
		'<p>en legal.stored 2:</p>\n<ul>\n<li>Theme</li>\n<li>Zoom</li>\n</ul>\n'
	);
	assert.match(await html('{stored}', {}, 'fr'), /<li>Thème<\/li>\n<li>Loupe<\/li>/);
	await assert.rejects(html('x', { storage: [{ key: 'bad', fr: 'f' }] }), {
		message: 'legal: bad is empty'
	});
});

test('an e-mail is shown only when the publisher gives one', async () => {
	assert.equal(await html('a{email}b'), '<p>ab</p>\n');
	assert.equal(
		await html('a{email}\nb', { facts: { email: 'me@x.test' } }),
		'<p>a</p>\n<ul>\n<li><strong>E-mail:</strong> <a href="mailto:me@x.test" rel="external">me@x.test</a></li>\n</ul>\n<p>b</p>\n'
	);
	assert.equal(
		breakable(await html('{email}', { facts: { email: 'me@x.test' } }, 'fr')),
		'<ul>\n<li><strong>Courriel :</strong> <a href="mailto:me@x.test" rel="external">me@x.test</a></li>\n</ul>\n'
	);
});

test('the full list of connections is linked from the page of each language', async () => {
	assert.equal(
		await html('{network}'),
		'<p><a href="/base/legal/connections">The full list</a> gives every address, when, and what is sent.</p>\n'
	);
	assert.equal(
		breakable(await html('{network}', {}, 'fr')),
		'<p><a href="/base/fr/legal/connections">La liste complète</a> donne chaque adresse, quand, et ce qui est envoyé.</p>\n'
	);
});

test('the connections are the repository list from its first words, translated in French', async () => {
	assert.equal(await html('{connections}'), '<p>TheApp has no account.</p>\n');
	assert.equal(await html('{connections}', {}, 'fr'), '<p>TheApp se connecte.</p>\n');
	await assert.rejects(html('{connections}', { connections: 'another document' }), {
		message: 'legal: network-connections.md no longer starts its list as expected'
	});
});

test('French double signs take a space that never breaks, English none', async () => {
	const body = 'a : b ; c ! d ? « e » f';
	assert.equal(await html(body), `<p>${body}</p>\n`);
	assert.equal(
		await html(body, {}, 'fr'),
		`<p>a${NBSP}: b${NBSP}; c${NBSP}! d${NBSP}? «${NBSP}e${NBSP}» f</p>\n`
	);
});

test('an address of the site is resolved, any other is external', async () => {
	assert.equal(
		await html('[*in*](/legal) [out](x/y) [web](https://a.test)'),
		'<p><a href="/base/legal"><em>in</em></a> <a href="x/y" rel="external">out</a> <a href="https://a.test" rel="external">web</a></p>\n'
	);
});

test('a hole in a page or in a fact stops the build', async () => {
	await assert.rejects(html('{nobody}'), { message: 'legal: {nobody} has no value' });
	await assert.rejects(html('[x](site:nowhere)'), { message: 'legal: site:nowhere has no value' });
	await assert.rejects(html('{host}'), { message: 'legal: {host} has no value' });
	for (const [facts, name] of [
		[{ publisher: '' }, 'publisher'],
		[{ publisher: '  ' }, 'publisher'],
		[{ publisher: 3 }, 'publisher'],
		[{ host: { name: '', address: 'a' } }, 'host.name'],
		[{ host: { name: 'n', address: null } }, 'host.address'],
		[{ private_report: ' ' }, 'private_report'],
		[{ email: '' }, 'email']
	])
		await assert.rejects(html('x', { facts }), { message: `legal: ${name} is empty` });
});

test('a page missing in one language or without its front matter stops the build', async () => {
	const { legalPage } = await legal({
		pages: {
			[path('en', 'notice')]: 'intro\n' + page('x'),
			[path('en', 'privacy')]: '---\ntitle: \ndescription: d\n---\n',
			[path('en', 'licences')]: page('')
		}
	});
	assert.throws(() => legalPage('fr', 'notice'), { message: 'legal: no notice in fr' });
	for (const name of ['notice', 'privacy'])
		assert.throws(() => legalPage('en', name), {
			message: `legal: en/${name} has no title and description`
		});
	assert.equal(legalPage('en', 'licences').html, '');
});

const { renderReadme } = await loadSite('lib/server/readme.server.js');
const same = (href) => href;

test('HTML in a README is shown as text, its comments left out', () => {
	assert.equal(
		renderReadme('<b a="1">x & y</b>\n', same),
		'<p>&lt;b a=&quot;1&quot;&gt;x &amp; y&lt;/b&gt;</p>\n'
	);
	assert.equal(
		renderReadme('<div><!-- a\nb -->kept<!-- c --></div>\n', same),
		'&lt;div&gt;kept&lt;/div&gt;\n'
	);
});

test('README headings start at level three', () => {
	assert.equal(renderReadme('# *a*', same), '<h3><em>a</em></h3>\n');
	assert.equal(renderReadme('## b', same), '<h3>b</h3>\n');
	assert.equal(renderReadme('### c', same), '<h3>c</h3>\n');
	assert.equal(renderReadme('#### d', same), '<h4>d</h4>\n');
});

test('a README link opens what the caller maps it to, escaped', () => {
	assert.equal(
		renderReadme('[*t*](a.md)', (href) => `https://r/${href}?x=1&y="<>`),
		'<p><a href="https://r/a.md?x=1&amp;y=&quot;&lt;&gt;"><em>t</em></a></p>\n'
	);
});

test('only French prose takes unbreakable spaces', () => {
	const markdown = 'a : b `c : d`\n\n- e : f';
	const expected = (space) =>
		`<p>a${space}: b <code>c : d</code></p>\n<ul>\n<li>e${space}: f</li>\n</ul>\n`;
	assert.equal(renderReadme(markdown, same, 'fr'), expected(NBSP));
	assert.equal(renderReadme(markdown, same, 'en'), expected(' '));
	assert.equal(renderReadme(markdown, same), expected(' '));
});
