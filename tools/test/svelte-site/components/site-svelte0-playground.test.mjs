// tools/test/svelte-site/components/site-svelte0-playground.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Playground Component Mutation Tests
 * DESCRIPTION:
 * Drives the live part of the playground in Chromium over its fixture: the
 * assembly, the controls, a late answer and the failures.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { elements, run } from '../../../mutation/modules/svelte-site/index.mjs';
import { openPlayground as open, renderPlayground } from '../support/site-playground.mjs';

/** The controls, and each later choice. */
async function offersTheControls(p) {
	// The controls.
	assert.deepEqual(
		await p.page.locator('option').evaluateAll((all) => all.map((o) => [o.value, o.textContent])),
		[
			['first', 'First'],
			['second', 'Second'],
			['gone', 'Gone']
		]
	);
	assert.equal(await p.page.locator('select').inputValue(), 'first');
	assert.equal(await p.page.locator('fieldset').getAttribute('aria-label'), 'Options');
	assert.deepEqual(
		await p.page
			.locator('input')
			.evaluateAll((all) =>
				all.map((input) => [input.checked, input.parentElement.textContent.trim()])
			),
		[
			[true, 'Abbr'],
			[true, 'Hold'],
			[true, 'Repeat']
		]
	);
	assert.equal(await p.eval(() => document.activeElement.tagName), 'TEXTAREA');
	assert.deepEqual(await p.figures(), ['0', '0']);
	assert.equal(await p.said(), '');

	// A later choice assembles again; the catalogue is read once.
	await p.page.selectOption('select', 'second');
	await p.page.waitForFunction(
		() => document.querySelector('#board svg').dataset.model === 'second'
	);
	let next = await p.log();
	assert.equal(next.filter(([name]) => name === 'abbreviations').length, 0);
	assert.deepEqual(next.find(([name]) => name === 'create').slice(1, 2), ['second']);
	assert.deepEqual(next.find(([name]) => name === 'create')[4], { index: 'the index', list: [] });
	await p.page.locator('input').nth(1).uncheck();
	await p.page.waitForFunction(() => window.__log.some(([name]) => name === 'renderSvg'));
	next = await p.log();
	assert.deepEqual(next.find(([name]) => name === 'create')[3], ['hotstrings', 'repeat']);
	await p.page.locator('input').nth(0).uncheck();
	await p.page.waitForFunction(() => window.__log.some(([name]) => name === 'renderSvg'));
	next = await p.log();
	assert.deepEqual(next.find(([name]) => name === 'create').slice(3), [['repeat'], null]);
	assert.equal(await p.page.locator('#board > div').count(), 4);
}

async function assembly() {
	const p = await open();
	await p.ready();
	const log = await p.log();
	// The catalogue is the real one; its labels are left out of what can be loaded.
	assert.deepEqual(
		log.filter(([name]) => name === 'abbreviations'),
		[['abbreviations', 'fr', true, 'playground: no file labels.json']]
	);
	assert.deepEqual(
		log.filter(([name]) => name === 'create'),
		[
			[
				'create',
				'first',
				'<?xml',
				['hotstrings', 'taphold', 'repeat'],
				{ index: 'the index', list: [] }
			]
		]
	);
	const layers = ['base', 'shift', 'option', 'shift_option'];
	assert.deepEqual(
		log.filter(([name]) => name === 'viewModel'),
		layers.map((single) => ['viewModel', 'first', 'site_geometry', { single }])
	);
	assert.deepEqual(
		log.find(([name]) => name === 'renderSvg'),
		['renderSvg', { keyRole: 'img' }]
	);

	// The board is replaced by the four drawings, stripped of what a reader would hear.
	const board = await p.eval(() => {
		const board = document.getElementById('board');
		return {
			classes: board.className,
			boxes: [...board.children].map((box) => box.className),
			first: board.firstElementChild.innerHTML
		};
	});
	assert.equal(board.classes, 'layers');
	assert.deepEqual(board.boxes, ['layer is-shown', 'layer', 'layer', 'layer']);
	const keys = ['KeyA', 'KeyB', 'ShiftLeft', 'ShiftRight', 'AltLeft', 'AltRight']
		.map((code) => `<g data-code="${code}"></g>`)
		.join('');
	assert.equal(
		board.first,
		`<svg aria-hidden="true" focusable="false" data-model="first" data-layer="base">${keys}</svg>`
	);

	await offersTheControls(p);
}

async function beforeItIsReady() {
	const p = await open({ __holdAbbreviations: true });
	await p.page.waitForFunction(() => window.__release);
	await p.log();
	// Every way in is quiet while there is no emulator.
	assert.equal(await p.key('keydown', 'KeyA'), false);
	assert.equal(await p.key('keyup', 'KeyA'), false);
	assert.equal(await p.touch('#board [data-code]'), false);
	assert.equal(await p.touch('#board'), false);
	await p.page.locator('textarea').fill('early');
	await p.eval(() => window.__timers[0].run());
	await p.page.click('button');
	assert.equal((await p.field())[0], '');
	assert.deepEqual(await p.log(), []);

	// A choice made meanwhile wins over the answer that comes late.
	await p.page.locator('input').nth(0).uncheck();
	await p.ready();
	await p.log();
	await p.eval(async () => {
		window.__release();
		await new Promise((done) => setTimeout(done, 50));
	});
	assert.deepEqual(await p.log(), []);
}

async function failures() {
	const cases = [
		[{}, { layout: 'gone' }, /playground: no file no\/such\.keylayout/],
		[{ __refuse: true }, {}, /refused to create/]
	];
	for (const [flags, options, message] of cases) {
		const p = await open(flags, { ...options, allowErrors: true });
		await p.page.waitForFunction(() => document.querySelector('[role=status]')?.textContent);
		assert.equal(await p.said(), 'Failed');
		assert.equal(p.view.errors.length, 1);
		assert.match(p.view.errors[0].message, message);
	}
	// The same failure of a later choice.
	const p = await open({}, { allowErrors: true });
	await p.ready();
	assert.equal(await p.said(), '');
	await p.page.selectOption('select', 'gone');
	await p.page.waitForFunction(() => document.querySelector('[role=status]').textContent);
	assert.equal(await p.said(), 'Failed');
	assert.match(p.view.errors[0].message, /playground: no file no\/such\.keylayout/);
}

/** The markup alone: the page's layout chosen, everything on, nothing typed or said. */
async function markup() {
	const { html } = await renderPlayground('second');
	assert.deepEqual(
		elements(html, 'option').map(({ attributes, text }) => [
			attributes.value,
			'selected' in attributes,
			text
		]),
		[
			['first', false, 'First'],
			['second', true, 'Second'],
			['gone', false, 'Gone']
		]
	);
	const boxes = elements(html, 'input').map(({ attributes }) => 'checked' in attributes);
	assert.deepEqual(boxes, [true, true, true]);
	assert.deepEqual(
		elements(html, 'strong').map(({ text }) => text),
		['0', '0']
	);
	const [status] = elements(html, 'p').filter(({ attributes }) => attributes.role === 'status');
	assert.equal(status.text, '');
	assert.match(html, /id="playground-leave">Leave</);
}

await run('site playground component', async () => {
	await markup();
	await assembly();
	await beforeItIsReady();
	await failures();
});
