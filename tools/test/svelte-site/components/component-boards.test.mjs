// tools/test/svelte-site/components/component-boards.test.mjs

/**
 * ==============================================================================
 * MODULE: Board And Lab Island Tests
 * DESCRIPTION:
 * The live boards, the Lab's frame and the long lists a script searches.
 * ==============================================================================
 */

import { run, snippet } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	byAttribute,
	classes,
	elements,
	languagePage,
	only
} from '../support/component-page.mjs';
import paths from '../../../../manifest/paths.json' with { type: 'json' };

const SITE = 'lib/components/site';

/** The script a component asks the page to load. */
function scripts(head) {
	return elements(head, 'script').map(({ attributes }) => {
		assert.equal(attributes.type, 'module');
		return attributes.src;
	});
}

/** The component's markup and the scripts it loads, in a language. */
async function rendered(language, name, props) {
	const page = await languagePage(language);
	const { html, head } = await page.site.render(`${SITE}/${name}.svelte`, props);
	return { ...page, html, head };
}

const BOARD = {
	shown: [
		{ width: 'wide', id: 'all', name: 'All layers', svg: '<svg data-a></svg>', caption: 'Cap A' },
		{ width: 'narrow', id: 'base', name: 'Base', svg: '<svg data-b></svg>', caption: 'Cap B' }
	],
	groups: [
		{
			id: 'keys',
			layers: [
				{ id: 'base', name: 'Base', caption: 'First' },
				{ id: 'shift', name: 'Shift', caption: 'Second' }
			]
		},
		{ id: 'whole', layers: [{ id: 'all', name: 'All', caption: 'Third' }] }
	]
};

/** Each drawing for its screen, and a list of the layers, grouped where there are several. */
async function layeredBoard() {
	const page = await rendered('en', 'LayeredBoard', {
		board: BOARD,
		label: 'Board',
		version: 'v2',
		route: '/ergopti'
	});
	const { html, head, t } = page;
	assert.deepEqual(scripts(head), ['/js/board.js']);
	const figure = only(html, 'figure');
	assert.equal(figure.attributes['data-source'], '/ergopti/layers');
	assert.equal(figure.attributes['data-label'], 'Board');
	assert.equal(figure.attributes['data-failed'], t('board.failed'));
	assert.deepEqual(classes(figure), ['board', 'layered']);
	const drawings = elements(html, 'div');
	assert.deepEqual(
		drawings.map((drawing) => [
			classes(drawing),
			drawing.attributes['aria-label'],
			drawing.attributes['data-layer'],
			drawing.attributes.hidden
		]),
		[
			[['keyviz-root', 'on-wide'], 'Board. All layers', 'all', undefined],
			[['keyviz-root', 'on-narrow'], 'Board. Base', 'base', undefined],
			[['chosen', 'keyviz-root'], 'Board', undefined, '']
		]
	);
	assert.equal(only(html, 'optgroup').attributes.label, t('board.groups.keys'));
	assert.deepEqual(
		elements(html, 'option').map(({ attributes, text }) => [
			attributes.value,
			attributes['data-caption'],
			text
		]),
		[
			['base', 'First', 'Base'],
			['shift', 'Second', 'Shift'],
			['all', 'Third', 'All']
		]
	);
	assert.equal(only(html, 'select').attributes.autocomplete, 'off');
	assert.ok(only(html, 'label').text.startsWith(t('board.layer')));
	assert.match(only(html, 'figcaption').text, /^v2/);
	const captions = elements(html, 'p');
	assert.deepEqual(
		captions.map((p) => [classes(p), p.text]),
		[
			[['on-wide'], 'Cap A'],
			[['on-narrow'], 'Cap B'],
			[['chosen'], '']
		]
	);
	assert.equal(captions[2].attributes.role, 'status');
	assert.equal(captions[2].attributes.hidden, '');
}

/** A stage board says so. */
async function stageBoard() {
	const page = await rendered('en', 'LayeredBoard', {
		board: { shown: [], groups: [] },
		label: 'Board',
		version: 'v',
		route: '/ergopti',
		stage: true
	});
	assert.deepEqual(classes(only(page.html, 'figure')), ['board', 'layered', 'stage']);
}

/** A tool of the Lab: a frame the script gives its address, and a word without it. */
async function labTool() {
	const page = await rendered('en', 'LabTool', { tool: 'lab', folder: 'analyzer' });
	const { html, t } = page;
	const heading = t('lab.pages.lab.heading');
	assert.equal(only(html, 'h1').text, heading);
	const frame = only(html, 'iframe');
	assert.equal(frame.attributes.title, heading);
	assert.equal(frame.attributes['data-tool'], 'lab');
	const { publicRoot } = await page.site.import('lib/publicRoot.js');
	assert.equal(
		frame.attributes['data-src'],
		`/${publicRoot(paths, 'lab.ui').replace(/^\//, '')}/analyzer/index.html`
	);
	assert.equal(frame.attributes.src, undefined);
	assert.equal(only(html, 'noscript').text, t('lab.noscript'));
}

/** A folded list shows its name and length, and its rows. */
async function foldedList() {
	const props = {
		id: 'part',
		label: 'Symbols',
		count: 1234,
		lang: 'fr',
		head: snippet('<th>Head</th>'),
		children: snippet('<tr><td>Row</td></tr>')
	};
	const page = await rendered('en', 'FoldedList', props);
	const { html } = page;
	assert.equal(only(html, 'details').attributes.open, undefined);
	assert.equal(byAttribute(html, 'h2', 'id', 'part').text, 'Symbols');
	assert.equal(only(html, 'small').text, page.number(1234));
	assert.equal(only(html, 'caption').text, 'Symbols');
	assert.equal(only(html, 'tbody').attributes.lang, 'fr');
	assert.equal(only(html, 'th').text, 'Head');
	assert.equal(only(html, 'td').text, 'Row');
	const open = await rendered('en', 'FoldedList', { ...props, open: true });
	assert.equal(only(open.html, 'details').attributes.open, '');
}

await run('boards and lab islands', async () => {
	await layeredBoard();
	await stageBoard();
	await labTool();
	await foldedList();
});
