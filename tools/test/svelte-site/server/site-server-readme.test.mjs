// tools/test/svelte-site/server/site-server-readme.test.mjs

/**
 * ==============================================================================
 * MODULE: README Passages, Connections and Package Words
 * DESCRIPTION:
 * A link that is a whole list item, the tables a page renders its own way, the
 * app's connections read from the repository and the words of a package.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule, globOf } from '../support/mutation-site-server-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

const same = (href) => href;

test('a link that is a whole list item is a target of its own', async () => {
	const { renderReadme } = await loadServerModule('readme.server.js');
	const item = (markdown) => renderReadme(markdown, same).match(/<li>([\s\S]*?)<\/li>/)[1];
	assert.equal(item('- [a](x)'), '<a class="title-link" href="x">a</a>');
	assert.equal(item('- [a](x) and more'), '<a href="x">a</a> and more');
	assert.equal(item('- see [a](x)'), 'see <a href="x">a</a>');
	assert.equal(item('- **a**'), '<strong>a</strong>');
	assert.equal(renderReadme('[a](x)', same), '<p><a href="x">a</a></p>\n');
	assert.equal(renderReadme('-\n', same), '<ul>\n<li></li>\n</ul>\n');
});

test('the tables are those of the page when it gives a renderer', async () => {
	const { renderReadme } = await loadServerModule('readme.server.js');
	const markdown = '| a |\n| - |\n| 1 |\n';
	assert.match(renderReadme(markdown, same), /^<table>/);
	assert.equal(
		renderReadme(markdown, same, 'en', () => 'mine'),
		'mine'
	);
});

const legal = () =>
	loadServerModule(
		'legal.server.js',
		{
			'node:fs': {
				readFileSync: (path, encoding) => {
					const text = '\nTheApp has no account. \n';
					return encoding === 'utf8' ? `Intro.${text}` : null;
				}
			},
			'$app/paths': { resolve: same },
			[`${up(2)}content/data/_history/site_history.json`]: { default: { last_updated: {} } },
			[`${up(2)}content/legal/facts.json`]: {
				default: {
					publisher: 'P',
					host: { name: 'H', address: 'A' },
					private_report: 'R',
					email: null
				}
			},
			[`${up(2)}content/legal/storage.json`]: { default: [] },
			'#manifest/products.json': {
				default: { products: { app: { current: { display: 'TheApp' } } } }
			},
			'#lib/i18n/index.js': {
				translator: (language) => ({ t: (key, vars) => `${language} ${key} ${vars.count}` })
			},
			'./driver-files.server.js': { repoPaths: { abs: () => '/x', rel: () => 'x' } }
		},
		globOf({
			[`${up(2)}content/legal/*/*.md`]: Object.fromEntries(
				[
					['en/contact', 'c'],
					[
						'en/notice',
						'---\ntitle: T\ndescription: D\n---\n[{connections}]\n\n| a |\n| - |\n| 1 |\n'
					]
				].map(([name, raw]) => [`${up(2)}content/legal/${name}.md`, { raw }])
			)
		})
	);

test('the connections start at the sentence that names the app, its tables named', async () => {
	const { legalPage } = await legal();
	const { html } = legalPage('en', 'notice');
	assert.match(html, /^<p>\[TheApp has no account\.\]<\/p>/);
	assert.match(html, /aria-label="en learn\.table 1"/);
});

test('a package’s French description holds no Markdown', async () => {
	const { packagesIn } = await loadServerModule('packages.server.js', {
		'./data.server.js': {
			content: {
				packages: [
					{
						translations: {
							fr: {
								description: 'Le [clavier virtuel](a/b.md) `code` de **base** [](x)',
								sections: []
							}
						}
					}
				]
			}
		}
	});
	assert.equal(packagesIn('fr')[0].description, 'Le clavier virtuel code de base ');
});

test('a layout’s page sits under the list of layouts', async () => {
	const { readingPage } = await loadServerModule('reading.server.js', {
		'@sveltejs/kit': { error: () => {} },
		'#site-seo/lib/jsonld.js': {
			article: () => null,
			breadcrumbList: (seo, trail) => trail,
			definedTermSet: () => null
		},
		'../i18n/index.js': { translator: () => ({ t: (key) => key }) },
		'./head.server.js': { pageHead: (page) => page, seo: {} },
		'./learn.server.js': {
			readPage: () => ({ href: '/learn/layouts/x', title: 'X', sources: [] }),
			slugs: () => [],
			glossarySet: () => ({})
		}
	});
	const { head } = readingPage('en', 'layouts', 'x');
	assert.deepEqual(head.jsonld[0][2], { name: 'learn.layouts.name', path: '/learn/layouts' });
});

test('the chosen drawing of a layer has a name of its own', async () => {
	const asked = [];
	const { drawing, drawingIds } = await loadServerModule('board-layers.server.js', {
		'./data.server.js': {
			boardLayers: () => [],
			deadKeyNames: () => ({}),
			drawnLayers: () => ['base', 'dead-grave-base'],
			layoutModel: () => ({}),
			layerBoard: (...args) => (asked.push(args), 'svg')
		},
		'./board-use.server.js': {
			useBoards: () => new Map([['frequency', () => 'heat']]),
			useGroups: () => []
		}
	});
	assert.deepEqual(drawingIds(), ['base', 'dead-grave-base', 'frequency']);
	assert.equal(drawing('shift'), 'svg');
	assert.deepEqual(asked, [['shift', 'chosen-shift']]);
});
