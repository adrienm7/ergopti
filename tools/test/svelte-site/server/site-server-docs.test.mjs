// tools/test/svelte-site/server/site-server-docs.test.mjs

/**
 * ==============================================================================
 * MODULE: Documentation Pages Behaviour
 * DESCRIPTION:
 * Runs lib/server/docs.server.js over two recipes, an app and a package: the
 * index, the pages and where every link of a file leads.
 * ==============================================================================
 */

import repoPaths from '../../../lib/repo-paths.cjs';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const BLOB = 'https://git.test/blob/dev';
const recipes = () => [
	{
		name: 'add',
		title: 'Add it',
		source: repoPaths.rel('docs', 'how-to', 'add.md'),
		summary: 'A [link](x.md) to `code` and **more**:\nsecond line.\n\nOther paragraph.',
		sections: [
			{ heading: 'One  Two, three!', markdown: 'body one' },
			{ heading: 'Último_x-1', markdown: 'b' }
		]
	},
	{
		name: 'bare',
		title: 'Bare',
		source: repoPaths.rel('docs', 'how-to', 'bare.md'),
		summary: 'No end of sentence here',
		sections: []
	},
	{
		name: 'second',
		title: 'S',
		source: repoPaths.rel('docs', 'how-to', 's.md'),
		summary: 'v1.2 works. And more.',
		sections: []
	}
];
const APP = {
	name: 'app',
	dir: 'apps/app',
	description: 'The app.',
	readme: { title: 'App', summary: 'Ignored.', sections: [] }
};
const PACKAGE = {
	name: 'pkg',
	dir: repoPaths.rel('packages', 'pkg'),
	package_name: '@x/pkg',
	description: 'P.'
};

const rendered = [];
const load = (given = { recipes: recipes(), apps: [APP], packages: [PACKAGE] }) =>
	loadServerModule('docs.server.js', {
		'../i18n/index.js': {
			translator: (language) => ({ t: (key, vars) => `${language}:${key}:${vars.count}` })
		},
		'../i18n/languages.js': { DEFAULT_LANGUAGE: 'en' },
		'../navigation.js': {
			REPOSITORY: 'https://git.test',
			ROUTES: { docs: '/docs', developers: '/dev' }
		},
		'./build.server.js': { BASE: '/base' },
		'./data.server.js': { content: given },
		'./markdown-table.server.js': { tableRenderer: (label) => label },
		'./readme.server.js': {
			renderReadme: (markdown, link, language, table) => {
				rendered.push({ link, language, table });
				return `<${markdown}>`;
			}
		}
	});

test('the index lists the recipes, the apps and the packages', async () => {
	const { docsIndex, docNames } = await load();
	assert.deepEqual(docsIndex(), {
		recipes: [
			{ title: 'Add it', route: '/docs/add', text: 'A link to code and more.' },
			{ title: 'Bare', route: '/docs/bare', text: 'No end of sentence here' },
			{ title: 'S', route: '/docs/second', text: 'v1.2 works.' }
		],
		apps: [{ title: 'App', route: '/docs/app', text: 'The app.' }],
		packages: [{ title: '@x/pkg', route: '/dev/pkg', text: 'P.' }]
	});
	assert.deepEqual(docNames(), ['add', 'bare', 'second', 'app']);
});

test('the first sentence ends at its stop, a colon read as one', async () => {
	const summaries = [
		['At 10:30  it   runs. Then.', 'At 10:30 it runs.'],
		['Here is how:', 'Here is how.'],
		['No stop\n \t\nNext paragraph.', 'No stop']
	];
	for (const [summary, expected] of summaries) {
		const { docsIndex } = await load({
			recipes: [{ ...recipes()[0], summary }],
			apps: [],
			packages: []
		});
		assert.equal(docsIndex().recipes[0].text, expected);
	}
});

test('two pages of the same name stop the build', async () => {
	await assert.rejects(
		load({ recipes: recipes(), apps: [{ ...APP, name: 'add' }], packages: [] }),
		new Error('docs: two pages are called add')
	);
});

test('a page renders its texts in English with named tables', async () => {
	const { docPage } = await load();
	assert.equal(docPage('nope'), null);
	rendered.length = 0;
	const page = docPage('add');
	assert.equal(page.kind, 'recipe');
	assert.equal(page.title, 'Add it');
	assert.equal(page.description, 'A link to code and more.');
	assert.equal(page.source, `${BLOB}/docs/how-to/add.md`);
	assert.equal(page.intro, `<${recipes()[0].summary}>`);
	assert.deepEqual(page.sections, [
		{ id: 'one--two-three', heading: 'One  Two, three!', html: '<body one>' },
		{ id: 'último_x-1', heading: 'Último_x-1', html: '<b>' }
	]);
	assert.equal(rendered[0].language, 'en');
	assert.equal(rendered[0].table(2), 'en:learn.table:2');
	assert.equal(docPage('app').description, 'The app.');
	assert.equal(docPage('app').kind, 'app');
	assert.equal(docPage('app').source, `${BLOB}/apps/app/README.md`);
});

test('a link of a file leads to a page, a section or the repository', async () => {
	const { docPage } = await load();
	rendered.length = 0;
	docPage('add');
	const { link } = rendered[0];
	const cases = [
		['http://a.test/x', 'http://a.test/x'],
		['https://a.test/x#y', 'https://a.test/x#y'],
		['#one--two-three', '#one--two-three'],
		['#elsewhere', `${BLOB}/docs/how-to/add.md#elsewhere`],
		['none.md', `${BLOB}/docs/how-to/none.md`],
		['add.md#part', '/base/docs/add#part'],
		['add.md', '/base/docs/add'],
		['../../apps/app/', '/base/docs/app'],
		['../../apps/app', '/base/docs/app'],
		['../../apps/app/README.md#a', '/base/docs/app#a'],
		['../../packages/pkg', '/base/dev/pkg'],
		['../../packages/pkg/README.md', '/base/dev/pkg'],
		['../httpx.md', `${BLOB}/docs/httpx.md`],
		['other/http:x', `${BLOB}/docs/how-to/other/http:x`],
		['../../src/a.js#L3', `${BLOB}/src/a.js#L3`],
		['../x/', `${BLOB}/docs/x`]
	];
	for (const [href, expected] of cases) assert.equal(link(href), expected, href);
});

test('a folder is a page’s only when its README is the page', async () => {
	const { docPage } = await load();
	rendered.length = 0;
	docPage('add');
	assert.equal(rendered[0].link('../how-to'), `${BLOB}/docs/how-to`);
});
