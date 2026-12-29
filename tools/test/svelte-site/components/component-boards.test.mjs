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
	only,
	rendered,
	scripts
} from '../support/component-page.mjs';
import repoPaths from '../../../lib/repo-paths.cjs';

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
	],
	pressed: {
		source: '/ergopti/layers',
		words: { layers: { shift: { name: 'Shift' } }, dead: 'Dead “{name}”' },
		buttons: [
			{ press: 'shift', name: 'Shift' },
			{ press: 's1_grave', name: '`', label: 'Dead “`”' }
		]
	}
};

/** A drawing whose keys are pressed: where its layers are, their words, and a button for each key. */
async function pressedBoard() {
	const props = { svg: '<svg data-a></svg>', label: 'Board', caption: 'Cap' };
	const still = await rendered('en', 'Board', props);
	assert.deepEqual(scripts(still.head), [], 'a drawing that is not pressed has no script');
	assert.equal(elements(still.html, 'button').length, 0);
	assert.equal(only(still.html, 'figure').attributes['data-source'], undefined);

	const { html, head, t } = await rendered('en', 'Board', { ...props, pressed: BOARD.pressed });
	assert.deepEqual(scripts(head), ['/js/board.js']);
	const { attributes } = only(html, 'figure');
	assert.equal(attributes['data-source'], '/ergopti/layers');
	assert.equal(attributes['data-label'], 'Board');
	assert.equal(attributes['data-failed'], t('board.press_failed'));
	const words = attributes['data-words'].replaceAll('&quot;', '"');
	assert.deepEqual(JSON.parse(words), BOARD.pressed.words);
	const drawings = elements(html, 'div').filter((div) => classes(div).includes('keyviz-root'));
	assert.deepEqual(
		drawings.map((drawing) => [drawing.attributes['data-layer'], drawing.attributes.hidden]),
		[
			['base', undefined],
			[undefined, '']
		]
	);
	assert.deepEqual(
		elements(html, 'button').map((button) => [
			button.attributes['data-press'],
			button.attributes['aria-pressed'],
			button.attributes['aria-label'],
			button.text
		]),
		[
			['shift', 'false', undefined, 'Shift'],
			['s1_grave', 'false', 'Dead “`”', '`']
		]
	);
	assert.equal(
		byAttribute(html, 'fieldset', 'class', 'board-keys').attributes['aria-label'],
		t('board.press')
	);
	assert.equal(only(html, 'p').attributes.role, 'status');
}

/** Each drawing for its screen, and a list of the layers, grouped where there are several. */
async function layeredBoard() {
	const page = await rendered('en', 'LayeredBoard', {
		board: BOARD,
		label: 'Board',
		version: 'v2'
	});
	const { html, head, t } = page;
	assert.deepEqual(scripts(head), ['/js/board.js']);
	const figure = only(html, 'figure');
	assert.equal(figure.attributes['data-source'], '/ergopti/layers');
	assert.equal(figure.attributes['data-label'], 'Board');
	assert.equal(figure.attributes['data-failed'], t('board.failed'));
	assert.deepEqual(
		JSON.parse(figure.attributes['data-words'].replaceAll('&quot;', '"')),
		BOARD.pressed.words
	);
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
		board: { ...BOARD, shown: [], groups: [] },
		label: 'Board',
		version: 'v',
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
		`/${publicRoot(repoPaths.manifest, 'lab.ui').replace(/^\//, '')}/analyzer/index.html`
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
	await pressedBoard();
	await layeredBoard();
	await stageBoard();
	await labTool();
	await foldedList();
});
